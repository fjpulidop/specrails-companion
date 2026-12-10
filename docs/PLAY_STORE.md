# Publishing SpecRails Companion to Google Play (from macOS)

Tailored checklist for this app. Verified against current (2026) Google Play
requirements. App is a LAN-only Flutter app — no cloud, no account, custom
512×512 icon, TLS + cert pinning, and a built-in **Demo** mode.

> The repo is already wired for release signing. The only secrets you create
> locally are the upload keystore and `android/key.properties` (both gitignored).

---

## 0. The gates that surprise first-timers (read this first)

| Gate | What it means for you |
|---|---|
| **Closed test before production** | Required only for **personal accounts created after 2023-11-13** (≥12 testers / ≥14 consecutive days). **This account is a pre-2023-11-13 account being reactivated → EXEMPT.** Reactivation/re-verification does not reset the creation date, so the exemption holds → you can publish straight to Production. Confirm via Account details (creation date) + Production track not gated. |
| **$25 one-time fee** | One-time, not annual. |
| **Identity verification** | Gov ID + legal address + phone (E.164, e.g. `+34…`) + email code. New personal accounts also verify a real Android device via the Play Console mobile app. Can take days; payment verification up to 5 days. |
| **Target API 36** | Flutter 3.44 already defaults to `compileSdk=36, targetSdk=36, minSdk=24` — you're compliant, nothing to change. |
| **16 KB page size** | Required since 2025-11-01 for API 35+ apps with native libs. Flutter 3.44 stable emits 16 KB-aligned binaries — compliant. |

---

## 1. Local build & signing (macOS)

Android SDK (cmdline-tools, platform 36, build-tools 36) is installed at
`/opt/homebrew/share/android-commandlinetools` and Flutter is pointed at it.

### a. Create the upload keystore (do once — back it up!)

```bash
mkdir -p ~/keystores
keytool -genkey -v -keystore ~/keystores/specrails-upload.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

- Pick a **store password** and keep it safe (password manager).
- Name/org fields can be anything.
- Key password → press Enter to reuse the store password.

> ⚠️ Back up the `.jks` + password. With Play App Signing (enabled by default for
> new apps), a lost **upload** key is recoverable via Play's reset flow, but don't
> rely on it — losing it is painful.

### b. Fill in credentials

```bash
cp android/key.properties.template android/key.properties
# edit android/key.properties → set storePassword + keyPassword
```

`android/key.properties` and `*.jks` are gitignored — never commit them.

### c. Build the app bundle

```bash
flutter clean
flutter build appbundle
```

Output: `build/app/outputs/bundle/release/app-release.aab` — this is what you
upload. (Without `key.properties`, the build falls back to debug signing so
`flutter run --release` still works; with it, the `.aab` is upload-key signed.)

---

## 2. Play Console: create the app

1. Register at <https://play.google.com/console> ($25, verify identity).
2. **Create app** → name "SpecRails Companion" (≤30 chars), app, free, declarations.
3. Enroll in **Play App Signing** (default — accept it). You keep the upload key;
   Google manages the app signing key.

---

## 3. Store listing assets

| Asset | Spec | Source |
|---|---|---|
| App icon | 512×512 32-bit PNG w/ alpha | ✅ `docs/play-store/app-icon-512.png` (rendered by `tool/brand/render.sh`) |
| Feature graphic | 1024×500 PNG/JPEG, no alpha | Create (see below) |
| Phone screenshots | ≥2, PNG/JPEG, side 320–3840 px | Capture from **Demo mode** |
| Short description | ≤80 chars | e.g. "Monitor and control your local AI dev pipeline from your phone." |
| Full description | ≤4000 chars | Adapt README "What is…" + Highlights |

**Screenshots:** run the app, tap **Demo**, screenshot the Specs board, Rails
control, Live activity, and Analytics screens. On a connected device:
`flutter run --release`, then use the device screenshot.

---

## 4. App content (policy gates)

- **Privacy policy URL** — REQUIRED even with zero data collection (the Data
  safety form won't submit without one). Easy for you: local-first, no account,
  no cloud. Host a simple page (GitHub Pages works) stating: connects only to a
  desktop on your LAN; stores a device token in the OS secure storage; no data
  leaves the device; no analytics; no third parties.
- **Data safety form** — declare **No data collected / No data shared**. Justified:
  traffic goes only to a desktop on the same LAN (on-device exception), the
  pairing secret stays in Android secure storage. ⚠️ If you ever add a crash/
  analytics SDK, this flips to "Yes."
- **Content rating (IARC)** — complete the questionnaire → "Everyone".
- **App access** — see below (the important one).

### App access — the LAN-reviewer mitigation (your #1 rejection risk)

A reviewer has no SpecRails Desktop on their network, so they can't pair. **Do
NOT** select "All functionality available without restrictions." Instead add an
instruction set:

> This app is a LAN controller for SpecRails Desktop and requires a paired
> desktop on the same local network — there is no cloud server. To review the
> full interface without a desktop, tap **Demo** on the welcome screen: it loads
> realistic sample projects, specs, rails, jobs, and analytics (read-only). No
> credentials are needed.

Optionally attach a short screencast (YouTube/Drive) of the real pair-and-control
flow. The built-in Demo mode is what satisfies the minimum-functionality check.

---

## 5. Release path

**This account (reactivated pre-2023-11-13 personal) → straight to Production:**
1. Finish reactivation + identity verification (separate, mandatory step).
2. Confirm exemption: Account details shows a pre-2023-11-13 creation date AND
   **Test and release → Production** has no "complete closed testing" banner.
3. **Production → create release** → upload `app-release.aab` → complete the
   listing/policy gates (sections 3–4) → roll out.

> A demo closed/internal test is still nice-to-have for catching crashes before
> going public, but it is NOT a gate for this account.

**For reference — if it turned out to be a NEW post-2023-11-13 personal account:**
1. **Testing → Closed testing** → upload `.aab` → add ≥12 testers (opt-in + install).
2. Keep them opted-in **14 consecutive days** → **Production → request access** →
   questionnaire → submit.

Each new upload needs a higher `versionCode`. Bump `pubspec.yaml` `version`
(e.g. `1.0.0+2` → `1.0.1+3`) before rebuilding.

---

## Uncertain / verify at submission time
- Tester count **12** is current (was 20 before 2024-12); high confidence.
- API 36 deadline date for 2026 not yet officially posted, but targeting 36 (the
  Flutter default) covers you regardless.
