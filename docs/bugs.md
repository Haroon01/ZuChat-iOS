# Bugs and issues

Reported on the finished build after v0.1.

| # | Where | What happens | Fixed in |
|---|---|---|---|
| 1 | Assistants sheet | It does not expand fully. With many assistants it opened as a strip at the bottom: the list is empty for a moment at first, and that was taken for its height. It could not be pulled up either. Tests: `testPullingUpAFewAssistants`, `testPullingUpManyAssistants` | v0.1.1 |
| 2 | Settings, About | The version reads "0.1". It should have the v, so "v0.1.1" in this release. This replaces the plan for v0.1, which had the number alone. Test: `testTheVersionInAbout` | v0.1.1 |
| 3 | Swiping a screen | The corner radius changes visibly while the finger is still down, near the end of the swipe. It should stay the radius of the iPhone's screen for as long as the screen is held or moving, and change only after letting go, once it is at rest, so that the change is never seen. The radius follows the position (`Corner.moved`, over the first 14 points). The same for a page that is swiped back. Test: `testCornersUnderAFinger` | v0.1.1 |
| 4 | A chat, opening "Thought for" | The whole chat jumps down about 72 points and slides back, and the thought text is drawn over the heading while it opens. Closing is smooth. From a screen recording. The list was taller than its host until `ChatScroll.grew()`, and iOS centres what is too tall, so the chat moved by half the growth of the block. It is never taller now (`MessageList`). Measured in each frame: 43 points before, 0 now. Test: `testThinkingOpensDownwards` | v0.1.1 |
| 5 | Sidebar | A swipe to the left sometimes does not close it. Reported on the selected chat and after a chat's menu, but it was the same everywhere: a short or slow swipe sprang back, as it had to come about half the way. A quarter is enough now. Still as iOS has it: a finger that rests on a chat for about 0.4 seconds opens its menu, and a swipe on a chat that shows its pin only puts that chat back. Test: `testClosingTheListWithASwipe` | next release |
