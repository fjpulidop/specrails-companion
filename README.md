<div align="center">
  <img src="assets/icon/app_icon_rounded.png" alt="Specrails Companion icon" width="128">

  # SpecRails Companion

  **Your missions, within reach.**

  Follow missions, steer ongoing work, manage specs and inspect live apps from
  your phone or tablet. Pair with SpecRails Desktop over an encrypted WebRTC
  connection. No Companion account required.

  [![Flutter](https://img.shields.io/badge/Flutter-iOS%20%7C%20Android-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
  [![Local-first](https://img.shields.io/badge/architecture-local--first-7C3AED)](#privacy-and-security)
  [![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

  [Get started](#getting-started) · [Explore the demo](#explore-without-a-desktop) · [Development](#development)
</div>

---

## What is SpecRails Companion?

SpecRails Companion is the mobile control surface for
[SpecRails Desktop](https://github.com/fjpulidop/specrails-desktop). It gives you a
clear, live view of the missions and implementation pipelines running on your
computer. Desktop owns execution; Companion provides an approved control surface.

Use it to check progress away from your desk, act on the queue, and keep an eye
on spending and job outcomes while SpecRails Desktop continues doing the work.

> [!IMPORTANT]
> SpecRails Companion does not run AI agents on your phone. A paired SpecRails
> Desktop instance must be running and reachable. Network restrictions can
> prevent the WebRTC peers from connecting.

Missions is the default workspace. Switch to **Board** for the Specs/Rails interface, or **Analytics** for spending. The web app works on phones, tablets and desktop browsers at [specrails.dev/companion-app/](https://specrails.dev/companion-app/).

## Highlights

| Capability | What you can do |
|---|---|
| **Appearance** | Light, dark and system themes aligned with specrails.dev, with a saved preference |
| **Inbox** | See what needs you across projects (agent questions, reviews, failed or paused runs) and decide from the phone: Answer, Resume (with the run-cap Continue / Raise choice), Retry, and review a delivery to merge, publish, request changes or discard. Snooze is local; a badge counts what waits |
| **Missions** | Create a mission, follow its conversation, send or queue messages (also offline), steer current work and stop a turn. See what the agent is doing, its plan and its sub-agents, and decide every card where it appears |
| **Repositories & apps** | Read shared-project repository context, delivery summaries, process history and bounded logs |
| **Specs board** | Browse specs, inspect details, create specs, and update ticket status. Specs a Desktop Flow session is building interactively show a read-only «In Flow» label (or «In Flow · paused») |
| **Rails control** | Launch and stop rails, pause or resume the queue, and cancel jobs |
| **Live activity** | Follow job logs and project changes through encrypted live events |
| **Analytics** | Review pipeline activity and spending at a glance |
| **Local alerts** | Receive job outcome notifications while the app is active; a new Inbox row notifies and a tap opens the Inbox on that row |
| **Built-in demo** | Explore the complete interface with sample data before pairing |

## Privacy and security

The phone communicates with the approved Desktop through an encrypted WebRTC data channel. A short-lived signaling mailbox exchanges connection information; it does not proxy mission RPCs or transcripts. Whether the peers can connect depends on the network and its ICE/firewall restrictions.

- Pairing starts from a short-lived QR/code and requires Desktop approval.
- Desktop validates the device bearer token and current project grants on RPCs and events.
- Device credentials use the platform secure storage (Keychain/Keystore on native platforms; the storage plugin's WebCrypto-backed storage on web).
- Specs/Rails reads may be cached in local browser/native preferences for offline browsing. Unpairing, changing Desktop identity or a permission denial clears these cached reads.
- Mission transcripts use live snapshots and are not added to that persistent read cache. In-memory mission state is cleared on revocation or a Desktop change.
- **Mission access requires an all-projects device grant.** A mission's pinned project is context, not a security sandbox: its agent can work across projects. Devices restricted to selected projects retain their permitted Specs and Rails, but cannot read or control missions.

Only pair devices you trust. Mission text and process logs can contain project information. The gateway drops known credential/path metadata and raw provider tool payloads; it cannot guarantee that arbitrary prose or application output contains no sensitive content.

## Getting started

### What you need

- SpecRails Desktop with **Mobile companion** enabled
- An iPhone or Android device on the same local network as the desktop
- SpecRails Companion installed or running from source

### Pair your device

1. Open **SpecRails Desktop**.
2. Go to **Settings → Mobile companion → Pair device**.
3. Open SpecRails Companion and select **Pairing**.
4. Scan the QR code shown on the desktop.
5. Approve the device in SpecRails Desktop.

Once paired, the app securely remembers the connection and opens directly into
your project overview on future launches.

> [!TIP]
> If camera scanning is unavailable, select **Enter code manually** and paste
> the pairing link or JSON payload.

## Explore without a desktop

Select **Demo** on the welcome screen to explore SpecRails Companion with
realistic sample missions, multi-repository context, process output, specs, rails, jobs, and analytics.

Demo mode is read-only. Actions that would change a real project are disabled.

See [Mission control](docs/missions.md) for capabilities, compatibility and the current mobile boundaries.

## Development

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install)
- Dart `3.12.1` or newer
- Xcode for iOS development or Android Studio for Android development

### Run locally

```bash
git clone https://github.com/fjpulidop/specrails-companion.git
cd specrails-companion
flutter pub get
flutter run
```

On macOS and other non-mobile targets, the app supports manual pairing-code
entry for development, but QR scanning is available only on iOS and Android.

### Quality checks

```bash
flutter analyze
flutter test
```

For the latest platform verification notes and end-to-end pairing coverage, see
[STATUS.md](STATUS.md).

## How it works

```text
+---------------------+      pinned TLS + WebSocket      +---------------------+
| SpecRails Companion | <------------------------------> |  SpecRails Desktop  |
|    iOS / Android    |          local network           |    Mobile Gateway   |
+---------------------+                                  +---------------------+
```

The QR payload gives the app the local gateway address, a one-time pairing
secret, and the expected certificate fingerprint. After approval, Companion
receives a device token and uses the gateway's allow-listed API plus a live
WebSocket connection.

## Project structure

```text
lib/
|-- core/       # Theme, QR parsing, pinned HTTP, notifications
|-- data/       # Models, repositories, pairing, connection state
|-- features/   # Pairing, projects, specs, rails, analytics, settings
`-- widgets/    # Shared UI components

tool/           # End-to-end pairing utilities
test/           # Automated tests
```

## Current limitations

- Live updates and alerts require the app to remain open; iOS pauses local
  network connections in the background.
- The desktop and mobile device must be able to communicate over the same LAN.
- Android builds require a locally configured Android SDK.

## Contributing

Issues and focused pull requests are welcome. Before submitting a change:

1. Keep the companion local-first and avoid introducing cloud dependencies.
2. Run `flutter analyze` and `flutter test`.
3. Include tests for behavior changes where practical.

## License

SpecRails Companion is available under the [MIT License](LICENSE).
