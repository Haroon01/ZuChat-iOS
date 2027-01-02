# Bugs and issues

Reported on the finished build after v0.1.

| # | Where | What happens | Fixed in |
|---|---|---|---|
| 1 | Assistants sheet | It does not expand fully. With many assistants it opened as a strip at the bottom: the list is empty for a moment at first, and that was taken for its height. It could not be pulled up either. Tests: `testPullingUpAFewAssistants`, `testPullingUpManyAssistants` | v0.1.1 |
| 2 | Settings, About | The version reads "0.1". It should have the v, so "v0.1.1" in this release. This replaces the plan for v0.1, which had the number alone. Test: `testTheVersionInAbout` | v0.1.1 |
| 3 | Swiping a screen | The corner radius changes visibly while the finger is still down, near the end of the swipe. It should stay the radius of the iPhone's screen for as long as the screen is held or moving, and change only after letting go, once it is at rest, so that the change is never seen. The radius follows the position (`Corner.moved`, over the first 14 points). The same for a page that is swiped back. Test: `testCornersUnderAFinger` | v0.1.1 |
| 4 | A chat, opening "Thought for" | The whole chat jumps down about 72 points and slides back, and the thought text is drawn over the heading while it opens. Closing is smooth. From a screen recording. The list was taller than its host until `ChatScroll.grew()`, and iOS centres what is too tall, so the chat moved by half the growth of the block. It is never taller now (`MessageList`). Measured in each frame: 43 points before, 0 now. Test: `testThinkingOpensDownwards` | v0.1.1 |
| 5 | Sidebar | A swipe to the left sometimes does not close it. Reported on the selected chat and after a chat's menu, but it was the same everywhere: a short or slow swipe sprang back, as it had to come about half the way. A quarter is enough now. Still as iOS has it: a finger that rests on a chat for about 0.4 seconds opens its menu, and a swipe on a chat that shows its pin only puts that chat back. Test: `testClosingTheListWithASwipe` | v0.1.2 |
| 6 | Everywhere, seen on the sidebar | Swiping the sidebar open drops frames and is clearly not at 120 Hz. Reported on v0.3, with a long chat or a long reply on screen. **The whole app has to reach 120 Hz, in every interaction, and let the screen drop to 1 Hz when nothing moves.** See [120 Hz](#120-hz) | v0.4, to be tried on an iPhone |
| 7 | A chat, while a reply is written | The iPhone taps along with the words, up to 13 times a second, which is annoying. Remove it altogether, with its switch "Haptics While Writing" under Settings, Chats (`ChatScroll.pulse`, `isFelt` and `onLetters` in `MarkdownView`, `Pace` and `MessageRow`, `display.haptics`). A backup that still has the setting must restore as before. The other haptics stay, such as those of the sidebar and of holding Send. A setting from an older backup is kept but does nothing. Test: `settingsOfRemovedFeaturesAreKept` | v0.4 |
| 8 | A chat, message box | Swiping the box up to make it larger, or down to make it smaller, makes the messages behind it jump a little. They should not move at all. Reported on v0.3. See [the chat behind the box](#the-chat-behind-the-box) Tests: `SteadyTests` | v0.4, to be tried on an iPhone |
| 9 | Opening a locked assistant | Face ID comes straight over the list of assistants. Once it is done, a padlock covers the whole screen for about a second and then goes. The padlock should come first, and open when Face ID is done. Reported on v0.3. See [opening a locked assistant](#opening-a-locked-assistant) Tests: `PrivateTests` | v0.4, to be tried on an iPhone |
| 10 | Sidebar, after the settings | Back from the settings, the sidebar is closed: the whole chat stays blurred on its way, and the blur then goes all at once. It should be gone after the first quarter of the way, as it is without a visit to the settings. Reported on v0.3. It does not happen every time. See [the blur after the settings](#the-blur-after-the-settings) Test: `testTheChatIsSharpAfterTheSettings` | v0.4, to be tried on an iPhone |
| 11 | Settings, Assistants, deleting one | After the delete is confirmed the app seems to be busy for a while, and nothing shows it. The row should go at once and the deleting happen in the background, so that several can be deleted one after another. See [deleting an assistant](#deleting-an-assistant) | v0.4 |
| 12 | Opening a private assistant | A change to how [bug 9](#opening-a-locked-assistant) was done, asked for after v0.4. The locked screen should be a blank, still padlock with nothing to tap: it goes when Face ID succeeds, and when it fails it goes too and the assistant stays closed. No padlock animation, no retry or other buttons. See [a still padlock](#a-still-padlock) Tests: `PrivateTests` | v0.4.1 |
| 13 | Model sheet, companies and names | A change to the [model sheet](model-sheet.md) of v0.4: its layout stays, its organisation changes. The top level is a list of companies under their own names (Google, not Gemini), and under one the models have their full names ("Gemini 4", not "4"). See [companies and model names](#companies-and-model-names) Tests: `ModelGroupTests`, `ModelNameTests`, `ModelTests` | v0.4.1 |
| 14 | Instructions of an assistant, its own text | With a long text, every letter typed is slow, and the field shows a huge blank space. It should grow with the text by itself, without the button for the full screen: a fixed height while nobody types in it, and as high as all of its text while someone does. Reported on v0.4. See [long instructions](#long-instructions) | Open |

Bug 14 is open. The notes below say what was found out before each was fixed, and what was done.

## 120 Hz

**Done in v0.4:** `Smooth` is the one place that asks for 120 Hz. The sidebar, pages that are swiped back, the times, the message box, a message on its way and the chat each say when they begin and when they are
at rest, and with the last one the asking ends. The dots and the ghost have the rates of the table below. Tests: `RateTests`. Whether the iPhone then draws at 120 Hz can only be seen there.

What the owner wants (1 January 2027):

- Everything a finger does in the app is drawn 120 times a second, and so is what goes on by itself after the finger is gone.
- At rest the app asks for nothing, so that the screen can go down to 1 Hz and the battery lasts. iOS chooses the rate: the app can only ask for a high one, and stop asking. How low a screen goes depends on the iPhone.

The app may use 120 Hz already (`CADisableMinimumFrameDurationOnPhone` is in `Support/Info.plist`, and in the app that was released). That only allows it. iOS does it by itself for its own scrolling; for anything else the app has to ask, which it does with a `FrameClock` that runs meanwhile.

### Why the sidebar is slow

Read from the code, not yet measured on an iPhone:

- **Most likely: nothing asks for 120 Hz while the finger is down.** `Slide.start` and `Slide.move` only set the place of the sheet. The clock starts in `Slide.settle`, once the finger is gone. This is the same for an empty chat.
- It may come on top that the whole chat is drawn again in each frame: the sheet cuts its round corners off everything in it, and the glass of the bar and the box and the two soft or hard edges of the chat lie in it. The last quarter of the way also has a blur over the whole screen (`SheetController.focus`).
- At the start and the end of a swipe `AppModel.isSliding` changes, and all glass made with `touchGlass` is made again. The keyboard is closed in the same moment. That could cost the first frame.
- A longer chat has more rows in one view, as they are not dropped when they leave the screen. Moving the sheet lays out nothing again as far as the code shows.

What the app works on each frame under the finger was measured on a simulator of GitHub (1 January 2027, branch `sidebar-frames`, `testWorkWhileTheListOpens`), three swipes for each chat. In milliseconds; a frame at 120 Hz has 8.3:

| Chat | The slowest tenth begins at | Frames |
|---|---|---|
| Empty, once the app had warmed up | 12, 12, 14 | 191 to 233 |
| 120 short messages | 13, 13, 12 | 146 to 177 |
| One long reply | 54, 16, 50 | 77 to 115 |
| Three long replies | 115, 50, 116 | 24 to 53 |

- Long replies seem to make it worse, many short messages do not. Why is not known yet.
- After the finger is gone there is next to no work, below 1 ms.
- These simulators are slow and the numbers vary a lot, so they only compare the chats with each other. They do not show whether the iPhone draws at 120 Hz, or how long its graphics take. The test itself ended as failed, as it took longer than its 4 minutes; all numbers were there by then.

So there are probably two causes: nothing asks for 120 Hz, and long replies cost extra.

**The second cause was found on 2 January 2027.** `UIView.transform` tells every SwiftUI view inside that it moved, in each frame, and a long reply has thousands of them. Three ways to move the sheet were measured on one simulator (branch `sidebar-work`), frames drawn under the finger over three long replies, two swipes each:

| How it is moved | Frames | Of them over 8.3 ms |
|---|---|---|
| `UIView.transform`, as it was | 27, 43 | 9, 13 |
| The transform of its layer | 302, 250 | 0, 2 |
| An animator that is paused and moved by hand | 282, 279 | 0, 1 |

The layer is the simplest, so under a finger the sheet and the pages only `slide` (`Smooth.swift`), and `transform` is set once when the finger is gone. `RateTests` fails when more than one frame in twenty takes too long.

To tell them apart on the iPhone: swipe over an empty new chat. If it is as rough there, the length is not the only cause.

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
| Possibly the blur beside the open sidebar, after a page was closed or the app was left. Its animation is stopped halfway then and never ended ([bug 10](#the-blur-after-the-settings)) | `BlurView.renew` |

An ordinary chat at rest should have none of these. That is to be checked too.

None of these may hold the screen at 120 Hz (decided by the owner). The moving colours behind a chat were one of them; they are removed.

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

## The chat behind the box

**Done in v0.4:** the height without the stretch is the only one that is reported (`ReachesUp`), so nothing has to cancel out. The notes below are from before.

Bug 8. Read from the code, not yet seen in a test or confirmed on an iPhone.

The chat makes room for the normal box, and a larger box is meant to just reach over it. Two changes have to cancel out for that in every frame: `Taller` makes the box higher by what it was stretched, and `ReachesUp` takes the same amount off its height again (`BoxMotion.swift`). `ChatBox` measures what is left and tells the chat.

Likely causes, the most likely first:

1. **The two changes are not always in step.** iOS sometimes draws one part with the old value and only catches up a moment later, which is known from before and is why `BoxMotion.remind` exists. The measured height is then wrong for a moment. `StageController.sized` takes any difference over half a point for a real one, and `ChatScroll.covers` moves a chat that is at its end there in 0.25 seconds, and then back. This would show mostly after letting go, while the box goes on by itself.
2. **The same while a reply is written**, and shortly after: the chat then follows its end in each frame (`ChatScroll.step`), and the end depends on that height.
3. **Near the keyboard,** if the jump comes with the swipe that brings up the keyboard. The box gives way a little past the keyboard and takes the chat along and back (`BoxMotion.lift`). It also goes to the height the keyboard had the last time, and corrects itself when the real one is different.

To tell them apart on the iPhone: scroll a long chat up a little, then make the box larger and smaller. If nothing jumps there, it is 1 or 2, as only a chat at its end is moved.

It is right that the chat moves when the normal box changes its height, such as with another line of text.

No test would have noticed: `testStretchingTheMessageBox` only looks at the box, and `testTheBoxLeavesTheChatInPlace` only at where the chat is in the end.

To fix it:

1. The box reports its height without the stretch from one place, so that there is nothing to cancel out. Ignoring the height while the box is stretched would be simpler, but would miss real changes.
2. A test that looks at the place of the chat in every frame while the box grows and shrinks, at the end of a chat, scrolled up, and while a reply is written.

## Opening a locked assistant

The padlock that opens, "Unlock" and "Cancel" were replaced in v0.4.1, see [a still padlock](#a-still-padlock). The order stayed.

**Done in v0.4,** in the order below. The curtain comes for the tap, Face ID asks over it, and what changes below it changes before the padlock is open.

Bug 9. What the owner wants (1 January 2027):

1. A locked assistant is tapped.
2. The screen with the padlock comes.
3. Face ID asks, over that screen.
4. Once it is done, the padlock moves and clicks open.
5. The screen with the padlock goes smoothly, and the app is there again.

### Why it is the other way round

Read from the code, not confirmed on an iPhone.

- **Nothing covers the screen before Face ID.** The sheet of assistants calls `Lock.open`, which asks at once. The assistant is only selected afterwards, and the curtain (`AppModel.curtain`) only comes for what is already on screen. The padlock that opens is the tiny one on the assistant's picture, where it is hardly seen.
- **The padlock afterwards is most likely the cover for the app switcher, by mistake.** It comes when the app is `inactive` with something private on screen, except while Face ID asks (`isAsking`). Face ID makes the app `inactive` too. iOS seems to give the answer a moment before the app is active again. `isAsking` is off by then, and 0.42 seconds later the private assistant is selected: private, inactive and not asking, so the cover comes until iOS reports the app as active.

To tell on the iPhone: that cover is a grey padlock alone. The real locked screen also has the name of the assistant and the button "Unlock".

The same mistake is possible in other places: after five minutes away, where the locked screen would be swapped for the grey padlock before it goes, and when a private assistant is opened while another one is on screen.

The tests cannot notice it. They answer in place of Face ID (`Demo.face`), so the app never becomes `inactive`.

### To fix it

1. `Lock.open` first brings the curtain for the assistant that was tapped, and Face ID asks once that is on screen.
2. The app counts as asking until it is active again, not only until the answer is there. In the background it stays covered in any case.
3. The padlock opens, with its click, only when the app is active again. Now it could do so while Face ID is still in front of it.
4. The assistant is selected and the sheet closed under the curtain, so that neither is seen. Then the curtain goes.
5. It stays one and the same view from the first moment to the last. `CurtainWindow.show` makes a new one for each change now, which would cut off the padlock's movement.
6. The same for every way in: the sheet, the settings of a private assistant (`LockedPage`), deleting one, and coming back after five minutes.
7. A test in which the app is `inactive` for a moment after the answer.

The curtain has the background colour of the app, so it is black in dark mode and light in light mode.

When Face ID fails or is cancelled, the padlock screen stays, with "Unlock" to try again and "Cancel" to go back to where the assistant was tapped (decided by the owner).

## A still padlock

**Done in v0.4.1.** The curtain is one still, grey padlock, the same as in the app switcher.

- Refused where something was tapped, it goes and nothing below it has changed. That also holds for the settings, the deleting and the edit button of a private assistant.
- Refused where nothing was tapped, the app goes to the default assistant in a new chat below the curtain, which goes 0.6 seconds later, once everything is at rest.
  A page of a private assistant over an ordinary chat is closed instead, and that chat stays.
- Text typed in a private chat is kept and comes back in its assistant. A private chat that is temporary is gone, as it is whenever another chat is opened.
- **When every assistant is private there is nothing to fall back to.** The app then stays locked, and only there a tap on the padlock asks again. Otherwise it could not be opened any more without closing it. This is the one exception to "nothing to tap".
- Whoever leaves the app while Face ID asks is asked again on coming back, and not taken for refused.
- The tick that is felt went with the movement.

Bug 12, asked for on 2 January 2027. It replaces what was decided for bug 9 about a padlock that clicks open and about "Unlock" and "Cancel", and the lock click (16 in [later.md](later.md)).

What the owner wants:

1. A blank padlock screen comes, with Face ID over it.
2. It is a still overlay: no name, no buttons, nothing to tap and no movement of the padlock.
3. Face ID succeeds: the overlay goes and the assistant is there.
4. Face ID fails or is cancelled: the overlay goes and the assistant is not opened. To try again, the assistant is tapped again.

To take care of when it is built:

- Every way in: the assistants sheet, the settings of a private assistant (`LockedPage`), deleting one, and coming back after five minutes (`CurtainView`, `LockedView`, `Lock.open`).
- Where nothing was tapped, as after five minutes away with a private chat on screen, there is nothing to go back to. Decided by the owner: the app always falls back to the default assistant, in a new chat, and only once that is in place does the overlay go, so that nothing private is seen. The default assistant is the one the app starts on (`Settings.startAssistant`), which is never a private one.
- A settings page of a locked assistant goes back to where it was opened from.
- The tick that is felt as the padlock opens is taken to go with the animation.
- The cover in the app switcher stays, and so does the small padlock on the assistant's picture, without its movement.
- The tests in `PrivateTests` that use the buttons have to change.

## Companies and model names

**Done in v0.4.1,** with the grouping. What came out of the notes below:

- "(Hydrogen)" was not OpenRouter's: its name is "Gemini 4 Hydrogen", and the app put the brackets there. Rows have none now.
- The names outside the sheet, as on the model's button, stay as they were: "Gemini 4 (Hydrogen)".
- A long name takes a second line beside the price.

Bug 13, asked for on 2 January 2027. The owner likes the layout of the new model sheet, but not how it is organised: Google appears as "Gemini",
and the models under it read oddly, such as only "4 (Hydrogen)".

What the owner wants:

1. The top level is a list of companies, each under the company's name: Google, xAI.
2. Under a company are all its models, each with its full name: "Gemini 4", "Grok 4", and so also "Gemma 4" under Google.

To take care of when it is built:

- The same for every company, so that none is named after its models: "Anthropic" with "Claude Opus 5", "Moonshot AI" with "Kimi K2", "OpenAI" with "GPT 5".
- The familiar names (`ModelName.familiar`) and the cutting of the name from a row (`ModelFolder.Item.short`) are what do this now. Both replace what is
  in [model-sheet.md](model-sheet.md), which has to be updated, with the tests of the names.
- Only the names change. The icons stay as they are, such as that of Gemini for Google (decided by the owner).
- "(Hydrogen)" is taken to be part of the name OpenRouter gives, and then stays, as "Gemini 4 (Hydrogen)". To check.
- Long full names must still fit a row beside the price.

How a company's models are grouped is agreed too, with a picture: [model-grouping.md](model-grouping.md).

## The blur after the settings

**Done in v0.4:** every movement of the sidebar begins with a new animation of the blur, as iOS may have ended or dropped the one from before while the chat was under a page.

Bug 10. To look into and fix: whatever the cause is, it must not happen.

The owner saw it but cannot bring it back reliably. Their guess is that it takes a while deep in the settings, perhaps with something changed there, before going back.

What follows is read from the code, not yet seen in a test or confirmed on an iPhone.

iOS has no blur of a chosen strength. `BlurView` starts an animation towards a full blur and holds it at 12 percent. Closing the sidebar turns that back to 0 in the first quarter of the way (`SheetController.focus`).

**Possible: after the settings that animation no longer has hold of the blur.**

- While a page is open, iOS takes the chat and the sidebar off the screen. When they come back, `BlurView.didMoveToWindow` calls `renew`, which makes a new animation at once, in the middle of the change of pages.
- An animation that is started so early may be dropped by iOS, or be finished at once. The blur is then there, but `focus` has no effect on it.
- At the end of the way `BlurView.rest` removes the blur altogether, which fits that it goes all at once.

Without a visit to the settings none of this happens: the blur was ended properly when the sidebar had opened (`rest`), and a new animation is made as it closes. After `renew` nothing calls `rest`.

`renew` runs after every visit to a page, so this alone does not explain why it only happens sometimes. Either it depends on the exact moment, or something else has to come on top. To try, with the sidebar open before and after:

- A short visit to the settings, and a long one several pages deep.
- Changing between light and dark there, or having iOS do it. `renew` runs then too, while the blur is off the screen.
- Leaving the app while the settings are open, and coming back. The same.
- Changing something else under Appearance.
- Going back with the button, and with a swipe.

To tell on the iPhone when it happens again: come back from the settings, pull the sidebar half closed and hold it there. The chat should be sharp. If it is blurred, the finger has no effect on the blur, and this is the cause.

To fix it:

1. Every movement of the sidebar starts with a new animation, never with one from before.
2. Back from a page, the blur is set only once the change of pages is done, and is then ended as after opening (`rest`).
3. A test that holds the sidebar half closed after the settings and compares the chat with the same without them, for each of the ways above.

The first two are worth doing even if it cannot be brought back, as they remove the weak spot. It can only be called fixed once it has been brought back in a test, or has stayed away on the iPhone for a while.

## Deleting an assistant

Bug 11, reported on 2 January 2027.

What was seen: in Settings, Assistants, a swipe on an assistant and then Delete. There is what seems to be a loading time, with no visual indication.

### What the owner wants

1. The delete runs on a background thread.
2. The assistant swipes away and disappears at once.
3. The deleting goes on in the background.
4. Deletes stack, so that the owner can swipe several away quickly and get back to what they were doing.

This replaces the first idea, a spinner in place of the row's chevron. No spinner and no other sign of progress is wanted.

Decided by the owner, when asked:

- **Each delete keeps its confirmation** ("Delete “name”? Its chats and memories are deleted too. This cannot be undone."). No selection mode and no deleting without asking. So: swipe, Delete, confirm, the row is gone, on to the next.
- **Only assistants.** Deleting memories, files, chats and other things stays as it is.
- **A delete that was cut short is finished silently** at the next launch, when the app was closed, or ended by iOS, while it was under way. It was confirmed already.

### Why it happens

Read from the code, not measured or seen on an iPhone.

The button of the alert in `AssistantsPage` calls `Engine.deleteAssistant`, which does all the work at once on the main actor. So the app is frozen until it is done. The row can only go at once, and the next one be swiped, once the work has left the main actor.

`Store.deleteAssistantData` deletes the chats one by one with `Store.deleteChat`, and each of them:

- reads and parses the whole chat, only to learn the names of its files,
- deletes from the search index by `chat_id`, which is `UNINDEXED` in that FTS5 table, so most likely the whole index is read for each chat,
- then `deleteUnused` searches all of `message_node` once for each file of the chat.

The time therefore grows with the assistant's chats and files, and also with everything else that is stored. Which part costs the most is to be measured before it is made faster.

The delay is taken to be the one after the confirmation. If something is also slow between the swipe's Delete and the alert (a locked assistant asks for Face ID there), that is another matter ([bug 9](#opening-a-locked-assistant)).

### Behind it

A proposal; whoever builds it may find a better way.

- At the confirmation, on the main actor: stop its replies, move to another assistant if needed, and take it out of everything that is shown. None of this waits for the database.
- One queue then does the deleting, one after another, off the main actor. Running them really at once gains little, as `Database` has one connection and calls take turns.
- `Database`'s lock also makes the main actor wait when it reads during a delete (`reload`, opening a chat). No transaction may span a whole assistant; the app has to stay smooth meanwhile.
- Which ones are waiting is written down before the work starts, and read at launch. Running a delete again after half of it was done must work.

### What is easy to get wrong

- **The last assistant.** `actions` offers Delete while there are more than one. Those waiting to be deleted no longer count, or all of them can be deleted.
- **The open or chosen assistant.** Today the app moves to a new chat of another one after the delete. That has to happen at the confirmation, and not to an assistant that is also waiting, nor to one that asks for Face ID.
- **Gone everywhere:** this page, the assistants sheet, the drawer, the starters under Chats, moving a chat, and search results with its chats.
- **Replies and memories.** Replies being written for it are stopped at the confirmation, as now. A memory consolidation under way (`MemoryKeeper`) must not write memories back after they are deleted.
- **Other work on the same data:** `deleteExpired`, temporary chats, backups and restoring. A backup made meanwhile should not bring back half an assistant.
- **A failure.** `deleteAssistant` now removes the assistant from the settings even if deleting its data failed. Instead the assistant comes back and an alert says what went wrong, on whatever page the owner is by then. Some of its chats may be gone. The queue goes on with the next one.
- **Staying awake.** If the app goes to the background, ask iOS for the time to finish. What is left is done at the next launch.

### Tests

- Core (`swift test --package-path Core`): several deletes queued, the last assistant kept, a delete finished after a restart, a failing one, the chosen assistant being deleted.
- A screen test: delete one with many chats, see the row gone at once, delete a second one and leave the page meanwhile. The demo data is too small for a delete to take long, so it needs a way to make one slow.
- Try it on the iPhone with an assistant that has many chats and files.

## Seen once in a test, cause not known

None but the first came back when the test was run again. Worth a look if it happens a second time or is reported from an iPhone.

| Test | What happened |
|---|---|
| `testAssistantPanel` | Pulled down fast by its list, the assistants sheet stayed open. On the code of v0.1.2, and again on v0.3: the pull was only 118 points long and sprang back. It is longer in the test now |
| `testSavingATemporaryChat` | Two minutes of waiting after each tap on Temporary Chat and Save Chat, as if the app did not come to rest, until the time was up. It was the first test on its Mac. On the code of v0.2 |
| `testRetryingAFailedReply` | The keyboard was there for the app, and the box had made room for it, but the simulator drew neither for 30 seconds. On the code of v0.3 |
| `testSearchFiltersTheDrawer` | The button that ends the selection of chats could not be tapped, the last step of the test. In the run that released v0.3. It passed before and after that on the same code |
| `testFirstOpen` | A minute of waiting before and after each step while the keyboard was up, as if the app did not come to rest, until the time was up. Nothing moved on the page, and the key was checked as it should be. On the code of v0.4. It passed in two other runs of v0.4, and a test of the full run may now take ten minutes |

## Long instructions

Bug 14, reported on 2 January 2027, after v0.4. Found in the code:

- **Every letter goes into the settings of the whole app** (`InstructionFields.write`). All that reads them is drawn anew: the page, the chat and the sidebar below it. The chat then also counts the tokens of the instructions again,
  which takes longer the longer they are (`Engine.overhead`).
- **The field is a `TextField` of SwiftUI with `lineLimit(4...16)`** in a row of a list. It is measured as a whole for each letter, and then scrolls inside a list that scrolls as well.

What the owner wants:

1. Typing stays as fast in a long text as in a short one.
2. No button for the full screen.
3. While nobody types in it, the field has a fixed height. While someone does, it is as high as all of its text and grows along.
4. The keyboard goes with a swipe down, as everywhere in iOS. It did not here: the field scrolled by itself, so the swipe never reached the page, which closes the keyboard.
5. Swiping the keyboard down is not the same as being done. It is done to read what was written: the field stays open, nothing scrolls, and a tap in the text brings the keyboard back. Only the tick at the top closes the field.
