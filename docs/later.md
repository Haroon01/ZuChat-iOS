# Plan for v0.2 and v0.3

ZuChat is a general app: nothing in its wording, examples or formats is particular to one country.

**Now: v0.4.1 is released (2 January 2027).** No later release is planned yet. What is still to be tried on an iPhone is under [About v0.4.1](#about-v041), [About v0.4](#about-v04) and [About v0.3](#about-v03).

What is wanted after v0.1, whose plan is [next.md](next.md). What is built is described in [project.md](project.md); the notes here are what was asked for.

## Releases

| Release | Theme | Items |
|---|---|---|
| v0.1.1 | Fixes. Released | [Bugs 1 to 4](bugs.md) |
| v0.1.2 | One fix. Released | [Bug 5](bugs.md), which is also in the changelog of v0.2. The release stays |
| v0.2 | Private and safe. Released | 1, 2, 3, 4, 9, 10, 16, 17, 18, and [bug 5](bugs.md): the swipe that closes the sidebar |
| v0.3 | Setup and everyday use. Released | 5, 6, 8, 11, 12, 13, 14, 15, 19, 20 |
| v0.4 | Smooth, cheaper and easier to read. Released | [Bugs 6 to 11](bugs.md), prompt caching, the new model sheet, web links inside the app. See [About v0.4](#about-v04) |
| v0.4.1 | Two changes to v0.4. Released | [Bugs 12 and 13](bugs.md): a still padlock, and companies, full model names and folded groups in the model sheet. See [About v0.4.1](#about-v041) |
| v1.0 | When the app is considered finished | After v0.4.1 has been used for a while without serious problems |

## How a release is made

- One agent takes one release from start to end. Releases are made one after another, not side by side.
- One release has one theme and about 8 to 11 items.
- The work goes in small batches, each with a branch of its own, merged only when it builds and its tests pass.
- The owner tries the risky batches on the iPhone: private mode, backups, gestures and animation.
- A release is made when every item is in, the tests pass, a backup restores properly and the version number is agreed. Nothing is released because time has passed.
- New ideas go on the list for a later release, not into the one being made.
- Fixes after a release are 0.2.1 and so on.
- The app shows its true version in About. Each release, fixes included, sets `MARKETING_VERSION` to its number, so the app, the tag and the release title agree.
- The agent keeps the plan and notes what is done, so that a fresh session can take over.
- A build can be tried without a release: `[app]` in the message of a commit keeps the app with its run for a week.

## About v0.4.1

Asked for and agreed by the owner on 2 January 2027, after v0.4.

| Branch | What | State |
|---|---|---|
| `still-padlock` | A blank, still padlock, and the assistant stays closed when Face ID fails ([bug 12](bugs.md#a-still-padlock)) | Merged, tests pass |
| `grouped-models` | Companies under their own names, full model names, folded groups ([bug 13](bugs.md#companies-and-model-names), [model-grouping.md](model-grouping.md)) | Merged, tests pass |

Not tried on an iPhone when it was released:

- Face ID itself, above all when it fails or is cancelled. The simulator answers in its place.
- The model sheet with the real list of OpenRouter. Its rules were checked against that list, the screens only with sample models.

## About v0.4

Decided by the owner on 2 January 2027:

- The version is v0.4.
- Everything open is in it: bugs 6 to 11, with the moving colours and the haptics while writing removed, prompt caching, the new model sheet, and web links inside the app. Where a note says "proposed", the proposal is used.
- Trial builds (`[app]`) are made after the risky milestones, and the work goes on without waiting for them. It is released once all tests pass; what was never tried on an iPhone is listed here.
- The cache's expiry is not shown anywhere. Caching works in the background, with a setting for all assistants and one for each, see [Prompt caching](#prompt-caching-in-v04).

| Milestone | Branch | What | State |
|---|---|---|---|
| 1 | `quiet-chat` | Moving colours and haptics while writing removed (bug 7) | Merged, tests pass. Not tried on an iPhone |
| 2 | `background-deletes` | Deleting an assistant in the background (bug 11) | Merged, tests pass. Not tried on an iPhone |
| 3 | `steady-chat` | The chat behind the box (bug 8), the blur after the settings (bug 10) | Merged, tests pass. Not tried on an iPhone |
| 4 | `padlock-first` | Opening a locked assistant (bug 9) | Merged, tests pass. Not tried on an iPhone, where Face ID itself has to be seen |
| 5 | `high-frame-rate` | 120 Hz where things move, nothing at rest (bug 6) | Merged, tests pass. A simulator only shows that 120 is asked for, so how it looks has to be seen on an iPhone |
| 6 | `web-sheet` | Web links inside the app | Merged, tests pass. Not tried on an iPhone |
| 7 | `prompt-caching` | [Prompt caching](#prompt-caching-in-v04), with its two settings | Merged, tests pass. Not tried on an iPhone |
| 8 | `model-sheet` | The new model sheet | Merged, tests pass. Not tried on an iPhone |
| 9 | `release-v0.4` | All tests, changelog, release | Released. All 113 screen tests and 141 core tests passed on it |

Not tried on an iPhone when it was released:

- Whether everything looks smooth at 120 Hz, above all the sidebar over a long chat. A simulator only shows that 120 is asked for.
- Face ID after the padlock. The simulator answers in its place.
- The model sheet: a second swipe in the middle of the bounce of the logos, which no test can do.
- Prompt caching with a real key, so what a long chat with Claude or Qwen costs.
- Buying credit on the page of OpenRouter inside the app, and the balance after it.
- What was still open from v0.3, see below.

## About v0.3

Decided by the owner on 31 December 2026:

- 6: a chat with a new reply opens at that reply, any other where it was being read.
- 11: a quote is sent as a Markdown quote above the message.
- 12: the warning starts at $1. Without a balance to read, see "When the key may not read the balance" below.
- 7 is turned down.
- 8: a dot beside the chats in the list, and nowhere else. Chats of other assistants get none that could be seen.
- 14 and 15: the ghost has no mouth. The old mockup is gone; the new one, which is agreed, is [ghost-mockup.html](ghost-mockup.html).
- 19: the assistant proposes changes on a card in the chat, see "Simple setup of an assistant" below.
- 20: who sees the first open, and that no model is chosen already, see "First open" below.

Not tried on an iPhone when it was released:

- From v0.2: Face ID, and a backup folder in iCloud Drive.
- Whether the owner's key may read the balance, and so whether the line under the message box shows it.
- The fade of the chat under that line, and how the ghost moves.
- The first open. It shows only in an app without any data.

Also:

- The pictures in the readme do not have to be kept up to date (decided by the owner). `docs/images/question.png` still shows the questions as they were before v0.2.

## The items

| # | Release | Item | Notes |
|---|---|---|---|
| 1 | v0.2, done | Automatic backup | To a folder of your choice, as often as you choose. See below |
| 2 | v0.2, done | Say when a reply was cut off | At the model's length limit, "Reply cut off" with a Continue button. Reads the reason that OpenRouter gives |
| 3 | v0.2, done | Retry on a failed reply | A button where the reply should be, instead of an alert and then Regenerate |
| 4 | v0.2, done | Offline notice | "No connection" before sending, with the text kept until the iPhone is online again |
| 5 | v0.3, done | Copy a table | In one step, pasting cleanly into Numbers or Notes |
| 6 | v0.3, done | Remember the place in a chat | A long chat opens where it was being read, not at its end |
| 8 | v0.3, done | Mark unread replies | A dot in the sidebar for a reply that finished while another chat was open |
| 9 | v0.2, done | Private mode for an assistant | One switch per assistant. See below |
| 10 | v0.2, done | Default assistant at a cold start | A setting for the assistant the app opens on. A private assistant cannot be chosen |
| 11 | v0.3, done | Quote a reply | Hold a paragraph and tap Quote, or quote selected words. See below |
| 12 | v0.3, done | Low credit warning, with a link to add credits | A slim line above the message box. See below |
| 13 | v0.3, done | A line under the message box | Small muted text: "AI can make mistakes · $3.98 left". See below |
| 14 | v0.3, done | A lively ghost | In an empty temporary chat the ghost blinks, watches where you type and flies off when you send. See below |
| 15 | v0.3, done | Ghost that fades | Closing a temporary chat, its messages drift up and vanish |
| 16 | v0.2, done | Lock click | Opening a private assistant, the padlock snaps open with one tap that can be felt. Taken out again in v0.4.1 ([bug 12](bugs.md#a-still-padlock)) |
| 17 | v0.2, done | Questions one at a time | The assistant's questions come as one card each, and the answers are sent together. See below |
| 18 | v0.2, done | Ask User on by default | The assistant can ask questions without the tool being turned on first. See below |
| 19 | v0.3, done | Simple setup of an assistant | A few calm questions build the instructions. The raw text is under Advanced. See below |
| 20 | v0.3, done | First open | A short setup, or restoring a backup. See below |

Turned down: web search (too expensive), Siri integration, Shortcuts actions, reading a reply aloud, comparing models, a thought cloud on the assistant's picture, tools for reminders and the location, image generation, interactive widgets (tick lists, sortable tables, recipe servings, quiz, flashcards) and their choice of currency, jumping between your messages (7), suggested replies and tapping a time to start a timer.

## Automatic backup (1), in v0.2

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

## Private mode (9), in v0.2

One switch on an assistant does all of this:

- Opening the assistant asks for Face ID.
- After 5 minutes away from the app, Face ID is asked again.
- After the app was closed (swiped away, not only left), it does not open on this assistant again. It opens on the default assistant (10).
- Its chats are left out of searches across all assistants.
- Text copied from it stays on this iPhone and does not reach other Apple devices.
- Its memory is never shared with other assistants. This wins over any setting that says otherwise.
- Its chat is covered in the app switcher.
- A small padlock on its picture or in its row shows that it is private.

Also an option for a private assistant, off unless turned on:

- Its chats are deleted by themselves after a set time. The times to choose from are 1 hour, 1 day and 7 days, counted from the last message. Backups made before still hold them.

Private chats are in backups like any other. The mode is for keeping chats out of sight, not for legally sensitive things.

To take care of when it is built:

- An app cannot count on being told that it was swiped away, so this is done at every cold start. That includes one after iOS itself ended the app.
- Face ID is also needed on other ways in, such as a notification or a search of this assistant's chats.
- Memories that were shared before the switch was turned on are already in the shared memory. A private assistant starts with an empty memory of its own; the shared ones stay, and a note says to delete by hand what is private in them.
- Face ID is also needed to open the assistant's settings and memory, and to turn the switch off.

## Quote a reply (11)

- Holding a bubble works as now, and its menu gets "Quote" for the paragraph that was held.
- A double tap on a paragraph selects its text at once, as a shortcut past the menu.
- The menu over selected text gets "Quote" too.
- The quote shows above the message box, with an x to remove it, until the message is sent.

## Low credit warning (12)

- A direct link to the page of openrouter.ai for adding credits, not only to its front page. The warning uses it.
- One line above the message box: what is left, "Add Credits" and an x.
- It shows only below an amount the user sets, $1 at first, and can be turned off. In dollars, as OpenRouter bills.
- Below that amount it shows:
  - at once when the balance first drops below it,
  - in every new chat,
  - the first time an existing chat is opened again.
- An x hides it where it is. It comes back by the rules above.
- An existing chat does not show it if a warning was dismissed in the last 10 minutes, or if that chat was open in the last 30 minutes. So switching quickly between chats does not bring it up again and again.
- The two times are suggestions, to be tried on the iPhone.
- It goes by itself once the balance is above the amount again.
- No alert and no notification, and it never stops a message from being sent.
- The app has the address of the credits page (`OpenRouter.creditsPage`) and reads the balance already. To check: OpenRouter's documentation says the balance needs a management key or the key of an owner or admin.

When the key may not read the balance:

- Settings show "Unavailable" where the balance is.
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

The lock click (16) is in v0.2.

- All quiet, without sound, and still when Reduce Motion is on.
- The ghost is a small muted outline, without eyebrows. It bobs, blinks now and then, and its eyes follow the text cursor.
- It has no mouth. Its eyes and a slight tilt show how it feels: worried while text is deleted, surprised at a long message or one ending in "!", bored after a pause. On send it beams and shoots up while the message goes into the chat.
- When the temporary chat is closed (15), it looks sad as it floats away. The new chat can be used at once.
- As in [ghost-mockup.html](ghost-mockup.html), which is agreed. Sizes count from the eyes of the symbol `ghost`; a slant turns the left eye clockwise and the right one the other way:

| Mood | Eyes, width and height | Slant | Tilt |
|---|---|---|---|
| Calm | 1, 1 | 0° | 0° |
| Worried | 1.05, 1.1 | 24° | -5° |
| Surprised | 1.5, 1.35 | 0° | 0° |
| Bored | 1.15, 0.32 | 0° | 6° |
| Beaming | arcs, as in ^^ | 0° | 0° |
| Sad | 1.3, 0.5 | -30° | 4° |

## Questions (17 and 18), in v0.2

Before, all questions were shown in one block.

- One question per card, with "2 of 5" at the top.
- A tap on a single choice goes to the next question. Multiple choice has a Next button.
- "Something else…" opens the text field. A question without options shows the field at once.
- The model can say that a question takes no typed answer, as for yes or no.
- Back and Skip. A skipped answer is sent as skipped.
- A last card shows all answers before they are sent together.
- Ask User is on for a new assistant. Those that exist already keep their setting.
- The app itself tells the model to use the tool when it needs details, instead of asking in its reply.
- A model that cannot use tools still asks in text.

## Simple setup of an assistant (19)

The instructions are built from these fields. All can be left empty. The fields are empty, without text in them. Only the last one has a line above it: "For example, movies you have watched or want to watch." Elsewhere the wording names no hobby.

| Field | Wording |
|---|---|
| Role | "What is my role?" |
| Personality and tone | "How should I sound?" |
| About the user | "Anything I should know about you?" |
| Things that change with time | "What should I keep track of?" |

- "What should I keep track of?" holds a short list, one item to a line, with the date it was last changed. The assistant can propose a change, which is made only when approved.
- The field is free text, and the user may write anything in it. A change is proposed on a card in the chat with Approve and Dismiss, in the words of what is there: "Add to your backlog?", "Have you watched this?"
- The assistant only works with the lists the user made: it adds to one, moves something or takes it out. It never starts a list or writes down facts of its own, which is what memory is for.
- Switches: "Follow-up Questions", "Less Praise" and "Fewer Emoji". With follow-ups off, the instructions strictly forbid offers and questions at the end of a reply. A question that is needed to do the task can still be asked with Ask User (17, 18).
- An "Advanced" row holds "See What's Sent" and "Write It Myself". The second shows the raw instructions. An assistant that has instructions now starts there, and nothing of it is rewritten.
- "See What's Sent" shows what is built before it is used.
- A restored backup from before this, or from Android, has no filled-in fields. Its assistants open in "Write It Myself", showing the instructions exactly as they were written.

## First open (20)

- It is only for an app without any data. A flag in the settings says that it was shown, and is set once it was. The flag is part of a backup, so a restored one ends it as well.

1. Welcome: the logo, "Your assistants, on your iPhone.", "Get Started" and "Restore a Backup".
2. "Connect OpenRouter": the key, checked at once, "Get a key". It says when the key does not work or has no credit.
3. "Choose Your Models". "You can change these later in Settings."
   - "For Your Assistants": "Default Model", which is not chosen yet. "New assistants start with this model. Each can have its own."
   - "For ZuChat Itself": "These do jobs inside the app, in the background."
     - "Title Model", directly below it the switch "Use Apple Intelligence", then "Prompt". "Writes the title of each chat. A small model is enough." With the switch on, the model's row is grey, the prompt row is hidden and the line reads "Titles are written on your iPhone, free." Where Apple Intelligence is not available, the switch is grey and says why.
     - "Memory", then "Prompt". "Sorts and saves what your assistants remember."
   - A prompt can be read, changed and reset.
4. "Set Up Your First Assistant": the questions and switches of 19, with "Advanced", and "Skip".

Then a new chat with the chosen model.

- The prompt for memory cannot be changed in the app yet, so that is new, also in the settings. A changed one can stop memory from working, hence Reset.
- The settings use the same switch for Apple Intelligence, in place of its row in the list of models.
- Restoring goes from the first screen to the file and then into the app. After it, the folder for automatic backups (1) is chosen again.
- No tour, and no permissions asked before they are needed.
- The look is that of the mockup "ZuChat first open", except that no default model is chosen.

## Prompt caching, in v0.4

Chats with Claude cost too much: the whole history goes out again with every message, and no `cache_control` marker is sent,
which [OpenRouter requires](https://openrouter.ai/docs/guides/best-practices/prompt-caching) for Claude and some Qwen models. Most others cache by themselves.

Caching is automatic and in the background. Only the settings for it are shown.

<img src="images/prompt-caching.png" width="760" alt="The row in Settings, the row of an assistant, and its menu">

Drawn in the grey dark look with made-up data.

Agreed on 2 January 2027:

- For Claude and the Qwen models that need the marker.
- One row, "Prompt Caching", on the main page of the settings, for all assistants: a menu of Off, 5 minutes and 1 hour. It starts at 5 minutes.
  Below it: "Makes longer chats cheaper with Claude and some Qwen models. Each assistant can have its own."
- One row on the page of each assistant, below Context Window: Default, Off, 5 minutes and 1 hour. Default follows the settings, and the menu
  says what that is, as "Default (5 minutes)". New assistants and those there already have Default.
  Below it: "Default follows Settings, now 5 minutes. Turn off for one-off questions. 1 hour suits slow chats, but costs more to start."
  With another choice in the settings, the line names that one.
- The app does not guess whether a chat will be short.
- The cached tokens in the usage panel and in Statistics stay as they are. Nothing else is shown.

Turned down, as too much: the time until the cache expires, or "cold", anywhere in a chat, written tokens, the money saved, and cache figures in the model sheet.
This replaces the earlier wish to see when the cache expires, and ends the design discussion about where.

Settled when it was built, by OpenRouter's guide and list of 2 January 2027:

- Claude: marks are needed for all models. The shortest prompt that is kept has 512 to 4,096 tokens, depending on the model; a shorter one costs nothing extra.
  Writing costs 1.25 times the input for 5 minutes and 2 times for 1 hour, reading 0.025 to 0.1 times. The guide names Anthropic, Amazon Bedrock and Google Vertex for the 1 hour. It does not say whether Azure keeps it that long.
- Qwen: those with a price for writing in the list need marks, as `qwen/qwen4-max`. They only know 5 minutes, so 1 hour means 5 minutes there.
- The marks: the instructions, which also serve other chats of the assistant, and the last two messages of the user. OpenRouter adds the end of the request for Claude.
- Memories: one that the model or the background writes does not change the instructions of a chat whose cache still lasts, as the whole chat would be paid for again. Other chats have it at once,
  and so has this one later. What the user changes on the memory page counts at once.
- The input and output costs of a reply are split by the listed prices, which take written tokens for ordinary input (`Costs.swift`).
  The total is OpenRouter's own and stays right.
- Both settings are kept in backups. A backup without them means 5 minutes and Default.
- Not tried with a real key: whether the cached tokens in the usage panel go up in a long chat with Claude and with Qwen.

## New model sheet, in v0.4

The sheet takes too much effort to read. The design, with every measure and pictures: [model-sheet.md](model-sheet.md).
The batches that build it: [model-sheet-plan.md](model-sheet-plan.md).

## Web links inside the app, in v0.4

Web pages open in a sheet inside the app (`SFSafariViewController`), not in Safari, so that they are closed with Done and the user is back where they were.

- The sheet does not share the cookies of Safari. It keeps the app's own, so a sign-in to openrouter.ai is needed once in ZuChat and lasts as long as the site keeps it.
- Add Credits opens the credits page. No documented address opens the payment or sets an amount.

Every place that opens a web page does so:

- About: GitHub and Licence.
- Settings, OpenRouter: Manage Keys and Credit.
- Add Credits of the low credit warning.
- First open: Get a key.
- In chats: links in messages, the list of sources, and links in diagrams and other web content (`Text/Web.swift`).

Not these: the notification settings of iOS, citation links that stay in the app, and addresses that are not http or https, which iOS opens.

To take care of when it is built:

- One shared way of opening a link, so that a link added later behaves the same.
- The balance is read again when the sheet is closed.
- The privacy curtain of private assistants covers the sheet too.
- A link of a site that has an app, such as YouTube, opens in the sheet and not in that app.
- To try on the iPhone: still signed in after the app was closed, and paying on openrouter.ai inside the sheet.
