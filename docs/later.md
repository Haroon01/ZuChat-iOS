# Plan for v0.2 to v0.4

ZuChat is a general app: nothing in its wording, examples or formats is particular to one country.

What is wanted after v0.1. The details are not all designed yet. Apart from the last section, none of it belongs in v0.1; that plan is [next.md](next.md).

## Releases

| Release | Theme | Items |
|---|---|---|
| v0.2 | Private and safe | 1, 2, 3, 4, 9, 10, 16, 22, 23 |
| v0.3 | Setup and everyday use | 5, 6, 7, 8, 11, 12, 13, 24, 25 |
| v0.4 | Interactive and playful | 14, 15, 17, 18, 19, 20, 21, 26 |
| v1.0 | When the app is considered finished | After v0.4 has been used for a while without serious problems |

The currency row of the first open (25) comes with the currency (26) in v0.4.

## How a release is made

- One agent takes one release from start to end. Releases are made one after another, not side by side.
- One release has one theme and about 8 to 10 items.
- The work goes in small batches, each with a branch of its own, merged only when it builds and its tests pass.
- The owner tries the risky batches on the iPhone: private mode, backups, gestures and animation.
- A release is made when every item is in, the tests pass, a backup restores properly and the version number is agreed. Nothing is released because time has passed.
- New ideas go on the list for a later release, not into the one being made.
- Fixes after a release are 0.2.1 and so on.
- The agent keeps the plan and notes what is done, so that a fresh session can take over.
- Needed first: a way to download a build without making a release. Now only a release gives out the app.

## The items

| # | Item | Notes |
|---|---|---|
| 1 | Automatic backup | To a folder of your choice, as often as you choose. See below |
| 2 | Say when a reply was cut off | At the model's length limit, "Reply cut off" with a Continue button. The reason is read from OpenRouter already, and nothing seems to show it |
| 3 | Retry on a failed reply | A button where the reply should be, instead of an alert and then Regenerate |
| 4 | Offline notice | "No connection" before sending, with the text kept until the iPhone is online again |
| 5 | Copy a table | In one step, pasting cleanly into Numbers or Notes |
| 6 | Remember the place in a chat | A long chat opens where it was being read, not at its end |
| 7 | Jump between your messages | Hold the down arrow to reach the question before, in a long chat |
| 8 | Mark unread replies | A dot in the sidebar for a reply that finished while another chat was open |
| 9 | Private mode for an assistant | One switch per assistant. See below |
| 10 | Default assistant at a cold start | A setting for the assistant the app opens on. A private assistant cannot be chosen |
| 11 | Quote a reply | Hold a paragraph and tap Quote, or quote selected words. See below |
| 12 | Low credit warning, with a link to add credits | A slim line above the message box. See below |
| 13 | A line under the message box | Small muted text: "AI can make mistakes · $3.98 left". See below |
| 14 | A lively ghost | In an empty temporary chat the ghost blinks, watches where you type and flies off when you send. See below |
| 15 | Ghost that fades | Closing a temporary chat, its messages drift up and vanish |
| 16 | Lock click | Opening a private assistant, the padlock snaps open with one tap that can be felt |
| 17 | Tick lists | Boxes in a reply can be tapped. See below |
| 18 | Sortable tables | A tap on a column heading sorts by it |
| 19 | Recipe servings | + and − rescale the ingredients. A tool |
| 20 | Quiz | Tap an answer and see whether it is right. A tool |
| 21 | Flashcards | Tap to turn a card, then go to the next. A tool |
| 22 | Questions one at a time | The assistant's questions come as one card each, and the answers are sent together. See below |
| 23 | Ask User on by default | The assistant can ask questions without the tool being turned on first. See below |
| 24 | Simple setup of an assistant | A few calm questions build the instructions. The raw text is under Advanced. See below |
| 25 | First open | A short setup, or restoring a backup. See below |
| 26 | Choice of currency | Set at first open and in settings. See below |

Turned down: web search (too expensive), Siri integration, Shortcuts actions, reading a reply aloud, comparing models, a thought cloud on the assistant's picture, tools for reminders and the location, image generation, suggested replies and tapping a time to start a timer.

## Automatic backup (1)

Asked for:

- The user chooses where the backups are stored.
- How often: every 12 hours, every 24 hours, weekly or monthly.
- Rolling backups can be turned on, with a slider from 1 to 50 for how many are kept. Turned off, every backup is kept.

To take care of when it is built:

- iOS does not let an app count on running at a set time. A backup that is due is made when the app is next open, and perhaps sometimes in the background.
- A rolling backup only deletes backups that the app made itself, never another file in the folder, and only after the new one is written.
- A backup contains the API key, also in iCloud Drive. The page has to say so.
- With every backup kept, the folder grows without end, above all with files included.
- A backup that fails, as when the folder is gone, has to be shown and not fail in silence.

## Private mode (9)

One switch on an assistant does all of this:

- Opening the assistant asks for Face ID.
- After a few minutes away from the app, Face ID is asked again. 5 minutes is the suggestion.
- After the app was closed (swiped away, not only left), it does not open on this assistant again. It opens on the default assistant (10).
- Its chats are left out of searches across all assistants.
- Text copied from it stays on this iPhone and does not reach other Apple devices.
- Its memory is never shared with other assistants. This wins over any setting that says otherwise.
- Its chat is covered in the app switcher.
- A small padlock on its picture or in its row shows that it is private.

Also an option for a private assistant, off unless turned on:

- Its chats are deleted by themselves after a set time. The times to choose from are not decided. Backups made before still hold them.

Private chats are in backups like any other. The mode is for keeping chats out of sight, not for legally sensitive things.

To take care of when it is built:

- An app cannot count on being told that it was swiped away, so this is done at every cold start. That includes one after iOS itself ended the app.
- Face ID is also needed on other ways in, such as a notification or a search of this assistant's chats.
- Memories that were shared before the switch was turned on are already in the shared memory and have to be dealt with.
- Face ID is also needed to open the assistant's settings and memory, and to turn the switch off.

## Quote a reply (11)

- Holding a bubble works as now, and its menu gets "Quote" for the paragraph that was held.
- A double tap on a paragraph selects its text at once, as a shortcut past the menu.
- The menu over selected text gets "Quote" too.
- The quote shows above the message box, with an x to remove it, until the message is sent.

## Low credit warning (12)

- A direct link to the page of openrouter.ai for adding credits, not only to its front page. The warning uses it.
- One line above the message box: what is left, "Add Credits" and an x.
- It shows only below an amount the user sets, and can be turned off. In dollars, as OpenRouter bills.
- Below that amount it shows:
  - at once when the balance first drops below it,
  - in every new chat,
  - the first time an existing chat is opened again.
- An x hides it where it is. It comes back by the rules above.
- An existing chat does not show it if a warning was dismissed in the last 10 minutes, or if that chat was open in the last 30 minutes. So switching quickly between chats does not bring it up again and again.
- The two times are suggestions, to be tried on the iPhone.
- It goes by itself once the balance is above the amount again.
- No alert and no notification, and it never stops a message from being sent.
- v0.1 has the address of the credits page and reads the balance already, on the branch `openrouter`. To check: OpenRouter's documentation says the balance needs a management key or the key of an owner or admin.

When the key may not read the balance:

- Settings show "Credit balance unavailable" where the balance is.
- The low credit warning is off, and its settings are greyed out.
- The line under the message box (13) says only "AI can make mistakes".
- Every other place that shows the balance leaves it out.
- "Add Credits" still works, as it only opens the web page.
- Being offline does not count as this. The last balance read stays.

## The line under the message box (13)

- Centred, small and muted, in the space under the message box.
- The credit is updated after each reply.
- It stays as it is, credit included, while the low credit warning (12) shows.
- To take care of: with the keyboard open there is no free space below the box, so the line is hidden.

## The touches (14 to 16)

- All quiet, without sound, and still when Reduce Motion is on.
- The ghost is a small muted outline, without eyebrows. It bobs, blinks now and then, and its eyes follow the text cursor.
- Its mouth shows how it feels: worried while text is deleted, surprised at a long message or one ending in "!", bored after a pause. On send it beams and shoots up while the message goes into the chat.
- When the temporary chat is closed (15), it looks sad as it floats away.
- The look and movement agreed are those of the mockup "ZuChat touches playground".

## Interactive chats (17 to 21)

- Ticks are saved in the message, so the model sees them when it is asked what is left.
- Tick lists and sorting work from ordinary Markdown, with no extra tokens, also in old chats.
- Each tool (19 to 21) can be turned on per assistant, as its description is sent with every request. It needs a model that can use tools.
- The look is that of the mockup "ZuChat interactive widgets".

## Questions (22 and 23)

The question tool exists, with single and multiple choice and typed answers. All questions are shown in one block now.

- One question per card, with "2 of 5" at the top.
- A tap on a single choice goes to the next question. Multiple choice has a Next button.
- "Something else…" opens the text field. A question without options shows the field at once.
- The model can say that a question takes no typed answer, as for yes or no.
- Back and Skip. A skipped answer is sent as skipped.
- A last card shows all answers before they are sent together.
- Ask User is on for a new assistant. To decide: whether assistants that exist already get it too.
- The app itself tells the model to use the tool when it needs details, instead of asking in its reply.
- A model that cannot use tools still asks in text.

## Simple setup of an assistant (24)

The instructions are built from these fields. All can be left empty. The fields are empty, without text in them. Only the last one has a line above it: "For example, movies you have watched or want to watch." Elsewhere the wording names no hobby.

| Field | Wording |
|---|---|
| Role | "What is my role?" |
| Personality and tone | "How should I sound?" |
| About the user | "Anything I should know about you?" |
| Things that change with time | "What should I keep track of?" |

- "What should I keep track of?" holds a short list, one item to a line, with the date it was last changed. The assistant can propose a change, which is made only when approved.
- Switches: "Follow-up Questions", "Less Praise" and "Fewer Emoji". With follow-ups off, the instructions strictly forbid offers and questions at the end of a reply. A question that is needed to do the task can still be asked with Ask User (22, 23).
- An "Advanced" row holds "See What's Sent" and "Write It Myself". The second shows the raw instructions. An assistant that has instructions now starts there, and nothing of it is rewritten.
- "See What's Sent" shows what is built before it is used.
- A restored backup from before this, or from Android, has no filled-in fields. Its assistants open in "Write It Myself", showing the instructions exactly as they were written.

## First open (25)

1. Welcome: the logo, "Your assistants, on your iPhone.", "Get Started" and "Restore a Backup".
2. "Connect OpenRouter": the key, checked at once, "Get a key" and the currency (26). It says when the key does not work or has no credit.
3. "Set Up Your First Assistant": the questions and switches of 24, with "Advanced", and "Skip".

Then a new chat, with a model already chosen.

- Restoring goes from the first screen to the file and then into the app. After it, the folder for automatic backups (1) is chosen again.
- No tour, and no permissions asked before they are needed.
- The look is that of the mockup "ZuChat first open".

## Currency (26)

- For the interactive widgets (17 to 21) only, such as prices in a table.
- Credit, costs, statistics and the low credit warning stay in US dollars, as OpenRouter bills. Nothing is converted and no exchange rates are fetched.
- The app tells the model which currency to use, in one short line.
- The iPhone's own currency is suggested. It is chosen at first open and can be changed in the settings.

## For v0.1: the header is hard to read

Not part of the releases above: it affects the app as it is now. Agreed on 30 December 2026, not yet built. Sent to the session building v0.1 on 30 December 2026, to add to [next.md](next.md).

The small line under the assistant's name is grey, and the chat behind it can still be read.

1. Try the top edge effect of iOS again first. It is turned off in `ChatScroll`, and `TopBlur` took its place because it did not start properly in a new chat.
2. If the own blur stays: keep its shade nearly solid down to the bottom of the pill, and fade it out just below.
3. The small line (`ContextLabel`) in the main text colour at 75 to 80%, medium weight. The orange near a full context stays.
4. The size stays.

To check with a long reply scrolled under the header, in light and dark mode.
