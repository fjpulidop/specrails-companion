# Contributing to Specrails Companion

Thank you for helping. This page covers setup, checks and how a change reaches people.

## Set up

- [Flutter](https://docs.flutter.dev/get-started/install) 3.44.1, the version CI uses ([`.github/actions/flutter/action.yml`](.github/actions/flutter/action.yml)).
- Node.js 22, only for the scripts in `scripts/`.
- Xcode or Android Studio, only for the native apps.

```bash
flutter pub get
flutter run -d chrome
```

Without a Desktop, use the demo on the welcome screen.

## Check your change

```bash
flutter analyze
flutter test
flutter test --platform chrome test/cursor_web_test.dart
node --test scripts/*.test.mjs
```

CI also builds the web app, starts it in a browser, scans for secrets and requires 70 % line coverage. To try exactly what is published:

```bash
node scripts/build-web.mjs
node scripts/smoke-web.mjs
```

The app at companion.specrails.dev is another build, with files of its own: [web/cloud/README.md](web/cloud/README.md) says how to try it.

## Conventions

- **Languages.** Every text people read is in all eight languages (`lib/core/translations.dart`). A test fails when a text there lacks a language; it cannot see one you forgot to add.
- **What the phone can do** goes through Desktop's MCP server (`POST /v1/mcp/:tool`), so the phone, Desktop and other clients share the same rules. The cloud answers the same calls from its copy and says which ones it can: screens show what it offers (`offersProvider`), with no list of their own. What it lets a phone ask of a computer comes apart, thing by thing (`lib/data/cloud/cloud_orders.dart`), and each button is there only while it is offered. A new action starts in [specrails-desktop](https://github.com/fjpulidop/specrails-desktop).
- **Design** follows each system's own conventions; [DESIGN.md](DESIGN.md) has the rules and `lib/widgets/adaptive.dart` the shared pieces.
- **Formatting.** Keep the style of the file you edit; do not reformat whole files.

## Send it

1. Fork the repository and branch from `staging`.
2. Keep the pull request to one concern, with tests for behavior changes and a screenshot for visual ones.
3. Title it as a [Conventional Commit](https://www.conventionalcommits.org/). It is squashed into one commit, which decides the next version and writes the changelog (`feat:` is a minor version, `fix:` a patch, `feat!:` a major one).
4. Open the pull request against **`staging`**. **CI passed** must be green.

`staging` is tried on its own app before it goes to `main`, and a release publishes `main`: see [docs/releases.md](docs/releases.md).

## Report a problem

Use [GitHub Issues](https://github.com/fjpulidop/specrails-companion/issues), with your device, browser, Specrails Desktop version and the steps. Security problems go through [SECURITY.md](SECURITY.md) instead.

## Code of Conduct

By participating you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

By contributing, you agree that your contributions will be licensed under the project's [Functional Source License (FSL-1.1-MIT)](LICENSE).
