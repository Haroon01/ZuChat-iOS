# Changes made for v0.1

Kept as a record. What comes next is in [later.md](later.md).

All of these are in v0.1. They were collected first, then made in one go, in eight batches, each on a branch of its own. The notes below are the plan as it was agreed.

| Batch | Changes |
|---|---|
| 1. Release and identity | 21, 22, 23, 24 |
| 2. Sidebar | 1, 4 |
| 3. Text field and keyboard | 2, 3, 5, 14, 15 |
| 4. OpenRouter and models | 8, 11, 12, 13, 19 |
| 5. The model's pill and thinking | 6, 7 |
| 6. Settings and context | 9, 10, 16, 18 |
| 7. Temporary chats and emoji | 17, 20 |
| 8. The bar over a chat | 25 |

Agreed on 30 December 2026, before the start:

- With Apple's model for titles, "Same as above" for memory means the model of the chats, as Apple's model only writes titles.
- A temporary chat has no "Create a fork": opening the fork would delete the chat it came from.
- The card at the top of the settings that asks to allow notifications stays.
- The next version is v0.1.

| # | What is wanted | Notes |
|---|---|---|
| 1 | The bar with Statistics, Settings and the assistant at the bottom of the sidebar keeps its full size | It no longer shrinks to the assistant alone while the list is scrolled down (`DrawerBars`, `DrawerBottom`, `testBarsOfTheDrawer`) |
| 2 | One swipe from the bottom no longer opens the expanded text field; that takes a second swipe | Agreed, details below |
| 3 | A small line at the top of the text field, as a handle | Agreed, details below |
| 4 | The assistants open in a plain sheet of iOS instead of the one that grows out of its button | Agreed, details below |
| 5 | Bug: after "Select and Copy", a tap on the text field leaves the message in its form for selecting | Its text then sits about 2 points higher and quotes are a little darker, also after the chat is opened again. Only a touch in the chat ends it (`ChatScroll.touched`); a tap on the text field, opening the sidebar or leaving the chat has to end it too. Not when the selected text only loses the cursor, as Look Up and Share need the message to stay. Seen in picture 62 of `testSelectingInABubble`, which does not check it yet |
| 6 | The button for the model in the text field shows the model's friendly name beside its icon, in a small pill | The same clean name as in the models menu: `ModelName(model)?.title ?? model.title`, such as "Gemini 3.1 (Flash Lite)". One line; the plus and send buttons keep their place, so a long name ends in "...". The pill is a plain grey fill, not glass. Without a model it says "Select Model". In `Composer` |
| 7 | The light bulb goes from the text field. The thinking strength is set in the models sheet, or by holding the pill | Agreed, details below |
| 8 | OpenRouter is the only provider. All the code for having many goes | Agreed, details below |
| 9 | The settings are overwhelming, and get a new structure | Agreed, details below |
| 10 | A context window per assistant; the one in the settings is only the default | Agreed, details below |
| 11 | Every model of OpenRouter is there by itself, checked every 24 hours | Agreed, details below |
| 12 | In the models sheet, the folders of OpenAI, Anthropic, Google, xAI and Meta come first, in this order | Agreed, details below |
| 13 | A model that is offline cannot be chosen, found out without using tokens | Agreed, details below |
| 14 | The stop button in the text field is red while a reply is written | The red that iOS uses for destructive buttons (`Color.red`, which is `systemRed` in light and dark) in place of the colour of the bubbles, with the white square as now. Also with green bubbles. It changes back to the send button's colour when the reply ends, in the same animation. While a message is edited, the button sends and stays as it is. `sendButton` in `Composer` |
| 15 | Bug: a message sent with the keyboard open goes to the top of the screen, and then jumps down | It has to stay at the bottom, level with the text field, and go down together with it. Details below |
| 16 | Apple's model on the iPhone can be chosen to write the titles of chats | An option, not the default. Not for summaries of long chats. Details below |
| 17 | At the top right of a chat: a ghost for a temporary chat, and New Chat to the right of it. The "..." goes | Agreed, details below |
| 18 | The small label at the top of a chat shows the assistant's own context window as the limit: "4K / 10K" and not "4K / 1M" | It follows the chat as it grows or is summarised. Details under the context window (10) |
| 19 | Everywhere in the app, a model has its friendly name, "Gemini 3.1 (Flash Lite)", and never the raw one of OpenRouter, "Google: Gemini 3.1 Flash Lite" or `google/gemini-3.1-flash-lite` | Noticed on the page of an assistant, under the picture. One place decides the name. Details below |
| 20 | "Choose Emoji" opens a screen for picking an emoji, in place of the alert with a text field | Details below |
| 21 | On the About page, the links to the repository and the licence are neutral, not blue | Text and symbols in the colours of the other rows (`AboutPage`, `link`) |
| 22 | The "Based on RikkaHub" row goes from the About page | The credit in the readme and the licence stay |
| 23 | Versions start again at v0.1, shown correctly in the app and on the release | Details below |
| 24 | A new logo: the cut circle, black and white, with the fine cut | Agreed, details below |
| 25 | The small line under the assistant's name can be read, and the chat no longer shows behind the bar at the top | Agreed, details below |

For all of these: native Apple style, only what iOS brings itself, used as Apple means it. No shortcuts and no hacks: no parts built by hand to look like iOS, and no workarounds to make iOS do something else.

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
- As tall as its list, up to about three quarters of the screen. A longer list scrolls in it. Changed in v0.1.1: pulled up, it fills the screen.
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

This takes away the light bulb button and its sheet with the slider. The slider itself (`ReasoningPicker`) goes with change 9, which gives the settings the same sheet. `testSheets` takes a picture of that sheet and has to follow.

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

Agreed with a mockup that can be tapped through.

One page with eight entries, without subtitles, each with its value at the right:

| Entry | In it |
|---|---|
| OpenRouter | As above. Without a key it says "Add a key" |
| Models | Used for: chats, titles, memory. How many models there are, when they were last checked, and Check Now. Name chats automatically, and the prompt for titles |
| Assistants | The list, and per assistant: name and picture, instructions, model, context window, memory, tools, tags, background, and Advanced |
| Appearance | A preview, colours and glass, font and size, what is shown in a chat, and a page for code blocks |
| Chats | Notifications, new chat on launch, after sending, Return, haptics, private keyboard, context window, summaries of long chats, long text as a file |
| Backup | Back up, restore, what to include, the reminder. No tabs |
| Storage | Files, cleaning up, the search index, deleting all chats |
| About | As now |

- "Preferences" and the page for notifications go. No page has tabs in it.
- The thinking strength is set in the sheet that chooses the model, everywhere: for chats, titles, memory and assistants. The slider (`ReasoningPicker`) then goes altogether.
- Advanced of an assistant: temperature, top P, longest reply, streaming, private keyboard, message template, replacement rules. Everything else of "Basic Settings" and "Prompts" is on the page of the assistant or in its instructions.
- Nothing is lost but what 8 and 10 take away.

Each page, from top to bottom:

| Page | Rows |
|---|---|
| Settings | OpenRouter (balance), Models (default model), Assistants (how many) / Appearance, Chats / Backup (how long ago), Storage (size) / About (version) |
| OpenRouter | API Key, Status, Balance / Manage Keys and Credit on openrouter.ai, Remove Key |
| Models | Used for: Chats, Titles, Memory ("Same as above" unless set) / From OpenRouter (how many), Last Checked, Check Now / Name Chats Automatically, Prompt for Titles |
| Assistants | The list with pictures, the current one marked / New Assistant. Swipe to duplicate or delete, hold and drag to reorder, search and tags as now |
| An assistant | Name and Picture / Instructions, Model, Memory, Tools / Context Window / Tags, Background / Advanced |
| Instructions | The system prompt / Let Chats Have Their Own / Messages to Start With |
| Memory | Memory, Share with All Assistants, Tidy Up Automatically, Look Things Up in Past Chats, Tell It the Time (with the gap in minutes) / the memories, and the card for dreaming |
| Tools | JavaScript, Date and Time, Clipboard, Ask Me Questions, Calendar, Charts |
| Advanced | Temperature, Top P, Longest Reply / Show Replies as They Are Written, Private Keyboard / Message Template, Replacement Rules |
| Appearance | Preview / Colours: Your Messages, Dark Mode, Glass / Text: Font, Size / In a chat: Bubbles Around Replies, Split Replies by Paragraph, Thinking and Tools, Cost and Speed, Context and Cost at the Top, Formulas, Highlight Quotes / Code Blocks |
| Code Blocks | Preview / Wrap Long Lines, Collapse Long Blocks, Line Numbers |
| Chats | Notify Me When a Reply Is Finished / Start with a New Chat, After Sending, Send with Return, Haptics While Writing, Private Keyboard / Context Window / Summarise Long Chats, When Filled To, Paste Long Text as a File, Longer Than |
| Backup | Back Up Now, Restore a Backup, the last backup / Include Chats, Include Files / Remind Me, Every |
| Storage | Files (a page with the list) / Clean Up Old Files, Rebuild Search Index / Delete All Chats |
| About | Version, System / GitHub, Licence |

- When iOS refuses notifications, the row that leads to the iPhone's settings stays below that switch.
- The explanations that are there now stay as short footers where a setting is not clear by its name.
- `Route`, `SettingsTests`, `PageTests` and the names in `Walk` have to follow.

## The context window (10)

- A number of tokens, in place of "Context Message Limit", which counts messages and goes (`contextLimit`).
- A slider of iOS with nine stops, from left to right: 500, 1,000, 2,000, 5,000, 10,000, 20,000, 50,000, 100,000, Max. The chosen value stands above it at the right. Max says how much that is for the model in use, such as "Max (200,000)".
- Under Chats in the settings is the default. It starts with Max.
- On the page of an assistant is a switch "Context Window". Off, the default counts. On, the same slider is below it, titled "Tokens", and its value counts.
- There is no Unlimited, which would be the same as Max but for an error at the end. Max: as much as the model can take, and the oldest messages are left out before it gets too long.
- With a number, the oldest messages are left out once the instructions, tools, memories and messages come to more than that. The newest message is always sent. What is left out stays in the chat. A number above what the model can take counts as Max.
- The app has no tokenizer of its own. It goes by the counts that OpenRouter reports with each reply, and estimates the rest, so the limit is not exact to the token.
- A reply with its tool calls stays together, as `limited(to:)` does it now. Messages are left out in larger steps, as the prompt cache of the provider starts anew each time.
- "Summarise Long Chats" and Compress History only work with Max, as now without a limit on messages. With a small window every message would make a new summary.
- The label at the top of the chat (`ContextLabel`), the plus menu (`MoreSheet`) and the line under a reply show this window as the limit (18), read from one place in the core that they share with the requests:
  - The limit is the "Tokens" of the assistant if its Context Window is on, or else the default under Chats. With Max, or a number above what the model can take, it is the model's own. It changes at once with the slider, the model or the assistant.
  - The number before it is what the next request would send, with instructions, tools and memories, and not the whole chat. So it grows with each message, what is being typed and the reply while it is written, and never stands above the limit, but for a single message that is too long by itself.
  - When old messages are left out, it goes down by them. After a summary or Compress History it goes down at once to the size of the summary, without waiting for the next reply. It also follows deleted and edited messages and another version of a reply.
  - `estimatedContext` works it out now. It has to leave out the same messages as the request does.
  - It turns orange above 80% only with Max, where a summary comes next. With a small window, being nearly full is normal.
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

## The order of the companies (12)

- Below Favourites: OpenAI, Anthropic, Google, xAI, Meta, and then all others by the alphabet. No heading, line or gap between the two groups. The same in every sheet that chooses a model.
- `ModelFolder` gets a property for this, by the part of the id before the slash and not by the name: `openai`, `anthropic`, `google`, `x-ai`, `meta` and `meta-llama`.
- OpenRouter has both `meta` and `meta-llama`, whose models are all called "Meta: ...". They stay one folder.
- OpenRouter calls the company behind Grok "SpaceXSI" now. Its folder says "xAI" all the same.

## Whether a model works (13)

Tried on 30 December 2026: `GET https://openrouter.ai/api/v1/models/<id>/endpoints` answers without a key and without tokens, in about 0.1 to 0.3 seconds. For each company that runs the model it gives `status` (0 is fine, below 0 is not) and `uptime_last_5m`, `uptime_last_30m` and `uptime_last_1d` in percent, any of which can be missing.

- It says how the servers are doing for everybody, not whether a request with this key would work. `GET /api/v1/key` and the balance are for that, and are free as well.
- Only "offline" counts: every company that runs the model was up for 0% of the last 5 minutes (`uptime_last_5m`), or of the last 30 where the 5 are missing. Anything better counts as working, and nothing is said about it.
- `status` must not be used for this. On that day 9 of 398 models had a status below 0 at all of their servers, and yet answered most or all requests. It only says that OpenRouter prefers others. None of the 398 was offline by the rule above.
- An empty list or a missing number does not mean offline: the names that lead to the newest model (`~...-latest`), OpenRouter's own routers and a few models with restricted access have none. Such a model can be chosen, and so can any when the question itself fails.
- Agreed with a mockup: in the models sheet, an offline model is grey, says "Offline" under its name and cannot be chosen, also in Favourites and in the search. As soon as it works again, it is as before.
- Nowhere else: not in the assistants sheet, in the pill or in the settings.
- Assistants, chats and defaults keep a model that is offline. Sending with it shows an alert of iOS, "Grok 4.6 Is Offline", with OK and Choose Model, and the message stays in the text field.
- A message is sent at once, without asking first, unless the model was found offline in the last 5 minutes; then it is asked again before the alert. When a request fails, it is asked as well, and the alert says so if the model is offline. Otherwise the error is shown as now.
- Titles, summaries and memory in the background show no alert. They are tried again later, as after any other error.
- Asked for the rows on screen and the chosen model while the sheet is open, a few at a time, and kept for 5 minutes. Not for the whole list.

## What the list of OpenRouter holds

On that day: 491 models, about 1 MB. For 11:

- 93 of them end in `:batch`. They are for jobs that are answered later and cannot chat: `endpoints` of a model in the list says `/api/v1/batches` and not `/api/v1/chat/completions`. For now they are hidden everywhere, as if they did not exist: not in the sheet, the search, the favourites or the number of models. No other model lacks chat.
- That may change, so nothing about them is thrown away. The whole list is kept as it came, each model knows what it can be used for (`canChat`, `isBatch`, read from `endpoints` and not from the name), and one single place decides what is shown. Showing them later is then a change of that one line, and sending to them a new kind of request beside `ChatCompletions`.
- What a batch would need, should it come: `POST /api/v1/batches` with `endpoint`, `model` (without `:batch`) and `requests`, a list of `custom_id` and the usual body of a chat; one is enough. Then `GET /api/v1/batches/<id>` until it is done, within 24 hours. No streaming and no web search, and each step of a tool is a batch of its own. About half the price.
- `:free` (14) and `:tee` (27) are left in, as they are models of their own with another price or place.
- Some have an `expiration_date`, after which they are taken away.

## A message sent with the keyboard open (15)

What was seen, in a video of an iPhone of 30 December 2026: the keyboard and the text field go down, but the message rises to just under the bar at the top, waits there with empty space below it, and about a second after sending the whole chat jumps down by about 290 points in one frame. It then glides to its place above the text field. About a second later it moves up by about 57 points and back again.

What is wanted: the message never goes to the top. It stays at the bottom, level with the text field, and goes from there straight to its place above it. The message, the rest of the chat, the text field and the keyboard go down as one, with the same start, the same curve and the same end, without a stop on the way and without a correction at the end. This is about "Follow the Reply"; "Pin My Message" keeps the message at the top on purpose.

Added by the owner: the app follows whichever of the two is set. With "Pin My Message", the message goes to the top in one go and stays there. The jump in the video came from this one: the keyboard closed after the message had reached the top, and the chat still went down with the text field by the height of the keyboard. Checked by `testPinningWithTheKeyboardOpen` and `testPinningWithALateKeyboard`.

- It has to be right in a new chat, in a short one that does not fill the screen and in a long one, with one line and with several, and from a small and from an expanded field. "Pin My Message" must not get worse by the change.
- The cause is not known yet. To be looked at first, with a video of each of these cases: three things move the chat at that moment. `StageController.glide` lowers it with the box (`ChatScroll.ride`), `ChatScroll.sent` stops it and sets a new goal, and `ChatScroll.step` moves it to that goal frame by frame, without the animation of the other. The flight of the message (`land`) is worked out from where the chat is on screen when it lands, and the goal can change after that.
- Best is one goal, known before anything moves: where the chat ends once the keyboard is gone and the message is in it. `glide` then goes there, and `step` only takes over after it.
- A test that sends with the keyboard open and reads where the message is in each frame: with "Follow the Reply" it may only go one way, never near the top, and no step may be larger than the ones beside it. The simulator is slow, so a video of a real iPhone decides.

## Titles by Apple's model on the iPhone (16)

Looked up in Apple's documentation on 30 December 2026. Nothing was tried on an iPhone.

- It exists and fits: the Foundation Models framework (`SystemLanguageModel`, `LanguageModelSession`), from iOS 26, on iPhones with Apple Intelligence. It is free, works offline and has no daily limit. Apple names no entitlement for it, and it needs no extension, so signing the app oneself should not matter. That last point is a conclusion and to be tried on the iPhone first.
- In the settings under Models, the sheet for titles has one more row at the top, "Apple Intelligence", with "On this iPhone, free" under it. It is there only, not in the sheets for chats, assistants or memory. The model used now stays the default.
- That row in the settings is called "Titles" and not "Titles and Summaries": summaries are written by the model of the chat (`Turn.summarise`), and stay so.
- When it is not available, the row is grey and says why: "Turn on Apple Intelligence in Settings" (`appleIntelligenceNotEnabled`), "Still downloading" (`modelNotReady`) or "Device Unsupported" (`deviceNotEligible`, an iPhone without the model). A grey row cannot be chosen. If it was chosen before, as after restoring a backup on such an iPhone, the chat's own model writes the titles.
- It gets what the title request sends now, the last 4 messages with up to 500 characters each. That is roughly 600 tokens and fits easily.
- It has a short prompt of its own, as small models follow a long list of rules badly: a title of 2 to 5 words, in the language of the chat, nothing else. The first line of the answer counts, without quotes and full stop. "Prompt for Titles" only counts for other models and is hidden while this one is chosen.
- `permissiveContentTransformations` is set, which Apple means for cases such as naming the topic of a chat. Otherwise the usual guardrails refuse some chats. It only works with plain text as the answer, not with a `@Generable` type.
- `supportsLocale` is asked first. A chat in a language it does not know gives `unsupportedLanguageOrLocale`.
- iOS may slow down or stop it while the app is in the background. A title that fails there is tried again when the app comes back.
- If it still fails, refuses or is not available, the chat's own model writes the title. The footer below the row says so, as that costs tokens.
- No cost is recorded for a title it writes.
- The core only knows "something that writes a title"; the framework is used in the app alone, so that the tests of the core run with a made-up one. The simulator uses the model of the Mac below it, which the Mac at GitHub probably lacks. How good the titles are can only be seen on the iPhone.

Not for summaries of long chats:

- It takes 4,000 to 8,000 tokens at once by Apple's table, question and answer together (`contextSize` says how many). A summary is made when the chat's model is 80% full: 160,000 tokens for one with 200,000. That would be 25 to 50 pieces, summed up one by one and then again together.
- That takes long and loses details at each step, and the summary replaces the history that the model sees from then on. Apple also advises against it for code and logical reasoning.
- Apple's larger model, Private Cloud Compute, takes 32,000 tokens. That is still too few, it has a limit per day, and it needs an entitlement that Apple grants on request, so it is not planned.

## Temporary chats (17)

Agreed with a mockup that can be tapped through. Asked for:

- The "..." with Delete goes from the top of the chat. Chats are deleted in the sidebar, by holding their row, as now.
- Two buttons in one group of glass: the ghost at the left, New Chat at the right (`ToolbarItemGroup` in `ChatPage`, which draws the group by itself).
- The ghost opens a new temporary chat with the assistant in use. It is never in the sidebar, and is deleted when it is closed.
- In a temporary chat, a button in place of the ghost turns it into a normal, saved chat. After that the ghost is back.

How it is meant to work:

- As far as is known, SF Symbols has no ghost, which is to be checked in the app of that name first. If not, it is drawn as a custom symbol in the asset catalogue, Apple's own way for this, so that weight, size and colour match the other button.
- The button for saving is the same ghost with a slash in front of it, to say "no longer a ghost". It is drawn like the slashed symbols of iOS (`bell.slash`): from the top left to the bottom right, with a thin gap beside the line. Its eyes sit a little apart from the line, or they vanish under it. For VoiceOver it is called "Save Chat". The two change with the symbol transition of iOS, which draws the slash on and off if the custom symbols allow it.
- Closed means: another chat or a new one is opened, the assistant is changed, or the app is ended. Opening the sidebar or the settings, locking the iPhone or changing to another app does not close it. If iOS ends the app in the background, the chat is gone as well.
- No question is asked before it is deleted, and a reply that is still being written is stopped.
- An empty temporary chat shows the same ghost in the middle, about 46 pt, and "Temporary Chat" below it, in place of the "New chat" there now (`label` in `ChatStage`). Both in the same muted colour (`tertiaryLabel`) and place, and they fade out with the first message. No other text. Saving an empty one only makes it a normal new chat, so a wrong tap on the ghost is undone in the same place.
- It is kept in memory only and never written to the database, not even now and then during a reply (`Engine.save`, `saveAll`, `Session.isSaved`), nor its draft (`saveDrafts`). So it is not in the search, in backups or in what assistants look up in past chats, and gets no title.
- The assistant has its instructions, tools and memories as always, but nothing from the chat is added to its memory: no writing of memories, and no part in dreaming (`memory.finishedTurn`).
- Pictures and files sent in it are deleted with it. What is left when iOS ended the app is cleared at the next launch.
- What it cost still counts in the statistics, without anything of its content.
- A notification for its reply says only that the reply is finished.
- Saving writes the whole chat with its files, puts it at the top of the sidebar and gives it a title. It also works while a reply is being written. From then on it counts for memory as any other.
- Temporary is about this iPhone: OpenRouter and the company of the model get the messages as in any chat.
- Tests: not in the sidebar, the database or the search; gone after leaving it, with its files; still there after the sidebar was open; saved with all messages, also during a reply. Tests that use "More options" have to follow.

## Friendly names of models (19)

One place, set once: `Model.title` in the core gives the friendly name itself, made by `ModelName`, and the name of OpenRouter only where that cannot take it apart. A change of how models are called is then a change there and nowhere else. It is a property of the model and not a global variable, as each model has its own name.

- `Model.name` and `Model.slug` are the raw ones. The interface does not use them for text any more: `slug` only for the icon, the requests and the search, `name` only to make the friendly one.
- `ModelName(model)?.title ?? model.title` in `ModelPicker` and wherever else it was copied becomes `model.title`.
- A second function for a model that is no longer there, from the raw name or id saved with a message or in the statistics, by the same rules. Saved data is not changed, so a later change of the names also counts for old chats.
- The name is worked out once per model and kept, as long lists ask for it while scrolling.

To go through, one by one:

| Place | Now |
|---|---|
| Page of an assistant, under the picture (`AssistantsPage`) | `model.title`, raw |
| Rows that choose a model (`ModelField`): assistants, Models page | `model.title`, raw |
| Top of the menu when a reply is held (`MessageRow`) | `model.title` or `modelName`, raw |
| Statistics, "By model" (`Statistics.swift`) | `name`, or the id if the model is gone |
| Errors that name a model, as in `Requests.swift` | `name`, raw |
| Pill in the text field (6), alert for an offline model (13) | New, with `title` from the start |
| Models sheet and favourites (`ModelPicker`, `ModelFolder`) | Friendly already |

- When two models in the models sheet come to the same friendly name, they keep their full names there, as now (`ModelFolder`), so that they can be told apart.
- The search still finds a model by its raw name and id as well.
- `{{model_name}}` in instructions is not part of the interface: it is sent to the model, and stays as it is.
- Tests: the friendly name from a model, from a saved name and from an id alone; and one that goes through the source of the app and fails if a view shows `model.name` or `modelName` as text, so that it does not creep back.

## Choosing an emoji (20)

What is there now: an alert with a bare text field (`textPrompt` in `AvatarEditor`) that shows the usual keyboard, takes any letter and only uses the first character. It looks broken. What exactly goes wrong on the iPhone was not looked at, as the alert goes.

- iOS has no emoji picker that an app can show, as far as could be found on 30 December 2026. Its emoji keyboard is one, though: all emoji by category, search, those used last and skin tones, always up to date. A grid of our own would lack most of that.
- "Choose Emoji" opens a sheet of iOS with Cancel and a tick at the top, the picture of the assistant (or of the person) large in the middle, and the emoji keyboard open below it from the start.
- A tap on an emoji shows it in the picture at once, and the next one replaces it. There is no text field and no cursor to be seen. The tick keeps it, Cancel or a swipe down leaves the old picture.
- The keyboard is chosen the way Apple describes it: a small responder (`UIKeyInput`, or a text field that is not seen) that redefines `textInputMode` and returns the one of `UITextInputMode.activeInputModes` whose `primaryLanguage` is "emoji". Only this name is not written down by Apple.
- It takes emoji only: letters typed on another keyboard are ignored. An emoji of several parts, such as a flag, a family or a skin tone, counts as one. Genmoji and stickers are pictures and not emoji, and are not offered.
- If the emoji keyboard was removed in the settings of the iPhone, the usual keyboard comes up, and a line below the picture says "Add the Emoji keyboard in Settings, General, Keyboard".
- With VoiceOver, the picture says which emoji is chosen.
- To be tried: an emoji found with the search of the keyboard, which has a field of its own.

## The bar over a chat (25)

The small line under the assistant's name is grey, and the chat behind it can still be read.

- The top edge effect of iOS is back, in its hard style, which the pages of the settings have as well. It had been replaced by a blur of the app (`TopBlur`, now gone), as it did not start properly in a new chat. That works now. Compared on 30 December 2026 in a long and a new chat: with the soft style, words just below the pill could still be read.
- The small line (`ContextLabel`) is in the main text colour at 78%, medium weight. The orange near a full context stays, and so does the size.

Pictures: `testTheBarOverAChat` in light and dark, `testTheBarOverANewChat` and `testTheBarOverMovingColours`.

## The readme

`README.md` is written on this branch, with pictures from the tests in `docs/images`. Once everything above is made, the pictures have to be taken again (the chat with the pill and the ghost), and what is new can be added to its features.

## Versions and releases (23)

Asked for:

- The next build is v0.1.
- Before every new IPA the version is agreed first (a rule, also in `docs/project.md`).
- The release shows the version, and its description is the changelog.

Agreed:

- Before 1.0: the middle number goes up for new features or larger changes (v0.2), a third one for fixes only (v0.2.1). v1.0 when the app is considered finished.
- About shows "0.1" alone (changed in v0.1.1: with the v, as on the release). The number in brackets is the build number (`CURRENT_PROJECT_VERSION`), which iOS keeps for itself; it goes up by one with every build and is not shown.
- The release has the tag `v0.1` and the title "ZuChat v0.1", with only `ZuChat.ipa` and the changelog. Each version keeps its own release, and it is not marked as a pre-release, so GitHub shows the newest as "Latest".
- `MARKETING_VERSION` in the project is the one place for the number; `release.sh` reads it for the tag and title. It is still 1.0.0 and becomes 0.1 with these changes. The changelog of v0.1 needs the line `## v0.1`.
- A push no longer makes a release by itself. Only `[release vX.Y]` in the commit message does, after the version was agreed. This protection is in place on `native-sidebar` (`release.sh`, `build.yml`, `docs/project.md`).
- The 13 test releases and their tags do not fit this and are to be deleted: all but `build-native-sidebar-ipa` now, that one once v0.1 is out. GitHub refused this from the session, so it has to be done by the owner.

To check: 0.1 is lower than the 1.0.0 (1) installed now. Whether iOS or the signing tool accepts that over the old app is not known, so a backup comes first.

## The logo (24)

Required:

- A real app icon of Apple's kind: a layered Icon Composer file (`.icon`), so that iOS draws the glass itself and it has default, dark, clear and tinted looks.
- By Apple's guidelines: a simple shape of few parts, square layers with vector shapes and clear edges, no shadows or highlights painted on, and the same features in every look.
- No SF Symbol and nothing that could be mistaken for one, as Apple forbids them in app icons and logos.

It also changes `Logo` in the app (About) and `docs/images/icon.png` in the readme. Chosen with a mockup: the cut circle, a solid circle split by one cut in the shape of a Z (on a 1024 canvas: circle of radius 318 in the middle, cut `M150 414H628L396 610H874`, 54 wide, with round joins).

- The logo is one solid colour, with no gradient, shine or shadow, on a flat background. In Icon Composer its glass effects (specular highlights, translucency, shadow) are turned off; the clear and tinted looks still come from iOS.
- Final: mono, black on white, and white on black in dark mode, with the fine cut (54).
- Made as Apple means it: a layered `.icon` file of Icon Composer, with square, unmasked vector layers, the cut part of the shape itself (no line painted over in the background's colour), and the looks set in that file. iOS does the masking and the dark, clear and tinted looks. No flat PNG in its place.
- The same shape, as a vector, for `Logo` in About, following light and dark mode by the asset catalogue, and for the icon of the readme.
- To check in the simulator and on the iPhone: that the fine cut still reads at the smallest size.
