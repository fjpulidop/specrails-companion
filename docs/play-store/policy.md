# Play Console policy answers — Specrails

## App access (reviewer instructions)
All of Specrails is reachable by a reviewer with NO sign-in, NO account, and NO special credentials.

WHY NORMAL OPERATION NEEDS A DESKTOP (not relevant to reviewing the app, explained for context):
Specrails is a local-network companion for "Specrails Desktop" software that the user runs on their own computer. The phone connects DIRECTLY to that desktop over the same local Wi-Fi (LAN) — there is no Specrails cloud, no relay server, and no login. Without the user's own desktop running on the same LAN, the app cannot control real projects. Because a reviewer does not have that desktop, we provide a full built-in Demo so the entire interface can still be evaluated.

HOW TO REVIEW THE FULL UI (Demo mode — no desktop, no credentials, no network needed):
1. Launch the app. The first screen is the Welcome screen with two choices: "Pairing" and "Demo".
2. Tap "Demo".
3. On the "Before the demo" intro screen, tap "Continue to the demo".
4. The app loads realistic sample projects, specs, rails, jobs, and analytics. Browse everything:
   - Projects overview (monitor multiple projects at a glance)
   - Specs board (kanban: browse and inspect spec details, title, priority)
   - Rails control (launch/stop pipeline runs, pause/resume queue)
   - Live activity (real-time log tail of running jobs; cancel jobs)
   - Analytics (job outcomes and spending)
5. Demo mode is READ-ONLY: actions that would change a real project (launching rails, creating specs, etc.) are intentionally disabled, so no desktop is required.

NOTES:
- The "Pairing" path uses the camera ONLY to scan a one-time QR code shown by the user's own desktop; it cannot be exercised without that desktop and is not needed to evaluate the app — use Demo instead.
- The app works on phones and tablets (a two-zone tablet/iPad layout is included).
- No test account is required because the app has no account system.

## Data safety
Recommended Data safety form answers:

OVERALL:
- Does your app collect or share any of the required user data types? → NO.
- Data collected: NONE.
- Data shared: NONE.
- Is all collected data encrypted in transit? → Not applicable (no data is collected by us; all app traffic goes only to the user's own desktop on the same LAN, over pinned TLS).
- Do you provide a way for users to request data deletion? → Not applicable (no data collected). The user can remove the paired connection at any time via Settings → Unpair.

JUSTIFICATION / WHY "NO DATA COLLECTED":
- Specrails has no backend owned by us — no Specrails cloud, no relay, no analytics server, no account system. The app communicates ONLY with the user's own "Specrails Desktop" running on the same local network.
- This qualifies for Google Play's "data not collected" treatment because data sent over the local network goes solely to the user's own device/desktop and is not sent off-device to us or any third party. It is processed on-device / on the user's own LAN, not transmitted to the developer.
- The only stored credential is a device pairing token, kept in the platform's secure storage (Android Keystore). It never leaves the device and is not transmitted to us. Storing data on-device that is not sent off the device does not count as "collected" or "shared" under the Data safety definitions.
- Camera: used only locally to scan the pairing QR code. No images are stored or transmitted, so it is not "data collection."

PERMISSIONS TO EXPECT (declare honestly, but they do not change the "no data collected" answers):
- Camera (QR pairing only).
- Local network / Internet access (LAN connection to the user's own desktop only).

IMPORTANT — WHEN THIS MUST CHANGE TO "YES":
If a future version ever adds a third-party analytics SDK, a crash-reporting SDK (e.g., Crashlytics/Sentry), advertising, or any feature that sends data off the device to the developer or a third party, this form MUST be updated to declare the relevant collected/shared data types (e.g., Crash logs, Device or other IDs, App interactions) before that version ships.

## Content rating (IARC)
IARC content rating questionnaire guidance — expected result: EVERYONE (PEGI 3 / ESRB Everyone equivalents).

Answer the questionnaire as a "Utility, Productivity, Communication or Other" / reference app (NOT a game).

Key answers:
- Violence (cartoon, fantasy, realistic, blood, gore): NO to all. The app is a developer productivity tool.
- Sexuality / nudity / suggestive content: NO.
- Profanity / crude humor: NO.
- Controlled substances (drugs, alcohol, tobacco) references: NO.
- Gambling (simulated or real, includes loot boxes): NO. No gambling, no loot mechanics, no real-money wagering.
- Fear / horror content: NO.
- User-generated content shared with other users / social features: NO. The app shows only the user's own pipeline data from their own desktop; nothing is shared publicly or with other users, and there is no in-app community, chat, or messaging between users.
- Users can interact / share content or location, exchange info: NO public sharing. Connection is strictly device-to-own-desktop over LAN.
- Shares user's current physical location: NO.
- Digital purchases / in-app purchases: NO. App is free with no IAP.
- Advertising: NO ads, including no targeted/behavioral ads.
- Does the app contain links to external websites / unrestricted internet access (browser): NO general-purpose browser. (There is a link to the privacy policy; this does not raise the rating.)

Miscellaneous / "spending" note: the in-app "Analytics" screen shows the cost/spend of the user's own AI pipeline jobs — this is informational reporting of the user's own desktop usage, NOT in-app purchases, gambling, or simulated gambling, and should be answered as NO to purchase/gambling questions.

Expected final rating: Everyone / PEGI 3 across all regions.

## Screenshot plan (from Demo mode)
- **Welcome screen (entry point + Demo affordance)** — Launch the app — this is the first screen. Capture it showing the two choices 'Pairing' and 'Demo'.
  - caption: Local-first AI pipeline companion — no account, no cloud. Tap Demo to explore.
- **Projects overview** — Tap Demo, then on the 'Before the demo' screen tap 'Continue to the demo'. The app opens on the projects overview.
  - caption: Monitor all your projects at a glance, live over your local network.
- **Specs board (kanban)** — From the demo, open a project and go to the Specs board / Specs tab.
  - caption: Manage specs on a kanban board — set title, priority, and status.
- **Rails control** — From the demo, open the Rails section of a project.
  - caption: Launch and stop rails, pause or resume the job queue from your phone.
- **Live activity — real-time log tail** — From the demo, open a running job to view its live log tail (Live activity / job detail).
  - caption: Follow running jobs with a real-time log tail and cancel jobs on the go.
- **Analytics glance** — From the demo, open the Analytics screen.
  - caption: See job outcomes and spending at a glance.
