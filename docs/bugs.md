# Bugs and issues

Reported on the finished build after v0.1.

| # | Where | What happens | Fixed in |
|---|---|---|---|
| 1 | Assistants sheet | It does not expand fully. With many assistants it opened as a strip at the bottom: the list is empty for a moment at first, and that was taken for its height. It could not be pulled up either. Tests: `testPullingUpAFewAssistants`, `testPullingUpManyAssistants` | v0.1.1 |
| 2 | Settings, About | The version reads "0.1". It should have the v, so "v0.1.1" in this release. This replaces the plan for v0.1, which had the number alone. Test: `testTheVersionInAbout` | v0.1.1 |
| 3 | Swiping a screen | The corner radius changes visibly while the finger is still down, near the end of the swipe. It should stay the radius of the iPhone's screen for as long as the screen is held or moving, and change only after letting go, once it is at rest, so that the change is never seen. The radius follows the position (`Corner.moved`, over the first 14 points). The same for a page that is swiped back. Test: `testCornersUnderAFinger` | v0.1.1 |
| 4 | A chat, opening "Thought for" | The whole chat jumps down about 72 points and slides back, and the thought text is drawn over the heading while it opens. Closing is smooth. From a screen recording. The list was taller than its host until `ChatScroll.grew()`, and iOS centres what is too tall, so the chat moved by half the growth of the block. It is never taller now (`MessageList`). Measured in each frame: 43 points before, 0 now. Test: `testThinkingOpensDownwards` | v0.1.1 |
| 5 | Sidebar | A swipe to the left sometimes does not close it. Reported on the selected chat and after a chat's menu, but it was the same everywhere: a short or slow swipe sprang back, as it had to come about half the way. A quarter is enough now. Still as iOS has it: a finger that rests on a chat for about 0.4 seconds opens its menu, and a swipe on a chat that shows its pin only puts that chat back. Test: `testClosingTheListWithASwipe` | v0.1.2 |

No bug in this list is open.

## Seen once in a test, cause not known

Neither came back when the test was run again. Worth a look if it happens a second time or is reported from an iPhone.

| Test | What happened |
|---|---|
| `testAssistantPanel` | Pulled down fast by its list, the assistants sheet stayed open. On the code of v0.1.2, and again on v0.3: the pull was only 118 points long and sprang back. It is longer in the test now |
| `testSavingATemporaryChat` | Two minutes of waiting after each tap on Temporary Chat and Save Chat, as if the app did not come to rest, until the time was up. It was the first test on its Mac. On the code of v0.2 |
| `testRetryingAFailedReply` | The keyboard was there for the app, and the box had made room for it, but the simulator drew neither for 30 seconds. On the code of v0.3 |
| `testAnsweringManyQuestions` | The field for a typed answer was not there 5 seconds after a tap on "Something else…". In the run that released v0.3; on the same code it had passed an hour before |
| `testSearchFiltersTheDrawer` | The button that ends the selection of chats could not be tapped, the last step of the test. In the same run, and it had passed before as well |
