# Mission control on Companion

Missions is the default project workspace on phone, tablet and desktop browsers. On a wide tablet, a mission list and conversation stay side by side. Board keeps Specs and Rails together as an alternate workspace; Analytics remains available from navigation.

## What works

- Create a conversation with a selected installed provider, model and autonomy level; models come from Desktop's current catalog. Creating a conversation does not start a model invocation.
- Send text, including references such as `#17`. While a turn runs, choose **Queue next turn** or **Steer current work**. Delivery is still governed by Desktop/provider capabilities; pending does not mean applied.
- Edit pending inputs, steer them now or remove them. If Desktop has already claimed an input, an edit conflict preserves the revision as a new draft. Retrying a timed-out send preserves its queue ID.
- Read sent/received/read receipts from Desktop. These are delivery receipts, not implementation success.
- Stop the current mission and its queued messages.
- See what the agent is doing: the composer glows while it works, and a row of pills above it names its current step, its plan (with each step's state), its sub-agents (what each was asked to do) and the work in flight (a run building, a delivery to decide, a launch proposed). Each opens its detail.
- Decide every card Desktop writes, as it appears: a spec draft, assigning it to a rail, the launch, a PR's CI, a usage limit, a run that failed (start over, continue, change the model) and the delivery itself (merge, publish, request changes, discard). Desktop says which moves are legal and confirms each one.
- See the project's repository names, and repository scope on specs. The shared spec/backlog and Desktop execution manifest determine write targets; a repository chip does not change scope.
- Read running and historical application/process output. Stop controls include project, mission, execution UUID and OS PID; interrupted history cannot be adopted or stopped as a live process.
- Open a running app in the phone's own browser. When a mission launches a dev server exposed on the local network (the agent asks first), Desktop reports its LAN/VPN address as `appUrls.network`; **Open app** launches it externally. It works when the phone is on the same Wi-Fi (or VPN, such as Tailscale) as Desktop. A server that only listens on localhost shows no Open app action.

Structured `@`/`#` chips and editing repository membership are not exposed on mobile in this version. Use Desktop for these operations.

## Access and compatibility

Desktop advertises protocol version 2 at `/v1/capabilities`. Clients opt in to each feature. A Desktop without that route keeps the existing Specs/Rails experience and shows an update explanation for Missions.

Mission reads, writes and live events require an all-projects device grant because a pinned project is not an agent sandbox. Restricted devices can continue to use their permitted Specs/Rails. Grant checks apply to every call/event, not only pairing. Existing generic Desktop APIs are not exposed through a catch-all proxy.

## Live state and privacy

Events invalidate the visible mission and trigger a throttled authoritative snapshot. Reconnect refreshes capabilities and the selected conversation instead of replaying missed token fragments. The last received state may remain visible offline, with controls disabled; it is cleared on revocation or Desktop identity changes. Mission snapshots do not enter the persistent RPC read cache.

Snapshots have a shared 480,000-byte UTF-8 text budget, at most 200 recent transcript rows and 50 queued input previews. Long queue previews are marked and can be steered/removed, but their complete text must be edited on Desktop. Logs request the latest 1,000 retained lines. Full history remains on Desktop. A running process is not a readiness or health guarantee.

The populated demo uses the same widgets as a paired session and rejects every mutation. No real agent or project is invoked.

## Validation

Run `flutter analyze`, `flutter test`, and `flutter build web`. Tests exercise the real RPC channel with simulated Desktop replies, queue retries, edit conflicts, stale snapshot races, bounded mobile/tablet layouts and read-only demo behavior. Desktop's `server/mobile` tests separately cover authentication, project grants, mission ownership, event filtering and process identity. These tests do not replace pairing checks on physical iOS/Android devices across different networks.

## Appearance

Companion uses the same surface, text, cyan/violet and semantic color roles as specrails.dev. The header toggles Light/Dark; Settings also offers System. The explicit preference persists and the web build shares the site's `sr-theme` key. Without an explicit preference, the app follows system changes. The loading shell and browser theme color follow the selected appearance too.

## Reconnection

A short drop is mended without showing it: a link the browser reports as interrupted gets 6 seconds to come back, and a new one is opened beside it before the old one is dropped, so reads in flight carry on over the new link. The app says Offline only after 4 seconds without one. Health checks (a `ping` frame, answered ahead of large answers) run only when nothing has been heard for a while. If the link is really gone, retries start at 100 ms and back off; the Offline indicator also provides Reconnect, and the browser's own `online` event retries at once. Returning to the foreground verifies the existing channel.

A message sent while offline waits in the conversation and goes out once the link is back, with the same queue ID, so Desktop takes it once. No other mutation is replayed by reconnection. Retries pause while hidden, and revoked credentials require pairing again. Unpairing or changing Desktop cancels the previous identity's handshake.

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
old card cannot stop a new run which reused its rail.

Opening a mission and sending a message follow the end of the conversation.
Scrolling upward (a drag, a flick or a wheel) disengages follow mode. Swipe inward from the left edge to leave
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
