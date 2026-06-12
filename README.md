<div align="center">
  <img src="assets/icon/specrails.png" alt="SpecRails Companion icon" width="128">

  # SpecRails Companion

  **Your local AI development pipeline, in your pocket.**

  Monitor projects, manage specs, control rails, and follow live activity from
  your phone. SpecRails Companion connects directly to SpecRails Desktop over
  your local network. No cloud relay. No account required.

  [![Flutter](https://img.shields.io/badge/Flutter-iOS%20%7C%20Android-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
  [![Local-first](https://img.shields.io/badge/architecture-local--first-7C3AED)](#privacy-and-security)
  [![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

  [Get started](#getting-started) · [Explore the demo](#explore-without-a-desktop) · [Development](#development)
</div>

---

## What is SpecRails Companion?

SpecRails Companion is the mobile control surface for
[SpecRails Desktop](https://github.com/fjpulidop/specrails-desktop). It gives you a
clear, live view of the AI coding pipelines running on your computer, without
sending project data through a third-party service.

Use it to check progress away from your desk, act on the queue, and keep an eye
on spending and job outcomes while SpecRails Desktop continues doing the work.

> [!IMPORTANT]
> SpecRails Companion does not run AI agents on your phone. A paired SpecRails
> Desktop instance must be running and reachable on the same local network.

## Highlights

| Capability | What you can do |
|---|---|
| **Specs board** | Browse specs, inspect details, create specs, and update ticket status |
| **Rails control** | Launch and stop rails, pause or resume the queue, and cancel jobs |
| **Live activity** | Follow job logs and project changes through real-time WebSocket updates |
| **Analytics** | Review pipeline activity and spending at a glance |
| **Local alerts** | Receive job outcome notifications while the app is active |
| **Built-in demo** | Explore the complete interface with sample data before pairing |

## Privacy and security

SpecRails Companion is local-first by design:

- Your phone connects directly to SpecRails Desktop over your LAN.
- Pairing starts from a short-lived QR code and requires desktop approval.
- Traffic is encrypted with TLS and protected by certificate pinning.
- The device token is stored using the platform's secure storage.
- There is no SpecRails cloud relay and no Companion account.
- Unpairing removes the saved connection from the device.

The phone and desktop must be on a network where they can reach each other.
Guest Wi-Fi networks and client-isolation settings may block local connections.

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
realistic sample projects, specs, rails, jobs, and analytics.

Demo mode is read-only. Actions that would change a real project are disabled.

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
