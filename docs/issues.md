# Issues seen in the build of 29 December 2026

Kept as a record, all settled before v0.1. Later ones are in [bugs.md](bugs.md).

From two screen recordings of an iPhone and from the screen tests. "Fixed" means changed in the code; the last column says how it is checked.

| # | What was seen | Why | State |
|---|---|---|---|
| 1 | A large gap between the folders and the first chat, with the sort button on a line of its own | The row of folders got the room that the list leaves free at its bottom | Fixed, `testBarsOfTheDrawer` |
| 2 | Titles of days ran across the status bar, the avatar, the name and the search | The blur of iOS leaves out section titles | Fixed, `testBarsOfTheDrawer` |
| 3 | Chats could be read through the title that waits below the folders | The title had no background | Fixed, picture 52 |
| 4 | Chats could be read through and between the buttons at the bottom | Nothing faded them | Fixed, picture 49 |
| 5 | "Network Assis..." although there is room, and the letters came apart while the bar changed its size | The name could not get smaller | Fixed, picture 49 |
| 6 | "No results" and old chats lay across each other during a search | Lists were faded into each other | Fixed, `testSearchFiltersTheDrawer` |
| 7 | A chat was seen twice while it was pinned or unpinned | It moved while its row was still swiped aside | Fixed, `testPinningWithASwipe` |
| 8 | Swiping an open pin closed moved the whole chat instead | iOS 27 moves the row in another way than was looked for | Fixed, `testPinningWithASwipe` |
| 9 | The assistants sheet closed at the smallest pull down | The pull that goes with its way of opening closed it. Open, it is now a plain sheet | Fixed, `testAssistantPanel` |
| 10 | Its list was cut and pushed aside while it closed | iOS makes the sheet narrower, not what is in it | Fixed, video |
| 11 | Statistics and Settings came back a second after the sheet was gone | They waited for the very end | Fixed, video |
| 12 | In a new chat, text could be read behind the clock and the bar until the chat was once scrolled to its start | The blur of iOS began only then, so the app had one of its own for a while. With v0.1 it is the one of iOS again, which now works there | Fixed, `testTheBarOverANewChat` |
| 13 | Holding a long message made the rest of it vanish, and it came back with a jump | iOS hides the whole view it lifts a part of | Fixed, `testMenuOfALongMessage` |
| 14 | Delete was cut off in that menu | The lifted part was too tall | Fixed, `testMenuOfALongMessage` |
| 15 | The menu for selected text covered the first lines of it | It was placed by a point | Fixed, `testSelectingInABubble` |
| 16 | A swipe up on the text field near the cursor moved the cursor instead | The magnifier of iOS was first | Fixed, `testStretchingTheMessageBox` |
| 17 | "New chat" shone through the tall text field | It lay behind the glass | Fixed, `testASweepStopsAtTheKeyboard` |
| 18 | The keyboard covered the buttons of the text field for a moment when a message is edited | The box started a frame or two later | Changed, only an iPhone shows it |
| 19 | "Thought for 0.0 seconds" | Some models send their thinking in one piece | Fixed |
| 20 | The names of the folders in the models menu were grey, and rows ran through them | Section titles of iOS | Fixed, `testModelFolders` |
| 21 | Pulled up, the assistants sheet had an empty strip at the bottom | Its list kept its height | Fixed, video |
| 22 | Text jumped a little while it was read from the top and a long reply went on below | Lists moved apart as a whole, half a "1." or "-" was drawn as text, tables changed their width with every letter, and the whole reply was laid out again for each letter nobody saw. A small way up did not stop the chat from following | Fixed, `GrowingTests`, `testReadingWhileTheReplyGrows` |
| 23 | A swipe up that begins at the cursor left the menu with Select and AutoFill open | iOS takes the swipe for a hold on the cursor | Fixed, `testStretchingTheMessageBox` |

Not a fault: the text field rises before the keyboard on a swipe up, as decided.
