# Changes to make next

Collected first, then made all at once. Nothing here has been started.

| # | What is wanted | Notes |
|---|---|---|
| 1 | The bar with Statistics, Settings and the assistant at the bottom of the sidebar keeps its full size | It no longer shrinks to the assistant alone while the list is scrolled down (`DrawerBars`, `DrawerBottom`, `testBarsOfTheDrawer`) |
| 2 | One swipe from the bottom no longer opens the expanded text field; that takes a second swipe | Agreed, details below |
| 3 | A small line at the top of the text field, as a handle | Agreed, details below |

## The text field (2 and 3)

Agreed with a mockup that can be dragged. It has three states:

| State | Handle | Swipe up | Swipe down |
|---|---|---|---|
| At rest, no keyboard | No | Goes to the keyboard and no further | - |
| Small, on the keyboard | Yes | Expands | Closes the keyboard |
| Expanded | Yes | - | Small again, the keyboard stays |

The first swipe:

- The field is under the finger up to its place on the keyboard, and the keyboard opens when it gets there.
- Pulled on in the same swipe, it follows the finger, heavier the further it goes: `full + 240 * (1 - exp(-(way - full) / 240))`, as before `02d0b5c`. It moves as a whole and does not get taller.
- Let go, it springs back onto the keyboard, however far or fast it was pulled. It never expands in this swipe.
- Let go early or flicked back down, it returns to rest, by the same limits as now.

The second swipe, from the open keyboard, works as it does now: the field gets taller under the finger, and a flick or a fifth of the way is enough.

The handle:

- 36 x 5 points with round ends, in the middle, 6 points below the top edge of the field, above the text. The field does not get taller for it.
- The grey of the handle on a sheet of iOS (`tertiaryLabel`), in light and dark.
- It fades in over about 0.25 s once the field has settled on the keyboard, also when a tap opened the keyboard, and fades out as the keyboard closes. It is not there during the first swipe.
- It stays while the field expands, and while it is expanded.
- It only shows what a swipe does. The swipes work on the whole field, as now.

In the code: `BoxMotion.lift` and `endLift`, `Composer`. `testOneSweepOpensTheTallBox` has to become a test that one sweep does not expand the field and a second one does, with the handle checked in all three states.
