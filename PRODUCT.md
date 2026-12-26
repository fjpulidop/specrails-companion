# Product

## Platform

adaptive

## Users

A developer who runs Specrails Desktop and steers its AI agents from the phone, away from the computer. In short sessions they check what is running, decide the cards the agents raise, answer a mission, review a delivery, and watch spending. The same person owns the Desktop; Companion is their remote.

## Product Purpose

Specrails Companion is the mobile control surface for Specrails Desktop. Desktop owns execution; Companion shows live missions, rails, Specs, deliveries and spend, and lets the person act on them. Success: from the phone, the person can follow and decide the agents' work as naturally as chatting with a friend, without going back to the Mac.

## Positioning

A remote for a local-first agent workstation: it pairs directly with the person's own Desktop over an encrypted WebRTC link (double QR), with no account and nothing of the project passing through a server. Whoever wants to read with every computer off may also sign in to the cloud: it keeps an encrypted copy that the server cannot open, it carries to one of their computers what the phone asks of it, sealed for that computer alone, and it is always a choice. Every action it offers is one Desktop's MCP v2 surface allows, so the phone, the Desktop window and MCP clients share the same decisions.

## Operating Context

- Used on iPhone (web app in Safari, also installable to the home screen) and as a native Flutter build for iOS and Android; also runs on tablets.
- Connected directly, it works only while the paired Desktop is running and reachable (same Wi-Fi; Tailscale/VPN away from home). No push relay: notifications are local.
- Through the cloud it reads with no computer at hand, and without a connection it goes on showing what it had opened, and says so. Only at companion.specrails.dev, after signing in with GitHub and comparing letters on a computer; on iPhone and iPad, only installed on the Home Screen. The native apps do not do it.
- Through the cloud it can also ask one computer for a closed list of things: launch, stop, discard or deliver a Spec, answer a change its agent proposes, launch or hold a chain, write to the agent of a mission, answer it or interrupt it. The computer does them only if the person turned that on there for this phone. What is asked of one that is off waits for it up to an hour.
- Through the cloud it cannot write or edit a Spec, change its rules or limits, start a mission, attach files, merge, accept a command, let anybody in or change a setting.
- Missions are chats with an agent that write structured cards (Intent drafts, Spec drafts, rail launches, deliveries, options) the person decides.

## Capabilities and Constraints

- Flutter app (Riverpod); one codebase for iOS, Android and web.
- Design language adapts per system: iOS conventions on Apple devices (including the web app on iPhone), Material on Android.
- Interface in 8 languages (en, es, fr, de, pt, it, zh, ja); every new string is translated.
- Phone features go through Desktop's `/v1` allow-list and `POST /v1/mcp/:tool`; nothing the phone can do is GUI-only on Desktop. The cloud answers the same calls from its copy, and says which ones it can.
- The direct connection is preferred and the default. The two sources are never mixed, because nothing proves yet that a paired computer is one of the cloud's.
- What a source cannot do is not shown, or says why: no button that leads nowhere.
- Nothing read through the cloud is kept decrypted in storage. What the person writes is, on any connection, until it is sent: a message that did not arrive goes back to its box, also if the page was closed.
- Notices reach the phone with the app closed, once the person turns them on: only of the cloud, from the computers whose letters were compared. They name nothing unless the person wants names, which a phone shows with its screen locked.
- What happened in the last day (a Spec that is ready, an agent that answered) is in Needs you too, under what waits, and what the person has not seen is said over any screen. That is so without notices as well: a tap on one may only bring the app to the front.
- A notice, an address or the strip that says what is new only shows a screen. None of them asks for anything or decides anything. What the person has seen is only for this phone to know what is new, and changes nothing on a computer.
- Asking says always which computer it goes to, leaves once and only with the person's tap on that very thing, and tells the truth about how it ended, also when that is not known.

## Brand Commitments

- Name: Specrails (Specrails Companion).
- Brand mark N-a1: a pill with a travelling negative-space arrow, no wordmark (splash and app icon).
- Graphite dark theme is the default appearance; light theme also exists.

## Evidence on Hand

- README.md, app icons in `assets/icon/`, the splash mark in `lib/widgets/splash_mark.dart`.
- Demo mode with sample data (no Desktop needed) for screenshots and walkthroughs.

## Product Principles

- Conversation first: a mission reads like a messaging thread; decisions sit on the card that asks for them, once.
- Never a dead end: when Desktop is unreachable or refuses, say why in plain words and offer the next step.
- Same decisions everywhere: what the phone shows and allows mirrors Desktop and its MCP surface.
- Short sessions: the most urgent thing (what needs you, what is running) is reachable in one tap.

## Accessibility & Inclusion

44 pt touch targets, system text scaling, reduced-motion support and readable contrast in both themes.
