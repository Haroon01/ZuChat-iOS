# Bugs and issues

Reported on the finished build after v0.1.

| # | Where | What happens | Fixed in |
|---|---|---|---|
| 1 | Assistants sheet | It does not expand fully. With many assistants it opened as a strip at the bottom: the list is empty for a moment at first, and that was taken for its height. It could not be pulled up either. Tests: `testPullingUpAFewAssistants`, `testPullingUpManyAssistants` | v0.1.1 |
| 2 | Settings, About | The version reads "0.1". It should have the v, so "v0.1.1" in this release. This replaces the plan for v0.1, which had the number alone. Test: `testTheVersionInAbout` | v0.1.1 |
| 3 | Swiping a screen | The corner radius changes visibly while the finger is still down, near the end of the swipe. It should stay the radius of the iPhone's screen for as long as the screen is held or moving, and change only after letting go, once it is at rest, so that the change is never seen. The radius follows the position (`Corner.moved`, over the first 14 points). The same for a page that is swiped back. Test: `testCornersUnderAFinger` | v0.1.1 |
| 4 | A chat, opening "Thought for" | The whole chat jumps down about 72 points and slides back, and the thought text is drawn over the heading while it opens. Closing is smooth. From a screen recording. The list was taller than its host until `ChatScroll.grew()`, and iOS centres what is too tall, so the chat moved by half the growth of the block. It is never taller now (`MessageList`). Measured in each frame: 43 points before, 0 now. Test: `testThinkingOpensDownwards` | v0.1.1 |
| 5 | Sidebar | A swipe to the left sometimes does not close it. Reported on the selected chat and after a chat's menu, but it was the same everywhere: a short or slow swipe sprang back, as it had to come about half the way. A quarter is enough now. Still as iOS has it: a finger that rests on a chat for about 0.4 seconds opens its menu, and a swipe on a chat that shows its pin only puts that chat back. Test: `testClosingTheListWithASwipe` | v0.1.2 |
| 6 | Everywhere, seen on the sidebar | Swiping the sidebar open drops frames and is clearly not at 120 Hz. Reported on v0.3, with a long chat or a long reply on screen. **The whole app has to reach 120 Hz, in every interaction, and let the screen drop to 1 Hz when nothing moves.** See [120 Hz](#120-hz) | Open |
| 7 | A chat, while a reply is written | The iPhone taps along with the words, up to 13 times a second, which is annoying. Remove it altogether, with its switch "Haptics While Writing" under Settings, Chats (`ChatScroll.pulse`, `isFelt` and `onLetters` in `MarkdownView`, `Pace` and `MessageRow`, `display.haptics`). A backup that still has the setting must restore as before. The other haptics stay, such as those of the sidebar and of holding Send. Until then the switch turns it off | Open |

Bugs 6 and 7 are open.

## 120 Hz

What the owner wants (1 January 2027):

- Everything a finger does in the app is drawn 120 times a second, and so is what goes on by itself after the finger is gone.
- At rest the app asks for nothing, so that the screen can go down to 1 Hz and the battery lasts. iOS chooses the rate: the app can only ask for a high one, and stop asking. How low a screen goes depends on the iPhone.

The app may use 120 Hz already (`CADisableMinimumFrameDurationOnPhone` is in `Support/Info.plist`, and in the app that was released). That only allows it. iOS does it by itself for its own scrolling; for anything else the app has to ask, which it does with a `FrameClock` that runs meanwhile.

### Why the sidebar is slow

Read from the code, not yet measured on an iPhone:

- **Most likely: nothing asks for 120 Hz while the finger is down.** `Slide.start` and `Slide.move` only set the place of the sheet. The clock starts in `Slide.settle`, once the finger is gone. This is the same for an empty chat.
- It may come on top that the whole chat is drawn again in each frame: the sheet cuts its round corners off everything in it, and the glass of the bar and the box and the two soft or hard edges of the chat lie in it. The last quarter of the way also has a blur over the whole screen (`SheetController.focus`).
- At the start and the end of a swipe `AppModel.isSliding` changes, and all glass made with `touchGlass` is made again. The keyboard is closed in the same moment. That could cost the first frame.
- A longer chat has more rows in one view, as they are not dropped when they leave the screen. Moving the sheet lays out nothing again as far as the code shows. The branch `sidebar-frames` has a test that measures the work in each frame for chats of different lengths (`testWorkWhileTheListOpens`).

To tell them apart on the iPhone: swipe over an empty new chat. If it is as rough there, the length is not the cause.

### What moves without asking for 120 Hz

| What | Where |
|---|---|
| The sidebar under a finger | `Slide` in `SideBySide.swift` |
| A page that is swiped back, under the finger and after it | `PagePull` in `Pages.swift` |
| Pulling the chat to the left for the times, and its way back | `TimePeek` |
| The message box after the finger is gone. Under the finger it asks | `BoxMotion.isTouched`, `StageController.glide` |
| A sent message on its way into the chat | `StageController.land` |
| Short fades and SwiftUI animations, such as opening a thought | `UIView.animate`, `withAnimation` |

Scrolling, sheets, menus and the keyboard are moved by iOS itself. Whether they reach 120 Hz over a long chat is to be looked at as well.

### What keeps the screen awake

| What | Where |
|---|---|
| The ghost, 60 times a second for as long as an empty temporary chat is open, also while it only waits | `GhostView.wake` |
| While a reply is written, 120 times a second, also between two pieces of text and when the chat is scrolled up | `ChatScroll.tick`. `Pace`, which brings in the letters, does stop in between |
| The three dots, as often as the screen can | `TypingDots` in `MessageRow.swift` |

An ordinary chat at rest should have none of these. That is to be checked too.

None of these may hold the screen at 120 Hz (decided by the owner). The moving colours behind a chat are one of them, and are to be removed altogether, with their switch "Moving Colours" (also decided): `MovingGradient` in `ChatPage.swift`, the switch in `AssistantPage.swift`, and `testTheBarOverMovingColours`. They draw 20 times a second for as long as the chat is open.

Rates that are proposed. A finger on the screen still gets 120 Hz meanwhile, as the highest rate that is asked for counts:

| What | Rate |
|---|---|
| The dots | 30. They only fade slowly |
| The ghost while it floats, blinks or looks around | 30, and nothing at all once it has been left alone for a while |
| The ghost while it follows what is typed | 60 |
| The ghost when it flies off or floats away | 120, for less than two seconds |
| The chat while a reply is written | 120 only while it really moves, nothing in between |

### To fix it

1. One place that asks for 120 Hz, which every movement tells when it begins and when it has come to rest. Not a clock that always runs.
2. The sidebar first, then the others in the table.
3. What moves by itself asks for its own rate, as above, and for nothing when it cannot be seen.
4. Try it on the iPhone, with an empty chat and a very long one. The simulators of GitHub draw 60 times a second at most and say nothing about the graphics of an iPhone. Xcode's Instruments (Animation Hitches) would show what is left, but needs a Mac with the iPhone connected; without one, the app would have to count its own frames.

## Seen once in a test, cause not known

None but the first came back when the test was run again. Worth a look if it happens a second time or is reported from an iPhone.

| Test | What happened |
|---|---|
| `testAssistantPanel` | Pulled down fast by its list, the assistants sheet stayed open. On the code of v0.1.2, and again on v0.3: the pull was only 118 points long and sprang back. It is longer in the test now |
| `testSavingATemporaryChat` | Two minutes of waiting after each tap on Temporary Chat and Save Chat, as if the app did not come to rest, until the time was up. It was the first test on its Mac. On the code of v0.2 |
| `testRetryingAFailedReply` | The keyboard was there for the app, and the box had made room for it, but the simulator drew neither for 30 seconds. On the code of v0.3 |
| `testSearchFiltersTheDrawer` | The button that ends the selection of chats could not be tapped, the last step of the test. In the run that released v0.3. It passed before and after that on the same code |
