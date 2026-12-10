# Security Policy

## Supported versions

Only the latest release gets security fixes. The web app at [specrails.dev/companion-app](https://specrails.dev/companion-app/) is always the latest.

## Report a vulnerability

**Please do not open a public issue.** Use GitHub's [private report form](https://github.com/fjpulidop/specrails-companion/security/advisories/new) and include what the problem is and its impact, how to reproduce it, and your app, Desktop and browser versions.

| Step | When |
|------|------|
| We confirm we got it | 48 hours |
| We assess how serious it is | 7 days |
| We tell you the plan to fix it | 14 days |

Please give us reasonable time to fix it before you publish it, and do not touch other people's data or services while testing. We credit you in the advisory unless you prefer not to be named.

## Scope

- **Here:** the Companion app, including the web app at specrails.dev/companion-app.
- **[specrails-desktop](https://github.com/fjpulidop/specrails-desktop/security):** the gateway the app talks to, its permissions and device approval.
- **[specrails-web](https://github.com/fjpulidop/specrails-web):** the site and the connection mailbox.

## How it is protected, and its limits

- Pairing needs a QR code in each direction and a one-time secret. Desktop gives the device a token, which it checks on every request and you can revoke.
- Traffic goes through an encrypted WebRTC data channel, directly between the two devices.
- The mailbox at specrails.dev relays connection details when the app reconnects and deletes them after 60 seconds. Reconnecting relies on that mailbox and on the device's random identifier; it does not yet verify Desktop's identity cryptographically.
- On the web, the token is in the browser's storage for the site, and offline reads are kept unencrypted there. Anyone with your unlocked device can open them.
- The web app runs code from third-party servers: Flutter's engine from Google (gstatic.com) and, to scan a QR code, a reader from unpkg.com. Neither is sent project data.
- A paired device can do what Desktop's **Settings ▸ MCP** allows. Pair only devices you trust.
