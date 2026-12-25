# Design

The Companion is a chat app for steering Specrails Desktop from a phone. It
follows each system's own design language — iOS conventions on Apple devices
(native and the web app on iPhone/iPad), Material 3 on Android — and carries
the brand only through the graphite palette and the N-a1 mark.

## Principles

- **The conversation owns the screen.** A mission is a full-screen chat with
  one thin navigation bar and one composer. Nothing permanent sits between
  them; status that must stay visible is a single line.
- **One navigation.** A side menu (round button top-left, or a swipe from the
  left edge) moves between places: projects, recents, Inbox. Inside a project,
  its three places (Missions · Board · Analytics) are the bottom tab bar on
  phones — on the project and under the composer of each of its chats — so
  they are one tap away without a second bar on top.
- **Decisions sit where they are asked.** A card's buttons are on the card;
  reply options appear once, under the newest reply; nothing is repeated in a
  panel.
- **Platform first.** Controls are the system's: action sheets, sliding
  segmented controls, grouped lists and back chevrons on iOS; bottom sheets,
  segmented buttons and Material lists on Android. `lib/widgets/adaptive.dart`
  holds the shared pieces; screens never branch on platform for chrome.

## Structure

- `CompanionShell` (`lib/features/shell/`): main area + side menu. Main views:
  new mission (mark, question, composer), a mission chat, a project
  (Missions · Board · Analytics in the bottom tab bar on phones and narrow
  tablets), Inbox, all missions. A project's missions list has a floating
  "New mission" pill bottom right, where the thumb is.
- Wide screens (≥ 900, an iPad in landscape) put the
  menu beside the main area, with the open project's places nested under it
  (no rail, no tab bar); a project's Missions is its list (340) beside the
  open chat, which starts on the newest mission (a new mission there when it
  has none), never an empty pane. The sidebar button (top left) folds the
  menu away and brings it back; the choice is kept, and under 1280 opening a
  mission folds it on its own.
- Menu: title + link status + search; **Projects** (collapsible), **Recents**
  (missions, a blue dot while working, "See all"), **More** (Inbox). Settings
  (round, bottom-left) and New mission (filled, bottom-right) float at its foot.
- Mission chat (`MissionsScreen` with `asPage`): nav bar = menu/back, title,
  status line ("Working…", provider · model) and the actions menu; tapping the
  title opens the mission's details sheet (model, repositories, apps).

## Through the cloud

- Same screens, another source. A line under the title says that it is the
  cloud and when it was last in step; offline it says so in the same place,
  and the last copy stays readable.
- A project says its profile only when there are several, and a Spec being
  built which computer has it.
- What cannot be done from here is not drawn. Where its absence would puzzle,
  a sentence takes its place and says what to do on the computer.
- What can be asked of a computer sits where the same thing is with a paired
  one, with the same pieces, and says under it which computer it goes to.
- What was asked is told there too, from leaving to how it ended, in place of
  its button; a computer's own words go apart, in a grey box, as plain text.
  What did not work stays a day, until it is closed or asked for again; the
  list in the settings has the last ones.
  Where a Spec or a mission is one of many, a small sign is enough.
- What waits since the page was last seen is said once, in a strip under the nav
  bar with **Open** and a cross. It lies over the page and moves nothing, takes
  no tap until it is all there, and does not follow the person to another screen.
- Notices are explained before they are turned on, with one button. What can be
  decided about them comes after, with each choice shown as the phone will show it.
- The letters that let a phone in are large, set apart one by one and read
  one by one by a screen reader: they are there to be compared, not copied.

## Chat

- Bubbles: the person's on the right in `primary` with `onPrimary` text, the
  agent's on the left in `surfaceAlt`; 20 pt corners with the speaker-side
  bottom corner tucked to 6 pt; max width 84 % (620 pt on wide screens).
- Cards (Intent, spec draft, rail launch, delivery, flow offer, workspace
  plan) render full width outside the bubbles, with their decisions as buttons.
- Queued messages: the person's bubble at 55 % with a clock and "Queued for
  the next turn"; a tap opens Edit / Steer now / Remove.
- Running apps: a slim live bar under the nav bar (breathing dot, count,
  address) and a centred system line in the chat; both open the apps sheet.
- Long press on a bubble copies it (system action sheet).
- Composer: round attach button, a 20-radius filled field, and one 36 pt round
  button that sends — or, while the agent works and nothing is typed, stops it
  (danger fill). While working with text typed, a segmented control picks
  Queue next turn / Steer current work.

## The card of an Intent

- One thing to read and one to press. From the top: how it stands, what will be
  true, what only the person can decide, what will be true when it is done and
  what was decided for them. The rest is a line each until it is opened.
- The gesture that agrees to it is at the foot of the screen, always in reach
  (`AgreeBar`): build it, or only save it. What is in the way is said over it
  and leads there. Pressed while it is still being read, it waits, says so and
  goes on by itself; pressed again, it does not.
- What to be careful with is whole over the gesture, up to half of the screen.
  When it is longer it ends the card, a line over the buttons leads there, and
  no yes goes before all of it has been in sight.
- Each thing is corrected where it is written, and shows at once what is still
  on its way to Desktop. A yes takes what they had in front, with what they had
  already said (`intentAgreementProvider`): it waits for what they are writing
  and does not go without it. What could not be written stays on the card, to
  send it again or drop it (`IntentUnwritten`), also when the phone goes to
  another computer and back, or closes the app. A sheet with something written
  in it does not close by a touch outside it or a drag (`WriteSheet`), and what
  was in one that a notice closes, or the phone, is on its card too.
- A finger that taps twice presses once, also on what has just come under it
  (`OnePress`).
- Whatever is new or was reworded since they last had it in front says `New` or
  `Changed` where it is, also on the line that opens what is folded, and what it
  said before is under it (`sinceRead`). It has been in front once it was in
  sight for a second, or opened (`InSight`). What is new out of sight is said
  over the gesture, which leads there first.
- What is recommended is already chosen, with what it writes under it. What was
  decided can be turned over, and back.
- Saved, it is read in the same order, and is built from where the yes was
  (`SpecBuildGesture`), never without what they have just written about its
  criteria: until Desktop has that, it stays with them.
- Amber is only for what to be careful with, and green for what is proven. Being
  ready is neither.
- Nobody agrees from a list or a notice, nor through the cloud: there the card
  is only read. With a Desktop that knows nothing of it (`summary.intent`), an
  Intent is edited part by part, as before.
- The sketch is a page an agent wrote. In the browser it is in a frame that runs
  nothing and reaches nothing (`sketch_frame_web.dart`); the phone's own app has
  no such frame and shows only its note.

## Run log

- `JobDetailScreen` answers "how did it end, why, what now" before the log:
  an outcome card (where it stopped, the run's required action or Desktop's
  diagnosis, "Show in log" / "Why it stopped"), then only the metrics the run
  recorded (no "—" tiles; a Core run has no turns, its model may be by role).
- Summary | Log (remembered). Summary: one row per step (status, what the agent
  last said or why it stopped, duration). Log: steps as folding sections,
  the stopping step open; lines by kind — agent prose in body text (long turns
  folded), tool/shell calls on one monospace line (tap: all of it + Copy),
  runtime events in words with their tone, notes dimmed; long press copies.
- Live runs follow the newest line until the person scrolls up; a pill
  ("↓ 3 new · Live") brings them back. The status bar tap goes to the top.
- `run_log_model.dart` groups the events by step as Desktop's loop log does.

## Tokens

- Palette: `AppPalette` in `lib/core/theme.dart` (graphite dark default;
  light mirror). Colour is functional: `info` for live work, `success`,
  `warning` (queued, held), `danger` (stop, destructive). The one other use:
  each mission card kind has its own muted accent (`cardAccent`) on its title
  bar — a soft gradient, the tinted icon and a fine border — so a card's kind
  reads at a glance; a state (failed, held, integrated) replaces it.
- Type: the system face — San Francisco on iOS/macOS native, Roboto on
  Android. iOS body 17 pt with −0.4 tracking; Material body 16. Nav titles
  17 pt semibold (iOS) / 20 pt (Material). Menu title 28 pt bold.
- Bars: iOS 44 pt (52 with a status line), translucent `background` at 86 %
  with a 20 px backdrop blur and a 0.5 px hairline; Material 56 / 64.
- Touch targets ≥ 44 pt (iOS) / 48 dp (Android).

## Motion

- New messages rise in from their speaker's side (320 ms, ease-out cubic).
- The side menu follows the finger and settles with ease-out cubic (300 ms).
- Tab icons spring when selected; round buttons sink to 88 % under the finger.
- The live dot breathes while an app runs.
- Reduce Motion: no slides, springs or scaling; everything simply appears.

## Web specifics

`viewport-fit=cover` makes the browser report the safe-area insets;
`WebSafeArea` (`lib/core/device.dart`) hands them to Flutter, whose web engine
does not, so an installed web app keeps its composer and bars clear of the
home indicator and the status bar.

`web/index.html` makes the browser behave like an app: no page bounce or
pull-to-refresh, no pinch or double-tap zoom, no tap highlight or long-press
callout (text inputs keep native editing).
