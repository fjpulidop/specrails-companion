# SpecRails Companion — build status

Mobile companion app for Specrails Desktop. 100% local (no cloud/relay): pairs
directly with the desktop's Mobile Gateway over the LAN via QR + pinned TLS.

## What works (verified 2026-06-10)

- `flutter analyze` → **No issues found**
- `flutter test` → unit tests pass (QR payload parsing)
- `flutter build macos --debug` → **builds** (full app + all native plugins)
- `flutter build ios --simulator` → **Xcode compile succeeds** (pods + Dart→iOS);
  only the final step is blocked on the iOS runtime registration (see below)
- **End-to-end** against the real Node Mobile Gateway (isolated test desktop):
  - pinned TLS handshake (cert sha256 pin from the QR)
  - `/pair/claim` → desktop approve → device token issued once
  - `GET /v1/projects` → 200 through the gateway allow-list
  - wrong fingerprint → rejected by the pin
  (script: `tool/e2e_pair.dart`, orchestrated against `server/mobile/*`)

## Architecture

- `lib/core/` — theme, QR parse, pinned HTTP client (cert pinning), secure-storage
  connection model, local notifications.
- `lib/data/` — DTOs, repository (gateway `/v1`), `ConnectionManager` (`/mws` WS
  with reconnect + subscribe), pairing service, Riverpod providers.
- `lib/features/` — pairing, home (cross-project glance), project shell
  (Board / Jobs / Analytics, live WS refresh), board (+ Add Spec, ticket actions),
  jobs (queue pause/resume, rails launch/stop), job detail (live log tail, cancel),
  analytics glance, settings (unpair).

## Running on iOS (one-time host setup needed)

The Mac has the iOS 26.4 SDK + simulator runtime downloaded, but CoreSimulator
hasn't registered the runtime yet. That registration needs a password (sudo),
so run these once in a terminal:

```bash
sudo xcodebuild -runFirstLaunch          # registers the simulator runtime
open -a Simulator                         # boots a default iPhone
cd ~/repos/specrails-companion
flutter run -d <booted-simulator-udid>    # build + launch
```

Then in Specrails Desktop: Settings → Mobile companion → Pair device → scan the QR.
(The desktop pairing UI is the remaining desktop-side piece — the server API at
`/api/mobile/*` is complete and tested; the React panel is pending.)

## Android

Code is identical, but the Android SDK isn't installed on this machine. After
`flutter doctor --android-licenses` + an emulator, `flutter run -d <emulator>`.

## Contract

DTOs mirror the gateway contract; regenerate the schema from the desktop repo with
`node scripts/generate-mobile-types.mjs` then quicktype (see that script's header).
