# TernaryCode Mobile (Android · Flutter)

Native Android remote companion app for **TernaryCode** desktop — built with Flutter + Impeller using the exact **Slate** design language (`design/index.html`).

## Features

- **QR & Manual Pairing + Wi-Fi LAN Discovery**: Scan the QR code from desktop `Settings → Phone` (`http://<lan-ip>:7890/?pair=<code`> or Tailscale / Cloudflare / ngrok tunnel) or enter address & code manually with automatic Wi-Fi subnet discovery.
- **Android Keystore Token Security**: Each paired host stores its revocable Bearer token inside Android Keystore (`flutter_secure_storage`) with multi-host switching and clean offline/revoked recovery.
- **Native cards for what agents ask (Claude Code, Codex, Antigravity CLI)**: with TernaryCode desktop `0.3.35+`, every interactive moment of the agent's terminal becomes a card above the composer: permissions with the command or the diff (`Allow`, `always`, `No`, or `No` with a note for the agent), questions with choices (one, several ticked, typed in, multi-question steps and the review), Claude Code's plan (read it whole, approve, or say what to change), folder trust, updates and menus (`/model`, `/resume`, …). The desktop reads the question from the live screen and types the keys for the answer, refusing an answer to a question that changed meanwhile. A status strip shows what the agent is doing, its mode (tap: next mode) and model, and the composer offers each agent's own slash commands.
- **Scroll back to the start of a long answer**: with TernaryCode desktop `0.3.36+`, scrolling up past the top of the live output loads the earlier output in place (the terminal's scrollback, or for Claude Code and Codex, which draw full-screen, their own conversation log); scroll back down or tap **Live** to follow the agent again.
- **Live Terminal & Agent Control**: Real-time Server-Sent Events (`/api/events`), ANSI SGR + diff-tinted output rendering, amber attention rings, thumb-sized `Approve / Reject / Stop` controls, quick terminal keys (`Enter`, `Esc`, `^C Stop`, `Tab`, `↑`, `↓`), prompt composer, and Fullscreen Terminal (`A− / A+` zoom, line wrap toggle, scrollback pill, copy).
- **1-Tap Rate Limit Failover**: Same-provider prioritized `Resume <profile>` buttons when an agent hits its 5h/weekly limit, plus compact `Switch account` chips while running.
- **Switch sessions**: Tap the project name in Live to search by task, model, branch or account. Filter to pending requests, limits and failures with **Needs you**. Unsent drafts stay in memory, separate for each computer and pane.
- **Search output**: Use the magnifier in fullscreen to search a stable snapshot or load more history, then copy a matching line. If text reached the desktop but Enter was not confirmed, inspect the terminal before using **Send Enter only**.
- **Inbox, Projects & Quotas**: Cross-project Inbox (`All / Needs you / Finished`) with inline actions and full command inspection; searchable Projects & Worktrees with `Resume`, including Devin CLI; Accounts & Quotas with separate 5h and weekly meters. Failover respects the desktop's cross-provider policy.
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

Open [`design/index.html`](design/index.html) directly in any browser to view all 14 screens, the interactive prototype, Slate Dark/Light tokens, and the Companion API mapping.
