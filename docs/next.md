# Changes to make next

Collected first, then made all at once. Nothing here has been started.

| # | What is wanted | Notes |
|---|---|---|
| 1 | The bar with Statistics, Settings and the assistant at the bottom of the sidebar keeps its full size | It no longer shrinks to the assistant alone while the list is scrolled down (`DrawerBars`, `DrawerBottom`, `testBarsOfTheDrawer`) |
| 2 | One swipe from the bottom no longer opens the expanded text field | As it was before `02d0b5c`: the first swipe brings the field up to the keyboard. Past that place it follows the finger, heavier the further it goes, and springs back. Only another swipe up expands it (`BoxMotion.lift` and `endLift`, `testOneSweepOpensTheTallBox`) |
| 3 | A small line at the top of the text field, as a handle, shows that the next swipe up expands it | Only while the keyboard is up and the field is small. Not at rest, and not once it is expanded. The mockup shows it |
