# Security Policy

## Supported versions

Only the latest release gets security fixes. The web app at [specrails.dev/companion-app](https://specrails.dev/companion-app/) is always the latest, and so is the one at [companion.specrails.dev](https://companion.specrails.dev/).

## Report a vulnerability

**Please do not open a public issue.** Use GitHub's [private report form](https://github.com/fjpulidop/specrails-companion/security/advisories/new) and include what the problem is and its impact, how to reproduce it, and your app, Desktop and browser versions.

| Step | When |
|------|------|
| We confirm we got it | 48 hours |
| We assess how serious it is | 7 days |
| We tell you the plan to fix it | 14 days |

Please give us reasonable time to fix it before you publish it, and do not touch other people's data or services while testing. We credit you in the advisory unless you prefer not to be named.

## Scope

- **Here:** the Companion app, including the web apps at specrails.dev/companion-app and companion.specrails.dev.
- **[specrails-desktop](https://github.com/fjpulidop/specrails-desktop/security):** the gateway the app talks to, its permissions and device approval, and the encryption of the cloud (`companion-cloud.js` is built there).
- **[specrails-web](https://github.com/fjpulidop/specrails-web):** the site and the connection mailbox.

## How it is protected, and its limits

### Connected directly to a computer

- Pairing needs a QR code in each direction and a one-time secret. Desktop gives the device a token, which it checks on every request and you can revoke.
- Traffic goes through an encrypted WebRTC data channel, directly between the two devices.
- The mailbox at specrails.dev relays connection details when the app reconnects and deletes them after 60 seconds. Reconnecting relies on that mailbox and on the device's random identifier; it does not yet verify Desktop's identity cryptographically.
- On the web, the token is in the browser's storage for the site, and offline reads are kept unencrypted there. Anyone with your unlocked device can open them.
- The web app at specrails.dev/companion-app runs code from third-party servers: Flutter's engine from Google (gstatic.com) and, to scan a QR code, a reader from unpkg.com. Neither is sent project data.
- A paired device can do what Desktop's **Settings ▸ MCP** allows. Pair only devices you trust.

### Through the cloud

Optional: nothing goes to the cloud unless you put a project in one of its profiles and sign in.

**What the server can and cannot see.** Desktop encrypts everything before it leaves the computer. The server has no key, and it sees:

- your GitHub account's number and name (the sign-in asks for no access to your repositories);
- the names and kinds of your computers and phones, and when each was last seen;
- which computer is at work, on something it cannot name;
- how many records there are, their size, when they change and who changed them.

It does not see the names of your projects, your Specs, your missions or anything written in them. It could hide a change or delay it; it cannot make one up.

**Letting a phone in.** A phone that signs in reads nothing until you let it in on a computer, after comparing the letters both show. Different letters mean that somebody is in the middle, or that one of the two needs updating: do not let it in. Signing in to your GitHub account is not enough to read anything.

**On the phone.** Its private key is made in the browser, which does not hand it out. The copy is stored as it came, encrypted, and what is opened stays in memory. Signing out, or being removed, erases both.

**A stolen phone** that is unlocked can open the app and read every project of every profile. Remove it on a computer, in **Settings ▸ Profiles**: it receives nothing more, and what is written after that uses a new key. What it had already read stays with whoever has it.

**You trust whoever serves the page.** companion.specrails.dev is a web app: whoever controls it, or manages to change what it sends, could use the keys of the phones that open it. This is the weakest point of reading through the cloud, and why that address is kept apart:

- everything it runs comes from its own address, and its Content Security Policy lets it talk only to the cloud and to the mailbox of the direct connection;
- the script that has the keys is in this repository with its hash and the Desktop commit it comes from;
- it has an FTP account of its own. Publishing checks the server's certificate, that the release was built and signed by this repository's workflow, and that what is live is what was uploaded.

If that page were ever changed by somebody else, treat every phone that opened it as stolen.
