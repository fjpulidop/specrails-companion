# Mission control on Companion

Missions is the default project workspace on phone, tablet and desktop browsers. On a wide tablet, a mission list and conversation stay side by side. Board keeps Specs and Rails together as an alternate workspace; Analytics remains available from navigation.

## What works

- Create a conversation with a selected installed provider, model and autonomy level; models come from Desktop's current catalog. Creating a conversation does not start a model invocation.
- Send text, including references such as `#17`. While a turn runs, choose **Queue next turn** or **Steer current work**. Delivery is still governed by Desktop/provider capabilities; pending does not mean applied.
- Edit pending inputs, steer them now or remove them. If Desktop has already claimed an input, an edit conflict preserves the revision as a new draft. Retrying a timed-out send preserves its queue ID.
- Read sent/received/read receipts from Desktop. These are delivery receipts, not implementation success.
- Stop the current mission and its queued messages. Observe delivery cards; approve/integrate deliveries in Desktop.
- See the project's repository names, and repository scope on specs. The shared spec/backlog and Desktop execution manifest determine write targets; a repository chip does not change scope.
- Read running and historical application/process output. Stop controls include project, mission, execution UUID and OS PID; interrupted history cannot be adopted or stopped as a live process.
- Preview a web app a mission started. When a running process announces a local URL (`Local: http://localhost:5173/`), its row shows **Preview app**. See [App preview](#app-preview).

Structured `@`/`#` chips, attachment upload, editing repository membership and local delivery integration are not exposed on mobile in this version. Use Desktop for these operations.

## Access and compatibility

Desktop advertises protocol version 2 at `/v1/capabilities`. Clients opt in to each feature. A Desktop without that route keeps the existing Specs/Rails experience and shows an update explanation for Missions.

Mission reads, writes and live events require an all-projects device grant because a pinned project is not an agent sandbox. Restricted devices can continue to use their permitted Specs/Rails. Grant checks apply to every call/event, not only pairing. Existing generic Desktop APIs are not exposed through a catch-all proxy.

## Live state and privacy

Events invalidate the visible mission and trigger a throttled authoritative snapshot. Reconnect refreshes capabilities and the selected conversation instead of replaying missed token fragments. The last received state may remain visible offline, with controls disabled; it is cleared on revocation or Desktop identity changes. Mission snapshots do not enter the persistent RPC read cache.

Snapshots have a shared 480,000-byte UTF-8 text budget, at most 200 recent transcript rows and 50 queued input previews. Long queue previews are marked and can be steered/removed, but their complete text must be edited on Desktop. Logs request the latest 1,000 retained lines. Full history and delivery integration remain on Desktop. A running process is not a readiness or health guarantee.

The populated demo uses the same widgets as a paired session and rejects every mutation. No real agent or project is invoked.

## Validation

Run `flutter analyze`, `flutter test`, and `flutter build web`. Tests exercise the real RPC channel with simulated Desktop replies, queue retries, edit conflicts, stale snapshot races, bounded mobile/tablet layouts and read-only demo behavior. Desktop's `server/mobile` tests separately cover authentication, project grants, mission ownership, event filtering and process identity. These tests do not replace pairing checks on physical iOS/Android devices across different networks.

## Appearance

Companion uses the same surface, text, cyan/violet and semantic color roles as specrails.dev. The header toggles Light/Dark; Settings also offers System. The explicit preference persists and the web build shares the site's `sr-theme` key. Without an explicit preference, the app follows system changes. The loading shell and browser theme color follow the selected appearance too.

## Reconnection

While Companion is active, a lost Desktop connection retries automatically after 1, 2, 4, 8, 15 and then 30 seconds between attempts. The Offline indicator also provides Reconnect. Returning to the foreground verifies the existing channel with an uncached read; a 15-second foreground health check detects channels that appear open but no longer answer. No messages or other mutations are replayed by reconnection. Retries pause while hidden, and revoked credentials require pairing again. Unpairing or changing Desktop cancels the previous identity's handshake.

## Website continuity and touch controls

Companion supports the same language identifiers as Desktop and specrails.dev:
`en`, `es`, `fr`, `de`, `pt`, `it`, `zh`, `ja`. Interface copy uses an explicit
catalog; project names, messages, code and Desktop responses are never translated.
The browser shares `specrails-web:language` and `sr-theme` with the website and
refreshes them on storage changes and foreground return. First pairing adopts the
optional language in Desktop's QR only after the handshake succeeds. Older QR
payloads keep the existing preference. Changing language later remains possible.

Assistant `options` fences follow Desktop's 2–8 short-label contract. Touching a
choice inserts it into the composer for review, preserving an existing draft.
Historical and streaming choices are disabled. Sending follows the end of the
conversation; dragging upward stops follow mode until the next send.

Spec details expose the existing authenticated status PATCH through a touchable
bottom sheet. The status changes only after Desktop accepts it; failure leaves
the original status visible. Demo actions remain disabled.

The web packaging script versions Flutter entry URLs and emits cache revalidation
headers. Deploy the complete generated directory, including its `.htaccess`.

Security: these UI changes do not establish cryptographic identity pinning for
reconnection. Browser credentials and the website share an origin; ordinary read
cache is not encrypted by the application. Do not describe the app as audited or
as storing all data exclusively on the phone.

## Mission cards and mobile navigation

Problem framing, spec drafts and rail launch proposals render as structured cards,
including recognized protocol-shaped JSON fences. Incomplete streamed cards show
an explicit loading state; malformed cards retain their source in Details.
Framing choices prepare a reply rather than sending it automatically.

A Desktop advertising `missionRailCards` supplies rail configuration and durable
run IDs. Configure an existing/new rail, its specs, mode/loop, provider, model,
reasoning effort, profile, base branch and target PR before pressing Launch.
Desktop validates the request; launch errors remain visible. Run IDs open the
existing live/historical log viewer. Stop targets the actual execution ID, so an
old card cannot stop a new run which reused its rail. Local PR review/integration
still happens on Desktop.

Opening a mission and sending a message follow the end of the conversation.
Dragging upward disengages follow mode. Swipe inward from the left edge to leave
a mission; from the right edge to revisit it (also available through Forward).
Swipe the bottom navigation bar to switch sections. Existing route-back gestures
and pull-to-refresh remain available; chart gestures and text selection retain
the center of the screen.

Analytics has a mobile KPI grid and a daily chart with tap/drag selection and an
accessible slider. No activity produces an empty state rather than invented data.

Reconnect requests/offers/answers carry an attempt ID on upgraded peers, keeping
stale browser-refresh answers from completing a different handshake. The web
mailbox serializes reads and writes to avoid deleting a newer answer. This is
correlation, not cryptographic peer authentication. The iOS installed shell uses
a reserved status bar instead of drawing under a translucent bar; physical-device
checks after keyboard dismissal, background/foreground and refresh are still
required before claiming the touch/reconnect issues resolved on a given iPhone.

## App preview

Desktop renders the app in its own browser and streams it to the phone. The dev server keeps listening only on Desktop's loopback and is never exposed to the LAN, so the preview works in the native app and in the HTTPS web companion.

- **Availability.** Desktop must report `appPreview` (browser capture enabled, all-projects device grant). The action appears only on running processes that announced a local URL. Older Desktops simply show no action.
- **Interaction.** A tap is a click and a long press is a right click. Dragging scrolls the page. Pinch zooms the view on the phone only, and **Reset zoom** restores it. Taps are never delayed by double-tap detection. The keyboard button types into the focused field.
- **Navigation.** Back, forward and reload are in the bottom bar. The address field accepts only paths on the URLs this app announced. Links and redirects started by the page itself, such as OAuth logins, still work. While a login window is open, a banner names it.
- **States.** The viewer shows *Opening preview…*, *Reconnecting…*, *The preview session ended* (with **Open again**), *The app stopped running on Desktop*, or an explained error with **Retry**. After a Wi-Fi drop it re-attaches to the same Desktop session.
- **Limits.** Each phone holds one preview: opening another replaces it, and a project allows two phones at a time. Leaving the viewer ends the session. Desktop lists active previews under Settings ▸ Mobile and can end them, and revoking a device ends its previews.
- **Transport.** Each session streams over its own WebRTC DataChannel `preview:<sessionId>` on the existing peer connection. JPEG frames arrive as binary fragments (8-byte header `u32 frameSeq | u16 index | u16 count`). Only complete frames are drawn, and a newer frame replaces an incomplete one. Expect a usable preview at Wi-Fi speeds, not video smoothness.

