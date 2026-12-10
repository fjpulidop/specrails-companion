# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

A developer who runs Specrails Desktop and steers its AI agents from the phone, away from the Mac. In short sessions they check what is running, decide the cards the agents raise, answer a mission, review a delivery, and watch spending. The same person owns the Desktop; Companion is their remote.

## Product Purpose

Specrails Companion is the mobile control surface for Specrails Desktop. Desktop owns execution; Companion shows live missions, rails, specs, deliveries and spend, and lets the person act on them. Success: from the phone, the person can follow and decide the agents' work as naturally as chatting with a friend, without going back to the Mac.

## Positioning

A remote for a local-first agent workstation: it pairs directly with the person's own Desktop over an encrypted WebRTC link (double QR, no Companion account, no cloud relay). Every action it offers is one Desktop's MCP v2 surface allows, so the phone, the Desktop window and MCP clients share the same decisions.

## Operating Context

- Used on iPhone (web app in Safari, also installable to the home screen) and as a native Flutter build for iOS and Android; also runs on tablets.
- Works only while the paired Desktop is running and reachable (same Wi-Fi; Tailscale/VPN away from home). No push relay: notifications are local.
- Missions are chats with an agent that write structured cards (Intent drafts, spec drafts, rail launches, deliveries, options) the person decides.

## Capabilities and Constraints

- Flutter app (Riverpod); one codebase for iOS, Android and web.
- Design language adapts per system: iOS conventions on Apple devices (including the web app on iPhone), Material on Android.
- Interface in 8 languages (en, es, fr, de, pt, it, zh, ja); every new string is translated.
- Phone features go through Desktop's `/v1` allow-list and `POST /v1/mcp/:tool`; nothing the phone can do is GUI-only on Desktop.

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
