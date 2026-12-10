# Specrails — Play Console submission checklist

Everything below is generated/ready in this repo. This is the click-path + the
paste-ready values for <https://play.google.com/console>.

> Account note: reactivated pre-2023-11-13 personal account → exempt from the
> closed-testing-before-production gate. Confirm in Account details, then you can
> publish straight to **Production**. (See `docs/PLAY_STORE.md` §0/§5.)

## Assets in this folder
| What | File | Where it goes |
|---|---|---|
| Signed bundle | `build/app/outputs/bundle/release/app-release.aab` | Production → create release → upload |
| App icon (512×512) | `docs/play-store/app-icon-512.png` | Store listing → App icon |
| Feature graphic (1024×500) | `docs/play-store/feature-graphic.png` (or `.jpg`) | Store listing → Feature graphic |
| Phone screenshots | `docs/play-store/screenshots/*.png` | Store listing → Phone screenshots (≥2) |
| Listing copy | `docs/play-store/listing.md` | Store listing → title / short / full |
| Privacy policy | `docs/play-store/privacy.html` → host at **https://specrails.dev/privacy** | App content → Privacy policy |
| Policy answers | `docs/play-store/policy.md` | App access / Data safety / Content rating |

## 1. Create app
- **App name:** `Specrails`
- App / Free / accept declarations.
- Enroll in **Play App Signing** (default — accept). You keep the upload key
  (`~/keystores/specrails-upload.jks`); Google manages the app signing key.

## 2. Store listing (Grow → Store presence → Main store listing)
- **App name:** `Specrails`
- **Short description / Full description:** paste from `listing.md`.
- **App icon:** `docs/play-store/app-icon-512.png`
- **Feature graphic:** `docs/play-store/feature-graphic.png`
- **Phone screenshots:** upload from `docs/play-store/screenshots/` (≥2; we capture up to 7).

## 3. App content (Policy → App content)
- **Privacy policy URL:** `https://specrails.dev/privacy` (deploy `privacy.html` there first).
- **Data safety:** No data collected / No data shared — see `policy.md` for the
  exact justification to mirror in the form.
- **Content rating (IARC):** answer per `policy.md` → expected **Everyone**.
- **App access:** do NOT pick "all functionality available"; paste the reviewer
  instructions from `policy.md` (points the reviewer to Demo mode).
- Ads: **No ads.** Target audience: 18+ (developer tool) or as you prefer.

## 4. Release (Test and release → Production → Create new release)
- Upload `app-release.aab` (versionCode 2, versionName 1.0.0).
- Release name: `1.0.0 (2)`. Release notes: short first-release blurb.
- Review → start rollout to Production.

## Next upload
Bump `pubspec.yaml` `version:` (e.g. `1.0.0+2` → `1.0.1+3`) before
`flutter build appbundle` — each upload needs a higher versionCode.
