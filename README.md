<div align="center">
  <img src="assets/icon/app_icon_rounded.png" alt="Specrails Companion icon" width="112">

  # Specrails Companion

  Your Specrails Desktop, from your phone or tablet.

  [![CI](https://github.com/fjpulidop/specrails-companion/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/fjpulidop/specrails-companion/actions/workflows/ci.yml)
  [![License: FSL-1.1-MIT](https://img.shields.io/badge/license-FSL--1.1--MIT-blue.svg)](LICENSE)

  [Open the app](https://specrails.dev/companion-app/) · [Guide](https://specrails.dev/docs/integrations-mobile-companion) · [Contributing](CONTRIBUTING.md)
</div>

Specrails Companion is the remote for [Specrails Desktop](https://github.com/fjpulidop/specrails-desktop). From it you follow and steer missions, decide what the agents ask, review deliveries, manage Specs and rails, and recover runs. The agents run on your computer; nothing runs on the phone.

## Use it

You need a recent Specrails Desktop, running.

1. On your phone, open [specrails.dev/companion-app](https://specrails.dev/companion-app/) and add it to your Home Screen.
2. On Desktop, choose **Companion** in the title bar, **Turn on** mobile access and choose **Pair web companion**.
3. In the app, choose **Connect to Desktop** and scan the QR code. The phone shows one of its own: press **Scan phone's code** on Desktop and hold the phone up to its camera.

### Without a computer at hand

If you keep projects in a profile of the cloud (Desktop's **Settings ▸ Profiles**), the phone can read them with every computer off, and ask one of your computers to do something when it is on. It is optional and it needs signing in. For now there is only room for some accounts: when yours cannot come in, the phone says why.

1. Open [companion.specrails.dev](https://companion.specrails.dev/) and, on an iPhone or iPad, add it to your Home Screen and go on from there.
2. Choose **Sign in with GitHub**. The phone shows some letters for each of your computers.
3. On one of them, go to **Settings ▸ Profiles** and let the phone in only if the letters are the same.

From a Spec, a chain or a mission you can then ask a computer to:

- launch a saved Spec or a chain, after seeing what that computer is missing;
- stop or discard a Spec, answer a change its agent proposes, deliver it, or put a chain on hold;
- write to the agent of a mission, answer its questions or interrupt it.

A computer does it only if you allow it there: **Settings ▸ Profiles ▸ Accept orders from** this phone. If it is off, what you ask waits for it for up to an hour, and you can cancel it meanwhile. **What you asked for**, in the app's settings, says how each one went.

To know when an agent needs you with the app closed, turn on **Notices** in the app's settings. Your computers send them, so one that is off, asleep or without Specrails open sends nothing. They name no project unless you want them to: a phone shows them with its screen locked. On an iPhone or iPad they need the app on the Home Screen and iOS 16.4 or later.

While a computer that accepts its orders is on, the phone also writes and edits Specs and starts missions. The menu to the left of the project says on which computer a mission begins, and in an open one a tap on its title changes its computer and its model. For what is not offered there, use the computer, or connect the phone directly to it. If a profile is not there yet, the first screen says so, and which computer's letters are left to compare. A project you reach both ways is not mixed: the app reads from the paired computer first, and **Settings ▸ Cloud** changes to the cloud's copy.

To leave, choose **Sign out** in the app's settings: everything of the cloud is erased from the phone, and your projects stay where they were. If the cloud could not be told, the phone says so, unless the app was closed before it knew: it is out all the same, but it may still appear in your account until you remove it on a computer. Removing the phone on a computer, or deleting the whole account there (**Settings ▸ Profiles**), signs it out and erases the same the next time it reaches the cloud.

Just looking? The app has a demo with sample data that needs no Desktop. The [guide](https://specrails.dev/docs/integrations-mobile-companion) covers everything else.

## How it connects

### Directly to a computer

```text
 Companion  <── encrypted WebRTC data channel, direct ──>  Specrails Desktop
     │                                                            │
     └──── connection details, for up to 60 s ──> mailbox <───────┘
                                            (specrails.dev)
```

- **Pairing** needs two QR codes: the phone scans Desktop's, then Desktop scans the phone's. Desktop then keeps the device in its list, in **Settings ▸ Mobile**, where you can limit it to some projects or revoke it (do that if you lose it). If a camera does not work, an 8-character code takes the place of both.
- **Project data** (missions, Specs, runs, code) travels directly between the phone and your Desktop. This needs no account.
- **Pairing with a code and reconnecting** use a small mailbox at specrails.dev, where both devices leave their connection details (network addresses and device identifiers).
- **Network.** Both devices must be on the same Wi-Fi or the same private network, such as Tailscale.
- **Permissions.** Every action goes through Desktop's MCP server, so Desktop's **Settings ▸ MCP** decides what the phone may do.

Only pair devices you trust: a paired device can control your Desktop within those permissions. The app keeps recent reads on the device to show them offline, and what you write until it is sent; unpairing clears both.

### Through the cloud

```text
 Specrails Desktop ── encrypted ──> cloud.specrails.dev ── encrypted ──> Companion
   (has the keys)                    (does not have them)              (has the keys)
```

- **The server cannot read your projects.** Desktop encrypts them first, with keys that only your computers and the phones you let in have.
- **What it does see:** your GitHub account name, the names and kinds of your computers and phones and when they were last seen, which one is at work, which phones have notices on and from which computers, and how many records there are, their size and when they change.
- **Directly, when it can be.** With the app open and a computer on that accepts its orders, the two find each other through the cloud and then talk over an encrypted WebRTC data channel, without it: what you ask is answered at once and you see the agent as it writes. The app says **Live now**. When their networks do not allow it, or it is cut, everything goes on through the cloud, and nothing is done twice. To find each other, both ask a public server of Cloudflare (`stun.cloudflare.com`) for the internet address they have: it sees that address, and nothing of your projects goes through it.
- **On the phone** the copy stays encrypted and is only opened in memory. What you write to your agents is kept there too, not encrypted, until it is sent. Signing out erases both.
- **Notices** do not go through that server. Each computer encrypts its own for the phone and hands it to the company that delivers it there (Apple, Google or Mozilla), which sees that they come from Specrails, the computer's internet address, when it sends, to which phone and which ones are about the same thing, but not what they say.
- **Deleting the account**, on a computer, deletes everything the server has of it, except what the privacy policy explains. Its daily copies go on having it for up to about five weeks.
- **A lost phone** that is unlocked can read, and ask the computers that accept its orders. Remove it on a computer, in **Settings ▸ Profiles**: it gets nothing more, but what it had read cannot be taken back. If you also paired it directly with a computer, that goes on until you remove it on that computer, in **Settings ▸ Mobile**.
- **You trust the page.** It is a web app: whoever serves companion.specrails.dev, or manages to change it, could read what your phone reads and ask what it can ask.

There are no analytics either way. [SECURITY.md](SECURITY.md) has the details, the limits and how to report a problem, and the [privacy policy](https://specrails.dev/privacy) what the cloud keeps of you.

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
web/cloud/      what only the app at companion.specrails.dev carries
scripts/        web packaging and release scripts
test/           tests
```

Start with [CONTRIBUTING.md](CONTRIBUTING.md). [DESIGN.md](DESIGN.md) and [PRODUCT.md](PRODUCT.md) explain how the app looks and what it is for, and [docs/releases.md](docs/releases.md) how it ships.

## License

Specrails Companion is source-available under the [Functional Source License, Version 1.1, MIT Future License](LICENSE) (FSL-1.1-MIT). You can use, modify and redistribute it for any purpose other than a competing commercial product or service, and each version becomes available under the MIT license two years after its release. Everything up to commit `232d64d` was released under the MIT license and remains available under it.

Third-party components keep their own licenses, listed in [NOTICES](NOTICES) and, in the app, under **Settings ▸ About ▸ Licenses**.
