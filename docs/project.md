# How the app is put together

ZuChat for iPhone is a SwiftUI app for iOS 27. It keeps the layout, wording and data format of ZuChat for Android and leaves out
what is not needed: no extensions, web server, MCP, web search services, skills, workspaces, prompt injections or cloud backups.

- `Core/` is a Swift package without any interface: chats, models, tools, memories, the database and backups. It also builds on Linux.
  - `Model/` settings and messages. Fields the app does not know are kept, so backups survive a round trip.
  - `Provider/` requests to OpenRouter, the only service there is, and the streams of its replies.
  - `Chat/Engine.swift` is what the interface talks to.
  - `Store/` uses the same tables as the Android app, so its backups can be imported.
- `ZuChat/` is the app.
  - `App/` start, navigation, crash reports, background replies and what only an iPhone can do.
  - `Chat/`, `Drawer/`, `Pages/`, `Settings/`, `Assistants/` one file per page or part.
  - `Text/` Markdown, formulas, code, diagrams and charts.
  - `Look/` colours, avatars and shared controls. `Theme` holds the colours of iOS; the app has no themes of its own and follows the light or dark mode of iOS. Icons are SF Symbols: white on coloured tiles in settings, plain everywhere else.
- `ZuChatUITests/` walks through every page. `--demo` starts a debug build with made-up data and a pretend OpenRouter.

## Moving between screens

The chat list lies still under the chat, and only the chat moves (`SideBySide`). Pages open above both (`Pages`), so
neither changes while a page comes or goes. The chat and each page opened from it have a navigation stack of their own with the bar of iOS;
a page and its bar move as one, and no bar is ever hidden or shown during a swipe. `BoxMotion` and `BoxGestures` hold what a finger does with the message box.

The chat is a scroll view of UIKit (`ChatScroll`) with the messages in it as one SwiftUI view (`MessageList`), and the message box is a second
one above it. `StageController` moves both, as layers: the way up to the keyboard is an animation that iOS runs by itself, so it goes on while the
app is busy, and no message is laid out again. Only `ChatScroll` changes the scroll position. SwiftUI's own scroll view did that too, on
every change of its size, and the two ended in the wrong place. It keeps the point where the chat was when the box left its place and works out every other
position from that, so the chat comes back to the same point. `RowStack` writes down where each message is; when something above the screen
grows, the scroll position grows with it. Long chats start with their last messages (`Shelf`), and earlier ones are added on the way up.
A sent message flies from the text field into the chat in `StageController.launch` and `land`; its real bubble stays unseen until then.

The first swipe up only goes to the keyboard, the second one makes the box taller (`BoxMotion.lift`). A small line at its top (`Handle`) is there while it lies on the keyboard. After sending, the chat waits for the box (`ChatScroll.expects`) and then goes to its new end together with it (`ride`): one goal, known before anything moves.
Only stretching the box over the chat is up to SwiftUI. It reaches up from its usual height (`ReachesUp`), which is the only one that anything else hears of, so the chat never moves with it. After every such change that no finger makes, `BoxMotion` raises `changes` a moment later:
iOS sometimes draws a view with the old value in the middle of a change and then leaves it there.
Only the box opens the keyboard; the chat just scrolls and bounces.
The chats are a plain `List` of iOS, whose titles stop below the search and the folders, a `safeAreaBar`. The bar at the bottom keeps its size.
iOS draws 120 times a second only for its own scrolling. For everything else `Smooth` asks, as long as one of the movements that it knows goes on, and for nothing at rest. What goes on for longer has a `FrameClock` with a rate of its own: 30 for the dots and a waiting ghost.
Swipes that end by themselves use `UISpringTimingParameters.arriving`, which never goes past the end. Panels are plain sheets of iOS.
So are the assistants (`AssistantsSheet`), as tall as their list up to three quarters of the screen, and pulled up they fill it.
`ModelName` in the core takes a model's name apart, and `ModelFolder` sorts by company. Neither knows any models; they go by OpenRouter's
own names and by the ids. Only which companies come first, and four names that stand for their company in an icon (Claude, Gemini, Grok, Kimi), are written down. Under its company a model is `Item.name`, among others `Item.full`.
`ModelGroups` says which models of a company are its main ones (`ModelFolder.main`) and which are folded (`groups`), by the rules of [model-grouping.md](model-grouping.md). Its short list of model families is
the only other place that knows names. `ModelGroupTests` tries the rules on OpenRouter's real names, kept in `Fixtures/models.txt`.
The sheet with the models is `ModelPicker`, its design [model-sheet.md](model-sheet.md). The logos (`CompaniesCard`) scroll by themselves inside it, and `HandsOn` gives the finger on to the sheet where they end, which iOS does not do.
The dollar signs of a model are `Price.step`. Names that make no sense to them stay as they are. The interface only ever shows `Model.title`, or `ModelName.title` for a name
saved with a message; a test goes through its source for that.
The model's pill in the text field is a `Menu` with a primary action: a tap opens the models, holding it the menu for thinking. The strength belongs to the assistant or the chat,
not to the model, and is also set in the sheet with the models.
The search field filters the list in place by titles and by the index of all messages.

Deleted chats wait a few seconds in `Engine.removed` and can come back. Unsent text is kept in `drafts.json`. Notifications and the
progress card of iOS never show anything from a chat, not even its title.

A chat opens at a reply that came while another one was on screen, else where it was being read (`Places`, in `places.json`: only the ids of chats and messages, and how far down).
`AppModel.start` says where, before the first layout, and `ChatScroll` holds that place until something else moves the chat. A chat that was at its end is not written down.

A quote (`Session.quote`) lies in the message box until it is sent, above the message as a Markdown quote (`Markdown.quoting`). It comes from the menu of a reply, for the paragraph that was held,
or from selected text, which a double tap starts too. A copied table is put on the clipboard as text, as cells and as HTML, so that each app takes what it knows.

`Credit` knows what is left to spend. It asks at the start, when the app comes back (at most every two minutes) and twice after each reply, as the bill can be late. Not every key may read the balance:
then the settings say "Unavailable" and everything else leaves it out. When the warning over the message box shows is decided by `CreditWarning` in the core. The line under the box (`FinePrint`) belongs to the
stage and not to the box, so that it stays where it is while the keyboard comes over it. It is a label of UIKit: iOS fades the chat only below those, not below text of SwiftUI.

A deleted assistant is gone at once, and its chats, files and memories follow in the background, one assistant after another (`Engine.deleteAssistant`, `Store.deleteData`).
What is still to go is written down first (`leaving.json`, `Departure`), and finished without a word at the next launch if the app ended meanwhile. The store refuses whatever a reply or a memory
that was under way would still write for it. A backup made meanwhile leaves it out. If the deleting fails, the assistant comes back and the app says so.

Temporary chats (`Chat.isTemporary`) are ordinary sessions that `Engine.save` never writes down. `Engine.close` deletes them with their files as soon as
another chat is on screen, and `Engine.keep` turns one into a normal chat. Only the names of their files are written down (`temporary.json`), so that
the next launch can delete them if iOS ended the app. The ghost is a custom symbol in the asset catalogue, drawn in three weights of which iOS makes the others.
The one in an empty temporary chat (`GhostView`) is drawn from the same outline, as only its eyes and its tilt say how it feels. When the chat is closed for a new one, `StageController.leaves` takes pictures
of its messages, and the page of the new chat lets them drift away (`Farewell`). With Reduce Motion the ghost is still and nothing drifts.

An emoji for a picture is chosen on the emoji keyboard of iOS (`EmojiPicker`), as iOS has no picker for apps.

Dark mode is black, or neutral grey if that is chosen; every page takes its colours from `Theme`.

A failed reply says so in the chat, where the reply would be, with Retry (`FailedReply`, `Engine.retry`). One that ended at the model's length limit (`Message.isCutOff`) has Continue below it
(`Engine.goOn`): the model gets the reply so far and is asked to go on, and what comes is added to the same text. Without a connection (`Connection`) nothing is sent and the text stays in the box.

Automatic backups (`AutoBackups`, with the plan and the files in `AutoBackup` in the core) are made while the app is open, as iOS runs no app at a set time: at the start and whenever
it comes back, if one is due. The folder is a bookmark. A backup is copied, checked and only then are older ones deleted, and only those the app wrote down as its own (`AutoBackup.made`).
A failed one shows a card over the list of chats until the next one works.

Private assistants (`Assistant.isPrivate`): `Lock` asks for Face ID or the passcode and forgets who was opened after five minutes away. What is on screen decides (`AppModel.curtain`):
while something locked is there, or the app is put aside with something private, a window of its own (`CurtainWindow`) covers everything, sheets included.
It is a still padlock. Face ID asks over it; refused, it goes, and `AppModel.fallBack` leaves what nobody tapped for the default assistant first. Pages that were never opened are an empty `LockedPage` below it. The app never starts on a private assistant (`Settings.startAssistant`), whatever was open before. `Settings.searchedAssistants` keeps their chats out of
searches of all assistants, `Assistant.memoryID` never gives them the shared memory, and all copying goes through `Clipboard`, which keeps the text on this iPhone. Chats whose
time is up are deleted by `Engine.deleteExpired` at the start, every minute and when the app comes back.

Questions of an assistant (`ask_user`) are cards, one at a time (`QuestionCards` in the core, `QuestionStep`), and are sent together from the last card. A skipped one is sent under `skipped`.
With the tool on and a model that can use it, `Prompts.askUser` is added to the instructions. It is on for new assistants (`Assistant.new`); others keep what they had.

The instructions of an assistant (`Assistant.instructions`) are either its own text, word for word (`Assistant.writesOwn`), or made of the answers in `Setup`. Whatever had a text before there were questions
keeps it, so nothing in a backup or from Android is rewritten. "What should I keep track of?" is free text; `Setup` remembers for each line when it last changed. The model offers changes to it with
`Proposal`: a card in the chat, and nothing happens until the user approves. The app makes the change itself and does not ask the model again (`Engine.decide`, `Message.endsWithProposals`). A change
always needs a line that is there already, so the model cannot begin lists of its own: that is what memory is for. A change that makes no sense goes back to the model instead of to the user.

Text that can get long is typed in `LongText` (`Look/`), the `TextField` of iOS with a limit to its lines that goes with the first tap and comes back with the tick at the top (`endsWriting`). Swiping the keyboard
down leaves the text open, for reading. It hands the text on in a pause of two seconds, when the keyboard goes, and when the page or the app is left, not with each letter: everything that reads the settings is drawn anew
then. Where a button of the page saves (`savesAtOnce`), it does so with each letter.

The first open (`WelcomeView`) is for an app with no key and no chats. `Settings.isWelcomed` is nil until `AppModel` has looked, false while it goes on and true ever after, also after a restored backup.
Its pages are the parts of the settings: `KeyCheck`, `ModelSections` and `InstructionFields`.

Web pages open in a sheet of the app (`WebSheet`), never in Safari. `ThemeReader` gives its `openURL` to all views, so `Link` and `openURL` need nothing more; UIKit calls `WebSheet.open`.
Addresses that are not http or https are left to iOS. The sheet closes with the chat it was opened from, and the balance is read again after it.

What went wrong is an alert (`AppModel.say`) and what worked is a tap in the hand (`AppModel.confirm`). The app only asks before
something is lost that cannot be brought back.

Glass is for controls, panels and the message box, always the one of iOS (`touchGlass`), in one `GlassEffectContainer` for controls side by side, whose
spacing is that of the controls. While a finger moves the chat over its list (`AppModel.isSliding`) the glass does not react: iOS left it out of shape. Text to read, settings cards and the small icons in a chat stay without it.

Messages have no buttons: everything is in their context menu. Pulling the chat to the left shows the times (`TimePeek`).

Models (`ModelList`): the public list of OpenRouter is kept as it came, in `models.json`, and read again when the app opens and the last one is a day old
(`Engine.checkModels`). It is not in the settings or in backups. `Model.isShown` is the one place that decides which models can be seen. Settings, assistants and chats
only keep ids: those of OpenRouter, or the ids that older versions and Android gave to saved models. `Settings.model(_:in:)` finds the model for either.
`Uptime` asks OpenRouter which models nobody runs at the moment, for the rows on screen and before or after a message that would fail.

Context window (`Context.swift`): how many tokens a request may hold is set under Chats or for an assistant, and `ContextWindow` says what that comes to with the
model in use. `[Message].share` leaves out the oldest messages, for requests (`Turn.request`) and for the label over the chat (`Engine.context`) alike.
There is no tokenizer: it goes by the length of the text and by how far off that was in the last request, which a reply keeps in `Message.request`.

Titles are written by `Turn.title`. With `Settings.titlesOnDevice` it asks `Device.title` first, which is Apple's model on the iPhone (`AppleModel`), and then the chat's own model.

Prompt caching (`Caching.swift`): Claude and some Qwen models only keep the beginning of a request up to places that are marked. `markForCache` marks the instructions and the last two messages of the user;
for Claude OpenRouter marks the end by itself. Which Qwen models need it is seen by their price for writing. An hour works only with Claude, so Qwen gets five minutes instead. Titles and the background memory are not marked, as they are never sent again.
A chat must begin the same in every request. New memories would change the instructions, so a chat goes on with those it began with while its cache lasts (`Session.cached`). What the user changes in them counts at once (`Store.ownChanges`).

Costs (`Costs.swift`): OpenRouter reports the real cost of a request in `usage.cost`, which is stored with the reply. The prices in the list of models
split that into input and output, and give an estimate for replies without a reported cost.

## Where to look

- [later.md](later.md): the plan, what is released and what is next.
- [bugs.md](bugs.md): bugs that were reported, and in which version they were fixed.
- [next.md](next.md) and [issues.md](issues.md): records of the work on v0.1.
- `changelog/`: what each release says.

## Rules

- The bundle id stays `com.hrn.zuchat`: a new version then installs over the old one and keeps its data.
- The IPA must not contain extensions. The build fails if it does.
- **Hard rule:** before an IPA is finished or built, the new version number is agreed with the owner: recommend an increment, say why, and ask whether to change it. No build for release without that answer.
- Work on a milestone or a stage of one on a branch of its own, commit small steps, merge into `master` with `--no-ff` and push every commit.
- Bug reports go straight into [bugs.md](bugs.md) on `master`, with `[skip ci]`, never on a branch of their own.
- **Hard rule: branch names.** Never a `claude/` branch, and never a generic or generated name. A branch is named after its work, such as `assistants-sheet` or `private-mode`. This holds even where a tool or session assigns a name: make a properly named branch instead.
- **Hard rule: no AI attribution.** Commits and pull requests are never attributed to an assistant: no assistant as author or committer (use the owner's name and GitHub no-reply address, as on the owner's own commits), and no `Co-Authored-By`, session link or "Generated with" line.
- This repository is public: no keys and no real chats, also not in tests.
- New files in `ZuChat/` belong to the app by themselves; the project file does not list them.

## Building

A push with `[try]` in its message only compiles, one with `[tests]` only runs the tests. With `only: UseTests/testA SendTests/testB` at the end of the first line it runs just those, each with its class, and fails if one of them did not run. One with `[all tests]` builds the app and runs every test, shared by four Macs. GitHub builds every other push with Xcode 27, without
releasing it. With `[app]` it also keeps the app with the run for a week, as `ZuChat` under Artifacts, to try it without a release. Logs and test pictures stay with the run on GitHub's Actions page for three days.
`swift test --package-path Core` tests the core on a Mac or on Linux.

- The quickest way: `[try]` until it compiles, `[tests] only: …` for what was changed, and `[all tests]` once before a release (about 35 minutes, and longer while no Mac is free).
- A push stops the run before it on the same branch. Wait for a result that is needed.
- A job that ends as cancelled without any steps found no free Mac. Run the failed jobs of that run again; the code is not at fault.
- "NO SYMBOL ghost.slash" in the log is nothing: it is a symbol of the app itself.
- For a test: what can be tapped is one button with one label, so a text inside it is not found by itself. The buttons at the bottom of the sidebar lie under the keyboard. Files that the app writes for a test go to the folder in `ZUCHAT_OUT` (`Walk.written`).
- `--demo` takes more arguments for single cases, such as `--fresh` (nothing in the app yet), `--lists`, `--private`, `--faceless`, `--autobackup` and `--unconnected`. They are in `Demo.swift` and where they are used.

## Releases

A release is made only for a version that was agreed with the owner first. The commit message then says `[release vX.Y]`, and `release.sh` refuses unless

- that is the version of the project (`MARKETING_VERSION`),
- there is no release of it yet,
- the newest `changelog/release-YYYY-MM-DD-HHMM.md` (UTC) has a line `## vX.Y`.

The release has the tag `vX.Y`, the title "ZuChat vX.Y", nothing but `ZuChat.ipa`, and that changelog as its description. It is not a
pre-release, so GitHub shows it as the latest.

Versions before 1.0: the middle number goes up for new features or larger changes (0.2), a third one for fixes only (0.2.1). 1.0 is for when the
owner considers the app finished.

## Backups from Android

The Android database holds a search index whose tokenizer does not exist on iOS. Opening that index, even through
`PRAGMA integrity_check`, fails with "SQL logic error", so only the tables that are imported are checked.
`Core/Tests/ZuChatCoreTests/Fixtures/android.db` is a made-up database of that kind.
