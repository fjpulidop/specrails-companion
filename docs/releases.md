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

The release also carries `specrails-companion-web-demo.tar.gz`: the app linked to the Desktop demo on the same page (`--channel demo`), which specrails-web pins by version and shows inside its pages.

To try a change before it ships, run the app locally (`flutter run -d chrome`, or `node scripts/build-web.mjs --channel staging` for a build that says it is not the real app).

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

Optional:

- Secret `RELEASE_PAT` (a token that can write contents and pull requests): CI also runs on the release pull request, and on the promotion one after `main` goes back into `staging`. Without it those two show no checks, and an administrator merges them.
- Secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD` and `ANDROID_KEY_ALIAS`: releases also carry a signed Android app.

## Checks

**CI passed** is the one to require. It covers the Flutter analyzer and tests (in random order, 70 % line coverage), the web build started in a real browser, the workflow files, a secret scan of the whole history and the release scripts. Pushes to `staging` and `main` also compile Android and, once the repository is public, iOS.

An emergency fix can skip `staging`: push a `hotfix/…` branch, which CI also checks, and open its pull request against `main`.
