<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/icon-dark.svg">
  <img src="docs/images/icon.svg" width="96" alt="The ZuChat logo">
</picture>

# ZuChat for iOS

A native iPhone app for chatting with AI models, using your own API key.

[Download](https://github.com/Haroon01/ZuChat-iOS/releases) · [Install](#install) · [Build](#build) · [Licence](#licence)

<img src="docs/images/sidebar.png" width="23%" alt="The list of chats with folders and pinned chats"> <img src="docs/images/formatting.png" width="23%" alt="A reply with a formula, a table, code and a diagram"> <img src="docs/images/question.png" width="23%" alt="An assistant asking a question with answers to tap"> <img src="docs/images/statistics.png" width="23%" alt="Statistics about chats and tokens">

</div>

## About

The project began as a way to experiment with agentic tools such as Claude Code, and has since grown into an app used daily.

Most of the apps available either locked features behind a subscription or had a cluttered interface. The goal is a clean, minimal alternative with no subscription, where the only cost is what is used through OpenRouter.

## What it is

ZuChat connects your iPhone straight to [OpenRouter](https://openrouter.ai), which gives you the models of OpenAI, Anthropic, Google and many others with a single key. You pay OpenRouter for what you use. ZuChat has no account, no subscription and no server of its own.

It is written in SwiftUI and UIKit for iOS 27, with Apple's own controls and Liquid Glass.

## Features

**Chats**
- Replies appear as they are written, and carry on when you leave the app
- Edit a message, ask for another version of a reply, or fork a chat
- Continue a reply that was cut off, and retry one that failed
- Send photos, videos, audio and files
- Folders, pinned chats and a search through every message
- Temporary chats that are never saved, unless you decide to keep one

**Assistants**
- As many as you like, each with its own instructions, model, picture and settings
- A context window you set in tokens, from 500 up to all the model can take
- A memory that carries over from one chat to the next, which you can read and edit
- Tools for the calendar, the clipboard, date and time, JavaScript and charts
- Questions back to you, one card at a time, with answers to tap
- Private assistants that open with Face ID, stay out of searches and can delete their chats after a time

**Reading**
- Markdown with tables, code, formulas, diagrams and charts
- Light and dark mode, with fonts and sizes to choose from

**Costs**
- What each reply and each chat has cost
- Titles of chats by the model of Apple Intelligence on your iPhone, for free, if you like
- Statistics by model and over time

## Install

You need an iPhone with **iOS 27** and an [OpenRouter key](https://openrouter.ai/keys).

1. Download `ZuChat.ipa` from the [releases](https://github.com/Haroon01/ZuChat-iOS/releases).
2. Sign and install it with a sideloading tool. The file is not signed, and the app is not in the App Store.
3. Open ZuChat, go to Settings and enter your key.

A new version installs over the old one and keeps your chats, as long as you sign it with the same Apple account.

## Privacy

- Chats, memories and settings are kept on your iPhone. There are no analytics and no ads.
- Your messages go to OpenRouter and to the company that runs the model you chose. Their terms apply.
- Notifications never show anything from a chat.
- **A backup contains your API key and all chats, those of private assistants too.** Keep the file to yourself.

## Backups

ZuChat saves your chats, files and settings in one file, and restores them from it.

It can also make backups by itself, into a folder you choose, every 12 or 24 hours, weekly or monthly. iOS does not let an app work at a set time, so a backup that is due is made when ZuChat is open. Older ones can be deleted by themselves.

## Build

You need a Mac with Xcode 27.

```sh
git clone https://github.com/Haroon01/ZuChat-iOS.git
cd ZuChat-iOS
open ZuChat.xcodeproj
```

Choose your team under Signing & Capabilities, then run the app. To try it without a key, add `--demo` to the launch arguments of a debug build: it starts with made-up chats and a pretend model.

The core has no interface, and its tests also run on Linux:

```sh
swift test --package-path Core
```

| Folder | What is in it |
|---|---|
| `Core/` | Chats, requests, tools, memory, the database and backups |
| `ZuChat/` | The app |
| `ZuChatUITests/` | Tests that walk through every page |
| `docs/` | [How the app is put together](docs/project.md) |

## Contributing

This is a personal, opinionated app. Pull requests and feature requests are unlikely to be accepted. [Bug reports](https://github.com/Haroon01/ZuChat-iOS/issues) are welcome.

## Credits

ZuChat is based on [RikkaHub](https://github.com/rikkahub/rikkahub), an Android app. It uses [cmark-gfm](https://github.com/swiftlang/swift-cmark) for Markdown and [Mermaid](https://github.com/mermaid-js/mermaid) for diagrams.

## Licence

[GNU AGPL v3](LICENSE). You may use, change and share ZuChat, as long as you share your changes under the same licence.
