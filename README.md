# Alice Mobile

**Your Alice agent, from your phone.** A low-latency Android remote for
[Alice Agent](../alice-agent): pair with a QR code, watch sessions stream, answer
approvals, browse projects and attach screenshots — while the agent keeps running
on your own computer.

<p>
  <img alt="CI" src="https://github.com/Stuko0/alice-mobile/actions/workflows/ci.yml/badge.svg">
  <a href="https://github.com/Stuko0/alice-mobile/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Stuko0/alice-mobile?include_prereleases"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.44-02569B?logo=flutter&logoColor=white">
  <img alt="Android" src="https://img.shields.io/badge/Android-6.0%2B-3DDC84?logo=android&logoColor=white">
</p>


---

## Why

Alice already runs on a computer you own. This app is the **remote**: it does not
run a model, it never sees your API keys, and it sends no telemetry. The agent,
its tools, its memory and its files stay on your machine; the phone is a thin,
fast client over the JSON-RPC gateway that Alice already exposes
(`alice serve` → `/api/ws`).

## Screens

Sessions list (server switcher, catch-up, recents) → streaming chat (markdown,
tool cards, approvals) → projects → settings. Dark Material 3, built for one
thumb.

## Features

- **Pair in seconds** — `alice pair --mobile` prints a one-time QR + code
  (5 minutes). Scan it, or type host + code.
- **Sessions** — recents, search, "Catch up" for sessions waiting on you, and
  offline reading from a local cache.
- **Streaming chat** — token deltas rendered as they arrive, markdown + code
  blocks, message actions (copy, read aloud).
- **Tools & subagents** — inline tool cards with summaries, durations and
  diffs; a sheet with live subagents and background shells you can stop.
- **Approvals & questions** — allow once / allow for the session / deny; answer
  `clarify`, `sudo` and secret prompts inline.
- **Projects** — project → sessions, and "new session here" with the project's
  working directory.
- **Images** — attach from gallery or camera, compress on-device, annotate with
  a pen before sending, view attachments full-screen.
- **Dictation & speech** — on-device speech-to-text and text-to-speech; audio
  never leaves the phone.
- **Low data, low battery** — one WebSocket, exponential backoff, coalesced
  deltas, paginated history, compressed images, no polling.

## Quick start

**1. On the computer running Alice**

```bash
# one-time code + QR (expires in 5 minutes, single use)
alice pair --mobile

# reachable from the phone:
alice serve --host 0.0.0.0                # same Wi-Fi (LAN)
# or keep it on loopback and expose it through a tunnel (recommended):
#   tailscale serve 9119      /      cloudflared tunnel --url http://127.0.0.1:9119
```

`alice pair` prints an `alice://pair?…` link together with the QR. If the
dashboard is bound to `127.0.0.1`, the command warns you that a phone on the LAN
cannot reach it.

**2. On the phone**

Install the APK (GitHub Releases or your own build), open **Alice**, tap
**Pair a computer**, scan the QR or type `host`, `port` and the code. That's it:
the recent sessions appear immediately.

If the camera cannot start (permission refused, no usable camera, another app
holding it), the scanner says which it is and offers **Open settings**, **Try
again**, **Scan from a photo** (picks the QR out of a screenshot) and **Type the
code** — pairing never depends on the camera working.

**3. Revoke any time**

```bash
alice devices list
alice devices revoke dev_1a2b3c4d
```

## Install

| Channel | How |
|---|---|
| GitHub Releases | [Latest release](https://github.com/Stuko0/alice-mobile/releases/latest) → `app-arm64-v8a-fdroid-release.apk` |
| Build locally | `scripts/build_apk.sh fdroid` → `build/app/outputs/flutter-apk/` |
| Install to a device | `scripts/install_apk.sh fdroid` (uses `adb install -r`) |
| Play flavor | `scripts/build_apk.sh play` |

The release workflow builds both flavors for every tag and attaches the APKs,
`SHA256SUMS.txt` and generated release notes.

## How it works

```
┌────────────────────────────┐        HTTPS / WSS         ┌──────────────────────────────┐
│ Alice Mobile (Flutter)     │  ───────────────────────►  │ alice serve (FastAPI)         │
│  • 1 WebSocket / server    │  /api/ws  JSON-RPC 2.0     │  • tui_gateway                │
│  • SQLite session cache    │  /api/pair   (code → token)│  • AIAgent + tools + memory   │
│  • Keystore device token   │  /api/upload (raw bytes)   │  • your files, your models    │
└────────────────────────────┘                            └──────────────────────────────┘
```

- **Transport**: one WebSocket per paired computer, JSON-RPC 2.0, server events
  pushed as `method:"event"` frames.
- **Pairing**: `POST /api/pair` exchanges the one-time code for a long-lived
  **device token** (hashed server-side, revocable). The token is sent as
  `Authorization: Bearer` (REST) or `?token=` (WebSocket) and stored in the
  Android Keystore.
- **History**: `session.resume` returns identity only
  (`include_messages:false`); the transcript is paged with
  `session.history {limit, before_seq, after_seq}` and cached in SQLite.
- **Streaming**: `prompt.submit` → `message.delta` / `message.complete`,
  `tool.start` / `tool.complete`, `approval.request`, `clarify|sudo|secret.request`.

### Module layout (modular monolith)

```
lib/
  app.dart, router.dart          # composition root only
  core/                          # notifications, small cross-cutting helpers
  design/                        # theme + shared widgets
  protocol/                      # JSON-RPC client, models, typed Alice client
  net/                           # server config, WebSocket transport, reconnect
  auth/                          # pairing link, device store, secure storage
  storage/                       # SQLite cache (sessions + transcripts)
  features/
    connections/  pairing/       # servers, QR scanner, manual code, TLS
    home/         projects/      # recents, catch-up, project tree
    chat/         activity/      # transcript, tools, approvals, prompts, shells
    media/        voice/         # viewer, annotation, dictation + TTS
    settings/                    # device, notifications, storage, about
```

Each feature owns its state (Riverpod providers) and exposes widgets; only
`protocol/`, `net/`, `auth/` and `storage/` are shared. No feature imports
another feature's internals.

## Data & latency budget

| Metric | Target | How it is met |
|---|---|---|
| Prompt visible on tap | < 100 ms | optimistic entry, no request round-trip |
| First token | p50 < 800 ms (server-bound) | socket already open, no per-turn handshake |
| Session switch | < 150 ms cached / < 800 ms network | SQLite cache + paged history |
| Text-turn overhead | < 5 % | deltas only, no polling |
| First screen | < 60 KB | 40-message page |
| Image upload | ≤ 200 KB typical | resize to 1568 px, JPEG 80 |
| Idle traffic | < 2 KB/min | keepalive only |
| APK (arm64) | < 30 MB | per-ABI splits + icon tree-shaking |

## Security

- One-time pairing codes (10 chars, single use, 5 min) and per-IP rate limiting.
- Only token **hashes** are stored on the computer (`mobile_devices.json`, 0600).
- Device tokens are revocable (`alice devices revoke`) and scoped
  (`read`, `prompt`, `approve`).
- LAN traffic is plain HTTP (the app sets `usesCleartextTraffic` for that
  reason); use Tailscale/Cloudflare for TLS outside your network. The pairing
  link carries `tls=1` when you pair through HTTPS.
- No analytics, no third-party SDKs, no data leaves your devices.

## Signing

The repo ships **no keystore**. Local builds automatically pick up
`android/key.properties` when it exists (otherwise Flutter's debug key is used,
so `flutter run --release` still works).

```bash
scripts/create_keystore.sh        # keystore + credentials under ~/.alice/mobile-signing (0600)
scripts/build_apk.sh fdroid       # release APK signed with it
```

Verify what signed an APK:

```bash
$ANDROID_SDK_ROOT/build-tools/*/apksigner verify --print-certs \
  build/app/outputs/flutter-apk/app-arm64-v8a-fdroid-release.apk
# certificate DN: CN=Alice Mobile, ...
```

CI signs releases with four repository secrets (`ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `ANDROID_STORE_PASSWORD`).
`scripts/create_keystore.sh` prints the exact `gh secret set` commands. Without
them the workflow still builds an installable, debug-signed APK.

## Development

Requirements: Flutter 3.44+, Android SDK 36, JDK 17.

```bash
flutter pub get
flutter analyze --fatal-infos
flutter test                    # 27 unit / integration / widget tests
```

### Try it without a computer

A mock gateway ships with the repo:

```bash
scripts/run_mock.sh             # dart run tool/mock_alice.dart  (0.0.0.0:9119)
flutter run --dart-define=...   # then pair with code TEST123456
```

The mock implements pairing, the JSON-RPC methods the app calls, and a scripted
turn with streaming, a tool card and an approval prompt. A headless end-to-end
check of the app's real client against it runs in CI and locally:

```bash
dart run tool/mock_alice.dart &
dart run tool/smoke_mock.dart 127.0.0.1 9119
# smoke: all checks passed   (pairing, sessions, history, projects, shells,
#                             streaming, tool, approval, completion)
```

### Tests

- `test/protocol` — JSON-RPC correlation, errors, events, closure.
- `test/features/chat_controller_test.dart` — resume/history, delta coalescing,
  tool lifecycle, approvals, clarify, optimistic send, new sessions.
- `test/integration` — a real WebSocket server + the real transport/client; real
  HTTP pairing/`me`/`revoke` against `PairingService`.
- `test/storage` — SQLite cache round-trips (FFI).
- `test/widget` — connections/pairing screens, empty states.

## Roadmap

- Push notifications while the app is closed (ntfy / UnifiedPush).
- Session media tab and file browser.
- Inline diff review with approve/revert.
- Tablet layout, iOS build.

## License

MIT — see [LICENSE](LICENSE).

## Acknowledgements

Built for [Alice Agent](../alice-agent). UI patterns inspired by the OpenCode
Mobile companion app (sessions, catch-up, tool/subagent sheets, image
annotation). Not affiliated with OpenCode.
