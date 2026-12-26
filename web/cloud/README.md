# The files of the cloud's own address

`https://companion.specrails.dev/` is the only place where Companion signs in to the cloud (`--channel cloud` of [`scripts/build-web.mjs`](../../scripts/build-web.mjs)). That page holds the keys, so nothing in it comes from another site. Every other build leaves this folder out.

| File | What it is |
|---|---|
| `address.js` | The first script of the page: takes out of the address and the history the answer of a sign-in, and what a notice opens |
| `notices-worker.js` | Shows the notices and opens the page where a tapped one says. Written by hand. It is packaged at the root of the address, because a worker only answers for its own folder |
| `companion-cloud.js` | Signs in, keeps the keys and opens the records. Built from Specrails Desktop |
| `companion-cloud.json` | `{ contract, desktopCommit, sha256 }` of that script |
| `libraries.json` | Source, licence, size and SHA-256 of the QR reader and of every font Flutter may ask for |

Without `companion-cloud.js`, `companion-cloud.json` and `libraries.json` the build of this channel stops and says what is missing. The other channels do not need them.

## Bring a new script

In Desktop, `npm run build:companion-cloud -- <folder>` leaves the script there with its description. Then, here:

```bash
node scripts/cloud-files.mjs script <folder>/companion-cloud.js
```

Commit both files. Never edit the script by hand: the tests and the build compare its hash. A new `contract` needs a change of the app too (`lib/data/cloud/cloud_host_web.dart`). What a script had not always done is looked for before it is used: without `letters`, for one, the letters of a computer that was compared cannot be read again.

## Bring the libraries

```bash
node scripts/cloud-files.mjs libraries            # downloads them and writes libraries.json
node scripts/cloud-files.mjs libraries --locked   # takes only what libraries.json already names
```

The list comes from the pinned Flutter and QR reader, so run the first one after updating either, look at what changed and commit `libraries.json`. The files themselves, more than seven hundred, go to `build/cloud-libraries/` and are not committed. CI uses `--locked`: a file that is no longer the one of the list stops the build.

`node scripts/cloud-files.mjs check` says what is missing.

## The notices

The script subscribes the browser, and the computers send. The app only draws them, turns them on, and opens what is tapped. What it may open is one closed list of forms, the same in the worker, in the app (`lib/core/notice_address.dart`) and in Desktop; `test/cloud/notice-addresses.json` has the good and the bad ones for all of them, and is a copy of Desktop's. Anything else opens nothing.

What they say is also in the app, for whoever has none or only sees the app come to the front: the script gives in `news` what waits and what happened in the last day, by the same rule, and the app tells it with `seen` what the person has had in front. With a script that has no `news`, the app says what it can by its list of what waits.

The worker carries the icon inside, because the browser waits for it before it shows anything. It is `web/icons/Icon-192.png`, and its test says so if one of the two changes.

They are written in the language of the app, which tells it to the script when it opens it, and again with `speak` when the person changes it. A script without `speak` goes on in the one it was opened with.

Once published, the worker is served for ever: the phones that have it go on asking for it. So a release from before it goes back with it (`publish-cloud.yml`).

## Try it without them

`test/cloud/trial-files.mjs` makes stand-ins for the script and the libraries:

```bash
node test/cloud/trial-files.mjs build/trial --font <a font of the system that has Chinese and Japanese>
node scripts/build-web.mjs --channel cloud --trial-files build/trial --out build/companion-cloud
node scripts/smoke-web.mjs build/companion-cloud
```

Without `--font` the app can be used, with boxes for those letters, but the smoke test does not end: in Chinese and Japanese the app goes on asking for fonts that are not there.

In a trial, what is asked of a computer goes through its whole life in a few seconds. From the browser's console, `specrailsTrialOrders({ state: 'refused', code: 'commands' })` chooses how the next ones end, `specrailsTrialOrders(null, { state: 'unknown' })` where they stay, and `sessionStorage.setItem('trial-orders', 'no')` with a reload shows a cloud that carries none.

`sessionStorage.setItem('trial-told', 'no')` makes signing out end, a few seconds later, with a cloud that could not be told of it.

`specrailsTrial('removed')` leaves the phone out of the cloud, as when it is removed or its account deleted; `'full'` and `'blocked'` are the other reasons for not coming in.

For the notices, `specrailsTrialNotices({ can: 'blocked' })` puts any part of `notices` of `test/cloud/fixture.json`, and `sessionStorage.setItem('trial-notices', 'null')` with a reload shows a cloud that says nothing of them. A trial sends none, but once they are on, Chrome's developer tools can (Application ▸ Service workers ▸ Push), with `{"web_push":8030,"notification":{"title":"…","body":"…","lang":"en","tag":"t","navigate":"/#open=inbox"}}`. `#open=` after the address opens what a tapped one would.

`specrailsTrialNews('ready', 'answers')` makes the things of those kinds in `news` of the same file happen now, and `sessionStorage.setItem('trial-news', 'null')` with a reload shows a script that says nothing of them.

`build-info.json` says that it is a trial, and a trial is never published.

## Licences

`companion-cloud.js` is part of Specrails Desktop, under the same licence and licensor as this app ([LICENSE](../../LICENSE)). The QR reader and Roboto are under Apache-2.0, and the Noto fonts under the SIL Open Font License 1.1; both texts are in [NOTICES](../../NOTICES), which every build carries.
