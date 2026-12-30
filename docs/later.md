# Ideas for after v0.1

A running list for later releases. Nothing here is agreed or designed yet, and none of it belongs in v0.1; that plan is [next.md](next.md).

| # | Idea | Notes |
|---|---|---|
| 1 | Shortcuts actions | Actions that hand back a reply without opening the app, also from the share sheet and the Action button. No Siri integration. To be tried on a sideloaded build first |
| 2 | Read a reply aloud | From the menu of a reply, with the voices of the iPhone. Free |
| 3 | Suggested replies | Two or three to tap under a reply, written by Apple's model or a cheap one |
| 4 | Compare models | Ask another model for the same reply and see both |
| 5 | A tool for reminders | Close to the calendar tool |
| 6 | A tool for the location | For questions about what is nearby |
| 7 | Image generation | Needs models that do not only write text, which v0.1 leaves out. Costs more |
| 8 | Automatic backup | To a folder of your choice, as often as you choose. See below |
| 9 | Say when a reply was cut off | At the model's length limit, "Reply cut off" with a Continue button. The reason is read from OpenRouter already, and nothing seems to show it |
| 10 | Retry on a failed reply | A button where the reply should be, instead of an alert and then Regenerate |
| 11 | Offline notice | "No connection" before sending, with the text kept until the iPhone is online again |
| 12 | Copy a table | In one step, pasting cleanly into Numbers or Notes |
| 13 | Remember the place in a chat | A long chat opens where it was being read, not at its end |
| 14 | Jump between your messages | Hold the down arrow to reach the question before, in a long chat |
| 15 | Mark unread replies | A dot in the sidebar for a reply that finished while another chat was open |
| 16 | Private mode for an assistant | One switch per assistant. See below |
| 17 | Default assistant at a cold start | A setting for the assistant the app opens on. A private assistant cannot be chosen |

Turned down: web search (too expensive) and Siri integration.

## Automatic backup (8)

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

## Private mode (16)

One switch on an assistant does all of this:

- Opening the assistant asks for Face ID.
- After the app was closed (swiped away, not only left), it does not open on this assistant again. It opens on the default assistant (17).
- Its chats are left out of searches across all assistants.
- Text copied from it stays on this iPhone and does not reach other Apple devices.
- Its memory is never shared with other assistants. This wins over any setting that says otherwise.
- Its chat is covered in the app switcher.
- A small padlock on its picture or in its row shows that it is private.

To take care of when it is built:

- An app cannot count on being told that it was swiped away, so this is done at every cold start. That includes one after iOS itself ended the app.
- Face ID is also needed on other ways in, such as a notification or a search of this assistant's chats.
- Memories that were shared before the switch was turned on are already in the shared memory and have to be dealt with.
