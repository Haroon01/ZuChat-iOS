# Changes to make next

Collected first, then made all at once. Nothing here has been started.

| # | What is wanted | Notes |
|---|---|---|
| 1 | The bar with Statistics, Settings and the assistant at the bottom of the sidebar keeps its full size | It no longer shrinks to the assistant alone while the list is scrolled down (`DrawerBars`, `DrawerBottom`, `testBarsOfTheDrawer`) |
| 2 | One swipe from the bottom no longer opens the expanded text field; that takes a second swipe | Agreed, details below |
| 3 | A small line at the top of the text field, as a handle | Agreed, details below |
| 4 | The assistants open in a plain sheet of iOS instead of the one that grows out of its button | Agreed, details below |
| 5 | Bug: after "Select and Copy", a tap on the text field leaves the message in its form for selecting | Its text then sits about 2 points higher and quotes are a little darker, also after the chat is opened again. Only a touch in the chat ends it (`ChatScroll.touched`); a tap on the text field, opening the sidebar or leaving the chat has to end it too. Not when the selected text only loses the cursor, as Look Up and Share need the message to stay. Seen in picture 62 of `testSelectingInABubble`, which does not check it yet |
| 6 | The button for the model in the text field shows the model's friendly name beside its icon, in a small pill | The same clean name as in the models menu: `ModelName(model)?.title ?? model.title`, such as "Gemini 3.1 (Flash Lite)". One line; the plus and send buttons keep their place, so a long name ends in "...". The pill is a plain grey fill, not glass. Without a model it says "Select Model". In `Composer` |
| 7 | The light bulb goes from the text field. The thinking strength is set in the models sheet, or by holding the pill | Agreed, details below |

For all of these: only what iOS brings itself, used as Apple means it. No parts built by hand to look like iOS, and no workarounds to make iOS do something else.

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

## The assistants sheet (4)

Agreed with a mockup. A menu, a menu above the chat, a row of pictures and a full page were looked at and turned down.

- The assistant button in the sidebar opens a standard sheet that slides up from the bottom (`.sheet` with `presentationDetents` and the drag indicator).
- It looks as iOS draws it, with the small gap at the sides and the bottom while it does not fill the screen. It is not made to reach the edges.
- As tall as its list, up to about three quarters of the screen. A longer list scrolls in it.
- The title "Assistants" with a plus for a new one. Each row has the picture, the name, and a tick for the current assistant.
- A tap on a row switches to that assistant and closes the sheet.
- It closes by a swipe down, also on the list while that is at its start, or by a tap above it. A short pull springs back. All of this is up to iOS.
- No info button in the rows. Holding a row shows a menu that opens the settings of that assistant.
- The filter for tags is only there if there are tags.
- Statistics and Settings stay where they are while the sheet is open: they no longer gather into the button.

This takes away `PanelSource`, `growingPanel`, the zoom transition and its switching on and off, `panelHeight`, and `DrawerBars.gather`. With change 1 nothing may be left of `DrawerBars`. `testAssistantPanel` has to follow, and `project.md` where it tells how the assistants grow out of their button.

## The model's pill and the thinking strength (6 and 7)

Agreed with a mockup.

The pill in the text field:

- Icon, friendly name, and the thinking strength in grey after it, such as "Claude Sonnet High". On Auto, or with a model that cannot think, only the name.
- A plain grey fill, not glass. It stands at the left end of the row, where the icon and the light bulb were.
- One line. A long name ends in "..."; the strength is not cut off. The plus and send buttons keep their place.
- A tap opens the models sheet.
- Holding it opens a menu of iOS with Off, Auto, Low, Medium, High, XHigh and Max, and a tick at the current one. With a model that cannot think, holding does nothing.

The models sheet:

- A row "Thinking" between the search and the list, with the current strength at its right end. A tap opens the same menu (a `Picker` in the menu style).
- With a model that cannot think, the row is greyed out and says "Not for this model".

What stays as it is:

- The strength is saved with the assistant, or with the chat if that has settings of its own (`Engine.setReasoning`), not with the model. It is the same after another model is chosen.
- Temperature and the other values stay in the settings of the assistant.

This takes away the light bulb button and its sheet with the slider. The slider itself (`ReasoningPicker`) stays, as `ModelsPage` in the settings uses it too. `testSheets` takes a picture of that sheet and has to follow.
