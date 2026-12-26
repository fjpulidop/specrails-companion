# How Companion ships

```text
your branch ──PR──> staging ──PR (opened for you)──> main ──release PR (opened for you)──> specrails.dev/companion-app
```

| You do | What happens by itself |
|---|---|
| **Squash and merge** a pull request into `staging` | CI runs. The **chore: promote staging to main** pull request is opened or refreshed |
| Merge that pull request (**merge commit**, not squash) | CI reuses the green result. The **chore(main): release X.Y.Z** pull request is opened or refreshed, with the changelog |
| Merge the release pull request | The version is tagged, the web app built, attached to the GitHub release and published to specrails.dev. `main` goes back into `staging` |

specrails-web takes no part: Companion uploads its own folder, and the website's deploy leaves that folder alone.

The release also carries `specrails-companion-web-demo.tar.gz`: the app linked to the Desktop demo on the same page (`--channel demo`), which specrails-web shows inside its pages; each time the site is built it takes the latest one.

To try a change before it ships, run the app locally (`flutter run -d chrome`, or `node scripts/build-web.mjs --channel staging` for a build that says it is not the real app).

## The app of the cloud

`https://companion.specrails.dev/` is another build of the same version (`--channel cloud`), in an address of its own because that page has the keys of the person's projects. A release carries it as `specrails-companion-cloud.tar.gz` once its script is in the repository ([web/cloud/README.md](../web/cloud/README.md)); until then the release says that it has none, and the app does not offer to sign in to the cloud.

*Publish cloud app* puts it there, and does nothing until its secrets exist. It only takes a file that this repository's Release workflow built on `main`, never a trial one; every connection checks the certificate; and at the end it compares what is live with what was uploaded: every script, every header, and that http goes to https. To publish again or go back, run it by hand like the other one: a release from before the notices goes back with their worker, which the phones that turned them on still ask for. It takes it from `main`, so `web/cloud/notices-worker.js` stays there even if the notices are ever taken out; without it, going back is not stopped, it only warns.

The first time, in this order: the server of the cloud with phones, then this address, then the release whose app at specrails.dev/companion-app points to it. If one release does both, look at this address before telling anybody.

## Publish again, or go back

Run **Actions ▸ Publish web app** on `main` with the version's tag. An older tag is the rollback; the first release has none, so revert the change and release again. A hand run uploads every file again, so it also repairs an interrupted upload. **dry_run** only lists what would change.

Publishing checks that the FTP folder is the one specrails.dev serves before it uploads, and that the live app is the release after.

The host sometimes does not answer GitHub's machines, or cuts the upload. *Deploy retry* then publishes again from another machine, up to three times. Any other failure, a wrong password included, is left for a person.

## One-time setup

1. **Settings ▸ Actions ▸ General ▸ Workflow permissions:** allow GitHub Actions to create pull requests.
2. **Secrets** `FTP_SERVER`, `FTP_USERNAME`, `FTP_PASSWORD`: the Hostinger FTP account, ideally one limited to `companion-app/`. For a limited account also add the variable `FTP_SERVER_DIR` = `./`.
3. Once the repository is public:
   - **Settings ▸ Environments ▸ production:** allow only `main`, and move the FTP secrets there.
   - **Settings ▸ Rules:** on `main`, require a pull request and **CI passed**, and let administrators bypass (see `RELEASE_PAT` below). On `staging`, only block deletion and force pushes: `main` is merged back into it automatically, and a personal repository cannot exempt GitHub Actions from a rule.
   - **Settings ▸ Advanced Security:** turn on private vulnerability reporting (SECURITY.md sends people there).

For the app of the cloud:

1. **At the host:** create the site companion.specrails.dev with its certificate and turn on **Force HTTPS**. Create an FTP account limited to its folder and used for nothing else: not the one of specrails.dev, and never one that reaches the cloud's server.
2. **Environment `cloud-app`:** allow only `main`, ask for a person's approval, and put there the secrets `CLOUD_APP_FTP_SERVER`, `CLOUD_APP_FTP_USERNAME` and `CLOUD_APP_FTP_PASSWORD`. The server is the name its certificate has, not a number or the site's own name: a certificate of another name stops the upload, and that is never to be turned off. If the account does not log in to the site's folder, add the variable `CLOUD_APP_FTP_SERVER_DIR`, ending in `/`.
3. **Actions ▸ Publish cloud app** with **dry_run** says whether the folder is the right one.

Optional:

- Secret `RELEASE_PAT` (a token that can write contents and pull requests): CI also runs on the release pull request, and on the promotion one after `main` goes back into `staging`. Without it those two show no checks, and an administrator merges them.
- Secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD` and `ANDROID_KEY_ALIAS`: releases also carry a signed Android app.

## Checks

**CI passed** is the one to require. It covers the Flutter analyzer and tests (in random order, 70 % line coverage), the web builds started in a real browser (the one of the cloud with its real headers, in English and in Chinese), the workflow files, a secret scan of the whole history and the release scripts. Pushes to `staging` and `main` also compile Android and, once the repository is public, iOS.

An emergency fix can skip `staging`: push a `hotfix/…` branch, which CI also checks, and open its pull request against `main`.
