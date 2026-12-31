# Turnleaf

A native macOS window for your local Codex conversations. Find a thread by project, pick up a draft, or branch a conversation when another client has it open.

Built with SwiftUI and AppKit. English and Russian. [MIT license](LICENSE).

![Turnleaf showing a sample Swift conversation, project sidebar, model picker and usage indicators](docs/preview.png)

*The preview uses sample data. You can [render it locally](Tests/Preview.swift) without connecting to an account.*

## Try it

You need macOS 15 or newer and a signed-in [Codex CLI](https://github.com/openai/codex). The prebuilt disk image targets Apple silicon. The deployment target is macOS 15, with testing on macOS 27.2.1.

1. Install the CLI and run `codex login` if you have not signed in yet. Turnleaf can also use the CLI bundled with a compatible installation of ChatGPT for Mac.
2. Open the DMG from [Releases](https://github.com/mxszin/turnleaf/releases) and drag Turnleaf into Applications. The app is ad hoc signed and has no Apple notarization. If macOS blocks it, you can build from the source below.
3. Open Turnleaf. Choose a project in the sidebar or add a folder, then press **⌘N**. The first message starts a thread in that folder. Requests use the selected CLI profile and count toward its usage.

Turnleaf is an independent project. OpenAI does not develop, sponsor, or endorse it.

## What you can do

- Search project history, read archived conversations, rename threads, and copy a chat as Markdown.
- Switch models and reasoning effort, choose a permission mode, attach images, and send a follow-up while a task runs.
- See account limits, reset times, token counts, and context estimates where the CLI reports them.
- Open file links in VS Code, including line and column references. Copy code or paste a Markdown table into a spreadsheet.
- Keep a draft when a second client holds the write lock. Retry or send in a new branch. Drafts stay in memory until you quit.

| Shortcut | Action |
| --- | --- |
| ⌘N / ⌘R | New chat / refresh |
| ⌘F | Find in the open conversation |
| ⌘V | Paste text or an image |
| Return / Shift-Return | Send / insert a line break |
| ⇧⌘O | Open the working directory in VS Code |

The app follows the preferred language for Turnleaf in macOS Language & Region. English is the fallback language.

## CLI discovery

Turnleaf runs `codex app-server --listen stdio://` as a child process. It checks an explicit `TURNLEAF_CODEX` path first, then absolute PATH entries, standard Homebrew and user binary directories, and finally the CLI in /Applications/ChatGPT.app. An invalid explicit override stops startup. Finder does not always inherit your shell PATH. For a custom installation, quit Turnleaf and launch it from Terminal with the full path.

```sh
TURNLEAF_CODEX="$(command -v codex)" /Applications/Turnleaf.app/Contents/MacOS/Turnleaf
```

An absolute `CODEX_HOME` selects a different CLI profile. Otherwise the app uses the default profile in `~/.codex`. For new chats without a selected folder Turnleaf defaults to `~/projects` or creates `~/Projects` if needed.

## Privacy and permissions

Turnleaf uses the [Codex app-server protocol](https://developers.openai.com/codex/app-server/). The CLI handles sign-in and model traffic. Sending a prompt can transmit text, images, file references and project context to the configured provider. Ordinary file attachments add local paths to the prompt.

The app reads the local project index and usage information from the CLI's SQLite database in read-only mode. It can read recent token records from local session logs. These formats and some app-server methods are experimental. Missing metadata can leave limits or context estimates blank. Renaming, archiving, restoring, and sending messages affect shared CLI history. Added folder paths are saved in macOS preferences.

Default mode asks before expanding project permissions. Read only limits command writes and network access. Auto review delegates approval decisions to Codex when available. Full access requires confirmation and can allow changes outside the project. Changing chats resets the selection to Default. Review each command before approving it.

## Build and test

Install recent Xcode Command Line Tools with a macOS 15 or newer SDK. Run these commands from the repository root. No package manager is required.

```sh
zsh test.sh
zsh build.sh
open .build/Turnleaf.app
```

The tests use a mock server. `zsh Scripts/smoke.sh` checks the real local CLI with a temporary profile without sending a model request. `zsh Scripts/preview.sh` renders the sample screenshot. After building, `zsh Scripts/package.sh` creates a verified DMG and checksum in `.build`.

## Help test Turnleaf

The most useful reports right now are about standalone CLI installs, branching a busy thread, and long chat histories. [Open an issue](https://github.com/mxszin/turnleaf/issues/new) with your macOS version, CPU architecture, CLI version, and a minimal example. Remove credentials, private paths and chat contents first.

See [performance notes](docs/performance.md) for early measurements and their limitations.
