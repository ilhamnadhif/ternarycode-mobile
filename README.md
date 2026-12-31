# TernaryCode Mobile (Android · Flutter)

TernaryCode Mobile is the Flutter companion for Android. The dark and light themes follow the default desktop colors.

## Native workspace

A paired desktop supplies the available actions for each chat. Tap the project name to switch sessions. Open the branch icon in a supported project to browse changes, commits, requests, issues and CI/CD jobs. Git queries run on the paired desktop. They use its existing GitHub or GitLab CLI login. Use [TernaryCode Desktop v0.3.107](https://github.com/ilhamnadhif/ternarycode/releases/tag/v0.3.107) or later for repository views.

| Live chat | Provider and model | Context usage |
| --- | --- | --- |
| ![Live chat](design/native/chat-dark.png) | ![Provider, account and model](design/native/model-picker.png) | ![Context usage](design/native/context.png) |
| **Agents** | **Agent report** | **Reasoning effort** |
| ![Agents](design/native/agents.png) | ![Agent report](design/native/agent-report.png) | ![Reasoning effort](design/native/effort.png) |

Tap the model name to browse providers and accounts. Search across model catalogs or change the reasoning effort separately. Browsing keeps the current session intact. Switching to OpenCode or Copilot from the phone requires [TernaryCode Desktop v0.3.109](https://github.com/ilhamnadhif/ternarycode/releases/tag/v0.3.109) or later and a configured CLI login.

Tap the ring below the composer to see the current context window and session totals. Input, cache, output and cost appear when reported by the desktop. In **Agents**, open a task to read its report and activity. Swipe between reports or use Back to return to the filtered list. The parent session controls delegated tasks.

[Light chat](design/native/chat-light.png), [pipelines](design/native/pipelines.png) and the examples above use fixture data. Regenerate them with `TC_NATIVE_SHOTS=design/native flutter test test/native_workspace_test.dart`.

[Multilingual chat on Android](design/native/multilingual.png) shows the same renderer on an Android emulator. Paragraphs follow the first letter's reading direction. Code blocks stay left-to-right and support horizontal scrolling and copying. The app uses bundled Inter and JetBrains Mono with system font fallback for emoji, symbols and other scripts. Rare glyphs depend on device fonts.

- Live renders the native conversation, Markdown, grouped tool activity, diffs, plans and read-only delegated tasks. Terminal sessions keep the terminal controls.
- The Live badge counts sessions awaiting attention. Tap the project name and choose a session under [Needs you](design/native/needs-you.png) to respond.
- The composer syncs text with desktop. Choose between two drafts when edits conflict. Use `@` for project paths and `/` or `$` for provider commands.
- Attach up to eight files totaling 12 MB. Local selections stay on the phone until send. Desktop attachments must be handled there. Tap a file to preview an image or text document. Other formats show file details and a save option for shared files.
- During a turn, **Queue** schedules a follow-up. **Steer** directs a supported running turn immediately. Open the queue to steer an individual message, edit its text and attachments without replacing your draft, remove a row, or resume a paused queue. Per-message controls require [TernaryCode Desktop v0.3.110](https://github.com/ilhamnadhif/ternarycode/releases/tag/v0.3.110) or later. Older desktops offer limited text-only editing.
- In **Settings → Accounts**, search by account, provider or plan. Close the list to return to the same settings position.
- Model, effort, account and permissions follow the active provider. A bypass change requires confirmation. Open the session menu to branch or export loaded messages.
- Git views are read-only. The app refreshes active runs while the list is visible. Git writes, the general file editor, automation management and browser tools remain on desktop.

## Features

- **QR & Manual Pairing + Wi-Fi LAN Discovery**: Scan the QR code from desktop `Settings → Phone` (`http://<lan-ip>:7890/?pair=<code`> or Tailscale / Cloudflare / ngrok tunnel) or enter address & code manually with automatic Wi-Fi subnet discovery.
- **Android Keystore Token Security**: Each paired host stores its revocable Bearer token inside Android Keystore (`flutter_secure_storage`) with multi-host switching and clean offline/revoked recovery.
- **Native cards for what agents ask (Claude Code, Codex, Antigravity CLI)**: with TernaryCode desktop `0.3.35+`, every interactive moment of the agent's terminal becomes a card above the composer: permissions with the command or the diff (`Allow`, `always`, `No`, or `No` with a note for the agent), questions with choices (one, several ticked, typed in, multi-question steps and the review), Claude Code's plan (read it whole, approve, or say what to change), folder trust, updates and menus (`/model`, `/resume`, …). The desktop reads the question from the live screen and types the keys for the answer, refusing an answer to a question that changed meanwhile. A status strip shows what the agent is doing, its mode (tap: next mode) and model, and the composer offers each agent's own slash commands.
- **Scroll back to the start of a long answer**: with TernaryCode desktop `0.3.36+`, scrolling up past the top of the live output loads the earlier output in place (the terminal's scrollback, or for Claude Code and Codex, which draw full-screen, their own conversation log); scroll back down or tap **Live** to follow the agent again.
- **Live Terminal & Agent Control**: Real-time Server-Sent Events (`/api/events`), ANSI SGR + diff-tinted output rendering, amber attention rings, thumb-sized `Approve / Reject / Stop` controls, quick terminal keys (`Enter`, `Esc`, `^C Stop`, `Tab`, `↑`, `↓`), prompt composer, and Fullscreen Terminal (`A− / A+` zoom, line wrap toggle, scrollback pill, copy).
- **1-Tap Rate Limit Failover**: Same-provider prioritized `Resume <profile>` buttons when an agent hits its 5h/weekly limit, plus compact `Switch account` chips while running.
- **Switch sessions**: Tap the project name in Live to search by task, model, branch or account. Filter to pending requests, limits and failures with **Needs you**. Unsent drafts stay in memory, separate for each computer and pane.
- **Search output**: Use the magnifier in fullscreen to search a stable snapshot or load more history, then copy a matching line. If text reached the desktop but Enter was not confirmed, inspect the terminal before using **Send Enter only**.
- **Projects** keeps the desktop folder order. Tap a status count at the top to jump to a running session, an unread result, a request for input or a failure. Multiple matches open a list. Opening a result marks it as read on the desktop too.
- **Worktrees** created manually stay in the project tree. Find delegated tasks in the main chat under **Agents**. You can still open a worktree with an independent session.
- **Live and Settings**. Open the session switcher in Live and choose **Needs you** to review pending approvals, limits and failures across projects. Accounts shows separate five-hour and weekly quotas. Failover respects the desktop's cross-provider policy.
- [Settings](design/native/settings.png) shows account availability and usage. Tap **Accounts** to search profiles and see quotas, reset times and failover order in a separate panel. In both [dark](design/native/account-quotas.png) and [light](design/native/account-quotas-light.png) themes, the rightmost column shows the percentage used. When space is limited, token counts and reset times move below each bar.
- **In-App APK Self-Updater**: Checks `ilhamnadhif/ternarycode-mobile` GitHub Releases on launch & from `Settings → Check`, selects the phone's exact ABI (`arm64-v8a` / `armeabi-v7a` / `x86_64`), streams download with progress bar, verifies `SHA256SUMS.txt`, and launches Android's native PackageInstaller via `FileProvider`.
- **Android OS Integration**: Tap an alert to review it in Live. Short, single-line commands with explicit one-time permission choices support **Allow once** and **Reject**. Rate-limit notifications can resume on an available account. If the app has restarted, the host has changed or the request is stale, no action is sent. Optional device authentication for approvals, haptics, and Slate Dark, Light and System themes.
- **Interactive Demo Mode**: Preview every screen immediately without a desktop host from the Welcome screen.

## Quick Build & Sideload Install

```bash
flutter pub get
flutter analyze
flutter test

# Build arm64 APK for modern Android phones (~30 MB)
flutter build apk --release --split-per-abi

# Install directly over USB (ADB)
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

## Design Specification

Open [`design/index.html`](design/index.html) directly in any browser to view Flutter captures, the 11-screen interactive prototype, Slate Dark/Light tokens, and the Companion API mapping.
