<div align="center">
  <img src="assets/icon/app_icon_rounded.png" alt="Specrails Companion icon" width="112">

  # Specrails Companion

  Your Specrails Desktop, from your phone or tablet.

  [![CI](https://github.com/fjpulidop/specrails-companion/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/fjpulidop/specrails-companion/actions/workflows/ci.yml)
  [![License: FSL-1.1-MIT](https://img.shields.io/badge/license-FSL--1.1--MIT-blue.svg)](LICENSE)

  [Open the app](https://specrails.dev/companion-app/) · [Guide](https://specrails.dev/docs/integrations-mobile-companion) · [Contributing](CONTRIBUTING.md)
</div>

Specrails Companion is the remote for [Specrails Desktop](https://github.com/fjpulidop/specrails-desktop). From it you follow and steer missions, decide what the agents ask, review deliveries, manage specs and rails, and recover runs. The agents run on your computer; nothing runs on the phone.

## Use it

You need a recent Specrails Desktop, running.

1. On your phone, open [specrails.dev/companion-app](https://specrails.dev/companion-app/) and add it to your Home Screen.
2. On Desktop, choose **Companion** in the title bar, **Turn on** mobile access and choose **Pair web companion**.
3. In the app, choose **Connect to Desktop** and scan the QR code. The phone shows one of its own: press **Scan phone's code** on Desktop and hold the phone up to its camera.

Just looking? The app has a demo with sample data that needs no Desktop. The [guide](https://specrails.dev/docs/integrations-mobile-companion) covers everything else.

## How it connects

```text
 Companion  <── encrypted WebRTC data channel, direct ──>  Specrails Desktop
     │                                                            │
     └──── connection details, for up to 60 s ──> mailbox <───────┘
                                            (specrails.dev)
```

- **Pairing** needs two QR codes: the phone scans Desktop's, then Desktop scans the phone's. Desktop then keeps the device in its list, where you can limit it to some projects or revoke it.
- **Project data** (missions, specs, runs, code) travels directly between the phone and your Desktop. There is no Companion account and no analytics.
- **Reconnecting** uses a small mailbox at specrails.dev, where both devices leave their connection details (network addresses and device identifiers).
- **Network.** Both devices must be on the same Wi-Fi or the same private network, such as Tailscale.
- **Permissions.** Every action goes through Desktop's MCP server, so Desktop's **Settings ▸ MCP** decides what the phone may do.

Only pair devices you trust: a paired device can control your Desktop within those permissions. The app keeps recent reads on the device to show them offline; unpairing clears them. See [SECURITY.md](SECURITY.md) to report a problem.

## Develop it

It is a [Flutter](https://docs.flutter.dev/get-started/install) app: one codebase for the web (what is released today), iOS and Android.

```bash
git clone https://github.com/fjpulidop/specrails-companion.git
cd specrails-companion
flutter pub get
flutter run -d chrome
```

```text
lib/core/       theme, languages, platform and signaling helpers
lib/data/       connection to Desktop, models and repositories
lib/features/   the screens
lib/widgets/    shared UI pieces
scripts/        web packaging and release scripts
test/           tests
```

Start with [CONTRIBUTING.md](CONTRIBUTING.md). [DESIGN.md](DESIGN.md) and [PRODUCT.md](PRODUCT.md) explain how the app looks and what it is for, and [docs/releases.md](docs/releases.md) how it ships.

## License

Specrails Companion is source-available under the [Functional Source License, Version 1.1, MIT Future License](LICENSE) (FSL-1.1-MIT). You can use, modify and redistribute it for any purpose other than a competing commercial product or service, and each version becomes available under the MIT license two years after its release. Versions up to and including 1.0.1 were released under the MIT license and remain available under it.

Third-party components keep their own licenses, listed in [NOTICES](NOTICES) and, in the app, under **Settings ▸ About ▸ Licenses**.
