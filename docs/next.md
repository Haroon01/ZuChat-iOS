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
| 8 | OpenRouter is the only provider. All the code for having many goes | Wanted. Details below |
| 9 | The settings are overwhelming, and get a new structure | A mockup was made and waits for a yes. Details below |
| 10 | A context window per assistant; the one in the settings is only the default | Wanted. Details below |
| 11 | Every model of OpenRouter is there by itself, checked every 24 hours | Wanted. Details below |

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

## Only OpenRouter (8)

- One page "OpenRouter" in the settings: the API key, whether it works, the balance, a link to openrouter.ai, and removing the key. The key is checked as soon as it is entered, in place of "Test Connection".
- What goes from the interface: the list of providers, adding, turning off and deleting them, their name, base URL, API path, Response API, past reasoning, Vertex AI, prompt cache, and the request for the balance.
- What goes from the core: `ClaudeMessages`, `Google` and `Responses`, `Provider.Kind`, `Provider.builtIn`, `QuotaQuery`, and everything that chooses between them. `ChatCompletions` stays, as OpenRouter speaks it. Web Search in the plus menu goes with them: it was never there for OpenRouter (`supportsBuiltInSearch`).
- Models get their name, abilities and context length from OpenRouter. They are no longer added or edited by hand; see 11.
- The models sheet has no headings and no buttons for providers.

To take care of:

- The key and the models already saved for OpenRouter have to stay (`d5734028-d39b-4d41-9841-fd648d65440e`, or any provider whose host is openrouter.ai).
- An assistant, a chat or a default that uses a model of another provider falls back to the default model, and the app does not stop working if that is gone too.
- Backups from Android and from older versions still open. Their other providers are left out.
- Keys of other providers are gone from the iPhone after the update. The changelog has to say so.
- Old chats keep their messages, costs and model names.

## The settings (9)

One page with eight entries, without subtitles, each with its value at the right:

| Entry | In it |
|---|---|
| OpenRouter | As above. Without a key it says "Add a key" |
| Models | Used for: chats, titles and summaries, memory. How many models there are, when they were last checked, and Check Now. Name chats automatically, and the prompt for titles |
| Assistants | The list, and per assistant: name and picture, instructions, model, context window, memory, tools, tags, background, and Advanced |
| Appearance | A preview, colours and glass, font and size, what is shown in a chat, and a page for code blocks |
| Chats | Notifications, new chat on launch, after sending, Return, haptics, private keyboard, context window, summaries of long chats, long text as a file |
| Backup | Back up, restore, what to include, the reminder. No tabs |
| Storage | Files, cleaning up, the search index, deleting all chats |
| About | As now |

- "Preferences" and the page for notifications go. No page has tabs in it.
- The thinking strength is set in the sheet that chooses the model, everywhere: for chats, titles, memory and assistants. The slider (`ReasoningPicker`) then goes altogether, unlike what 7 says.
- Advanced of an assistant: temperature, top P, longest reply, streaming, private keyboard, message template, replacement rules. Everything else of "Basic Settings" and "Prompts" is on the page of the assistant or in its instructions.
- Nothing is lost but what 8 takes away. The mockup lists where each old setting went.
- `Route`, `SettingsTests`, `PageTests` and the names in `Walk` have to follow.

## The context window (10)

- A number of tokens, in place of "Context Message Limit", which counts messages and goes (`contextLimit`).
- A slider of iOS with ten stops, from left to right: Unlimited, 500, 1,000, 2,000, 5,000, 10,000, 20,000, 50,000, 100,000, Max. The chosen value stands above it at the right. Max says how much that is for the model in use, such as "Max (200,000)".
- Under Chats in the settings is the default. It starts with Max.
- On the page of an assistant is a switch "Own Context Window". Off, the default counts. On, the same slider is below it and its value counts.
- Unlimited: the whole chat is always sent, and the model's error is shown should it be too long. Max: as much as the model can take, and the oldest messages are left out before it gets too long.
- With a number, the oldest messages are left out once the instructions, tools, memories and messages come to more than that. The newest message is always sent. What is left out stays in the chat. A number above what the model can take counts as Max.
- The app has no tokenizer of its own. It goes by the counts that OpenRouter reports with each reply, and estimates the rest, so the limit is not exact to the token.
- A reply with its tool calls stays together, as `limited(to:)` does it now. Messages are left out in larger steps, as the prompt cache of the provider starts anew each time.
- "Summarise Long Chats" and Compress History only work with Unlimited or Max, as now without a limit on messages. With a small window every message would make a new summary.
- The header, the plus menu and the line under a reply show this window as the limit; with Unlimited, that of the model.
- An assistant that has a limit on messages now starts with the default after the update.

## All models of OpenRouter (11)

- The whole list is loaded and kept, with name, abilities, context length and price. Nothing has to be picked first, and the page for picking goes.
- Checked when the app opens or comes back, if the last check is 24 hours old, and by Check Now. iOS does not let an app count on running by itself every 24 hours, so there is no check while it is closed.
- One request does this and the prices, which are read from the same list once a day already (`Engine.loadPrices`).
- New models turn up in their company's folder. Those that OpenRouter took away go, but a model that a default, an assistant or a chat uses stays named there and says that it is no longer offered.
- Without a connection, the last list is used. A failed or empty answer never replaces it.
- Only models that write text. Favourites stay, and models saved now keep their ids so that chats and assistants still find them.
- The list is kept in a file of its own, not in the settings, and stays out of backups.
- With several hundred models, the sheet has to open and search without a delay. Folders stay closed at first, as now.
