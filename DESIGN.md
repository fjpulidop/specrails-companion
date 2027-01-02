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
  left edge) moves between places: Needs you, projects, recents. Inside a project,
  its three places (Missions · Board · Analytics) are the bottom tab bar on
  phones — on the project and under the composer of each of its chats — so
  they are one tap away without a second bar on top. With the phone on its side
  a chat has that height, and the project is in the menu.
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
  tablets), Needs you, all missions. A project's missions list has a floating
  "New mission" pill bottom right, where the thumb is.
- Wide screens (≥ 900, an iPad in landscape) put the
  menu beside the main area, with the open project's places nested under it
  (no rail, no tab bar); a project's Missions is its list (340) beside the
  open chat, which starts on the newest mission (a new mission there when it
  has none), never an empty pane. The sidebar button (top left) folds the
  menu away and brings it back; the choice is kept, and under 1280 opening a
  mission folds it on its own.
- Menu: title + link status; **Needs you** with how many wait, **Projects**
  (collapsible), **Recents** (missions, a blue dot while working, "See all";
  they follow what moves while the menu is on show). Settings (round,
  bottom-left), search and New mission (filled, bottom-right) float at its foot.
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
  a sentence takes its place and says what to do on the computer. The options of
  what an agent asks are still read under it, as words and not as buttons.
- What can be asked of a computer sits where the same thing is with a paired
  one, with the same pieces, and says under it which computer it goes to. So the
  launch of a saved Spec is at the foot of its screen; there too an Intent or a
  plan says that it is only read, in place of the gesture that would agree to it,
  and what was delivered, where it is merged.
  Of several computers the person chooses one; the only one that can is chosen.
- The limits of a Spec count what the computer that has it did. What all of them
  did is said beside it, or alone where only one figure fits.
- What was asked is told there too, from leaving to how it ended, in place of
  its button; a computer's own words go apart, in a grey box, as plain text.
  What did not work stays a day, until it is closed or asked for again; the
  list in the settings has the last ones.
  Where a Spec or a mission is one of many, a small sign is enough.
- Needs you has what waits and, under it, **What happened** in the last day: the
  same card, with nothing to decide and a dot in `primary` on what was not seen
  (a blue one is of what is working). The number of the menu counts only what
  waits.
- What the person has not seen, whichever of the two it is, is said in a strip
  under the nav bar with a cross: one thing by its name, with **Open**; several
  by how many, with **See**, which leads to Needs you. It lies over the page and
  moves nothing, takes no tap until it is all there, and does not follow the
  person to another screen. Only the home's card of what waits, which begins where
  the strip is, goes down to leave it room and comes back after it (`BelowStrip`).
  What comes while the app is being used goes by itself after eight seconds; what
  there was on opening it or on coming back stays.
- Seen is what was in front for a second: in the strip, in a list, or its own
  mission, Spec or chain. Nothing is said over what already says it, so a new
  list or screen of that kind goes inside `SaysWhatWaits`.
- Notices are explained before they are turned on, with one button. What can be
  decided about them comes after, with each choice shown as the phone will show it.
- The letters that let a phone in are large, set apart one by one and read
  one by one by a screen reader: they are there to be compared, not copied.

## Chat

- Bubbles: the person's on the right in `primary` with `onPrimary` text, the
  agent's on the left in `surfaceAlt`; 20 pt corners with the speaker-side
  bottom corner tucked to 6 pt; max width 84 % (620 pt on wide screens).
- **A turn is told as it happens.** Each thing the agent says is a bubble of its
  own. What it did between two of them is one line outside the bubbles ("Read 4
  files · ran 2 commands · 34s"), the same from its first call to its last. The
  pieces of a turn go 8 pt apart and turns 16. The time and what can be done with
  an answer are said once, under the last thing said, when the turn is over; a
  stop or a failure has its line there, with the words of the provider. Over the
  message box a failure is said again only with something to press, or to whoever
  was reading above when it came. Of all that is between the bubbles, only what
  failed has a colour.
- What a Spec that is built alone waits for is one of those lines, the same one
  until the wait is over, and opens to what was said to it. What Specrails told
  the agent again and again meanwhile is there once, the last time.
- **Words come out as they are written** (`MissionStage`, `Reveal`): whole words,
  or characters in Chinese and Japanese, at a rhythm that catches up, lasts until
  the next piece arrives and never leaps. An answer that is given whole, as some
  models do after a tool, is written too: a thousand characters a second, and in
  one second when it is longer. Marks that are only half written are not seen
  (`paintable`). The bubble that grew is the one that stays: nothing in
  it is swapped, and closing it does not change its height. What nobody saw being
  written (opened in the middle, back from a cut or from another app) is there
  whole.
- **What is read does not move.** The end is followed until a finger goes up, a
  little is enough, and again from 60 pt of the end, with the button or on
  sending (`FollowController`). The button says how many things were said
  meanwhile.
- **The line over the message box** says what the agent is at, for how long and
  what the mission has cost (`TurnStatus`). It is there in the frame in which a
  message is sent and until the last word is out; then what can be done with the
  answer takes its height, and what it asks appears. With the keyboard up it is
  the only line there, and with the phone on its side the pills go beside it. A
  failure, a stop on its way and a lost connection are said in it too, and none
  of them moves the conversation. It says "Sending…", and not that anybody
  thinks, when a message takes over two seconds to arrive; and with the
  connection lost the light round the header's buttons is not green.
- **What is asked over the message box** (the answers of a question, a decision,
  how a turn that was cut goes on) shows whole rows of buttons, and half of the
  next one when there are more. It folds while the conversation is read far from
  its end, which gives it the room, and is open again there. Folded with a press
  it stays so until the next thing asked (`ActionDock`, `DockController`).
- What is written and not sent stays with its mission, also when a notice takes
  the person to the cloud's copy of it and when the phone closes the page
  (`Drafts`). So does the first message of a mission that has not begun, with
  its project and its engine. It is kept apart for each computer and for the
  cloud, and forgotten when it is sent, on unpairing, on signing out and when
  the computer puts the phone out. Nothing is cut: a message that is too long
  says so, and does not go.
- A mission that another computer has is only read. The place of its message box
  says what it takes to write in it: to continue it on the computer the phone is
  linked to, with the button for that when Desktop offers it. What was being
  written waits for its box.
- What is sent out of reach says that it goes out when the connection is back,
  and does, with any screen in front and also if the phone closed the page
  (`MissionOutbox`). It is kept beside the copy of the conversations and
  forgotten with it. A tap opens Edit / Remove. One that is refused is in its
  box again, with what was wrong over it; so is one whose link another takes the
  place of.
- Back from a cut or from the background the conversation is read again, as
  often as it takes, and says that it is old if that takes over four seconds. A
  quick reply waits for that: the question may have been answered elsewhere.
  What can be pressed takes no tap in its first 400 ms, since the finger was
  going for what was there before.
- Cards (Intent, Spec draft, rail launch, delivery, flow offer, workspace
  plan) render full width outside the bubbles, with their decisions as buttons.
- Tables are as wide as their words ask, up to 200 pt a column, and go sideways
  by themselves.
- Queued messages: the person's bubble at 55 % with a clock and "Queued for
  the next turn"; a tap opens Edit / Steer now / Remove.
- Running apps: a slim live bar under the nav bar (a dot, count,
  address) and a centred system line in the chat; both open the apps sheet.
- Holding a word selects it, also over several bubbles; the button under an
  answer copies the last thing said.
- Composer: round attach button, a 20-radius filled field, and one 36 pt round
  button that sends — or, while the agent works and nothing is typed, stops it
  (danger fill). While working with text typed, a segmented control picks
  After this turn / Add to current work. Until they choose, it is the one that
  Desktop would do there.
- What its agent asked is not offered again once it was answered in the card of
  its Intent (`isAnsweredSince`).

## The card of an Intent

- One thing to read and one to press. From the top: how it stands, what will be
  true, what only the person can decide, what will be true when it is done and
  what was decided for them. The rest is a line each until it is opened.
- The gesture that agrees to it is at the foot of the screen, always in reach
  (`AgreeBar`): build it, or only save it. What is in the way is said over it
  and leads there. Pressed while it is still being read, it waits, says so and
  goes on by itself; pressed again, it does not. When it could not be read yet,
  it says why and when that is tried again.
- A yes that waited in Desktop and did not go ahead is said over the gesture
  until the card changes, with why, and leads to what it was (`lapsedText`).
- Whoever has never built anything sees what each way to build is, a line each,
  over the buttons (`isFirstBuildProvider`). Never again after that.
- Of a plan, the card is its next step's. Each of the others opens its own.
- What they asked for and is not in it is under what it does, with **Define this
  too** while its agent can be asked (`IntentLater`). It is no part of a yes: a
  line of it that goes, because it is a step by now, is no news.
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
  was in one that a notice closes, or the phone, is on its card too: when it was
  half written, **Go on writing** opens the same sheet where it was
  (`goOnWriting`), and nothing is built until it is finished or left.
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

## Specs, chains and what waits

- What happened to a Spec is in the words of the app, in its language
  (`spec_words.dart`, `ruleNames`): why it stopped, why it was not delivered, what
  holds its merge back. A code this app does not know is never shown: it says
  that it stopped, with the reason that somebody wrote.
- A mission has a pill for each Spec of its own that is not over: the one it
  defines or builds, those it builds before, until they are merged, and the
  Intents it goes on with. With more than one, each says its number.
- The time that an agent works goes on by itself between two readings
  (`WorkedTime`), and stands still when it rests or another computer has it. What
  is said of a Spec at work is the step of its plan that it is on, when its agent
  gave one, before the last thing that its supervisor did.
- The button of a dock is always seen whole (`ActionDock.foot`): what does not fit
  goes by above it, and the list under it ends where the dock begins. What was left
  empty for them to give holds nothing back: it is on the page of its Spec, and
  not in its dock.
- What only the computer can do says so, and has no button here: accepting a
  command, a branch without a remote that does not merge cleanly. What another
  computer delivered is merged there, and the row says which one.
- A sheet that launches something can be left while it does: it goes on, and if
  it did not go that is said at the foot of the screen.
- A chain is not launched while something they wrote is not in one of its Specs
  yet. A line under it says which Spec, and opens it.
- A row of Needs you says once what waits and why, with the words of the screen
  it opens. What can be decided with one press is on the row; a card that has to
  be read first only opens. The strip says nothing over the list that has it, nor
  over the Spec, plan or mission it speaks of.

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
- Letters grow as the phone is set to, also on a screen 320 wide: what stands
  beside the name of a row goes under it before a word breaks (`AppChoiceTile`).
  So does how a Spec, a rail or a chain stands, before it is cut (`NameAndState`).
- Bars: iOS 44 pt (52 with a status line), translucent `background` at 86 %
  with a 20 px backdrop blur and a 0.5 px hairline; Material 56 / 64.
- Touch targets ≥ 44 pt (iOS) / 48 dp (Android).

## Motion

- At rest nothing is painted. While an agent works only the halo of the message
  box and what is being written move: a message, a line of work or a card appears
  where it stays, and a blue dot is what works now.
- A card at the foot of the screen whose state is being looked at, and may become
  another one by itself, has the halo of the message box round it until that is
  known (`RunningHalo`, `ActionDock.looking`, `GestureFrame.looking`): what was
  delivered, while it is asked whether it can be merged or its checks run, and an
  Intent while it is read. Then the same card turns into what it is, in its place.
  What is only made sure of from time to time does not say so.
- The side menu follows the finger and settles with ease-out cubic (300 ms).
- Tab icons spring when selected; round buttons sink to 88 % under the finger.
  With a keyboard, Tab reaches them too and they get a 2 pt ring of `primary`;
  in a conversation, End goes to its end.
- Reduce Motion: no slides, springs or scaling; everything simply appears, words
  as they arrive. Lights stand still, and with nothing to draw nothing is drawn.

## Web specifics

`viewport-fit=cover` makes the browser report the safe-area insets;
`WebSafeArea` (`lib/core/device.dart`) hands them to Flutter, whose web engine
does not, so an installed web app keeps its composer and bars clear of the
home indicator and the status bar.

`web/index.html` makes the browser behave like an app: no page bounce or
pull-to-refresh, no pinch or double-tap zoom, no tap highlight or long-press
callout (text inputs keep native editing). The text is as large as the phone's
own, between 0.85 and 1.6 times.

For a screen reader the browser gets what a tooltip says and then the label, so
what has both is read twice. A `Tooltip` over something that already says its
name takes `excludeFromSemantics: true`.
