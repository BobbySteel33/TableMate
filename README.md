# Table Mate ♠️♣️♥️♦️
### Live Poker Session Tracker for iPhone (SwiftUI + SwiftData)

**Table Mate** is a live poker session tracker designed for live cash players ($1/$2 NLH, etc.) playing 3–6 hour sessions. Instead of struggling to reconstruct hands from memory hours later, Table Mate checks in with you while you play at the table via scheduled notifications.

---

## 🎯 The Core Loop

1. **Start a session**: Set venue (e.g. `PBKC`), stakes (e.g. `$1/$2 NLH`), buy-in (e.g. `$200`), check-in interval (default 20 min), and planned length (default 6h).
2. **Scheduled Local Notifications**: Table Mate schedules notifications up front with iOS (`UNUserNotificationCenter`) for the whole session (e.g. 18 notifications for a 6-hour session).
   - **No background timers**: iOS pauses/kills apps in the background; a background timer is unreliable. Local notifications scheduled with iOS fire reliably even if the app is closed.
   - **Comfortably within the iOS 64 pending notification limit**: 18 notifications < 64 limit.
   - **No SMS, no external servers, no accounts, no tracking**: 100% private, on-device SwiftData persistence.
3. **10-Second Check-ins**: When a notification arrives, tap to open the Check-in Sheet. Big tap targets for one-handed use at the table:
   - Did you VPIP? (Yes / No)
   - Did you raise preflop (PFR)? (Yes / No)
   - Outcome: **Won** / **Lost** / **Whiffed** / **Won preflop** (or split pot)
   - Hand tag: quick picks (`KK 3-bet SB`, `87s CO`, `54o bluff`, etc.) or short text
   - Mental state: Feeling Good, Focused / Sharp, Patient / Calm, Bored / Restless, Tilted / Frustrated, Fatigued / Tired
4. **Breaks (Pause & Resume)**:
   - **Pause**: Cancels all remaining scheduled prompts.
   - **Resume**: Reschedules remaining prompts restarting the 20-minute interval from the resume time.
5. **End Session & Summary**:
   - Enter final cash-out amount.
   - Remaining notifications are cancelled immediately.
   - Displays session net, VPIP %, PFR %, hands won/lost/whiffed, and mental state timeline.
   - Automatically updates running totals across all sessions.

---

## 📱 Screens (Version 1)

1. **Home / Sessions List**:
   - Running totals at the top: Total In ($3,400), Total Out ($4,632), Net Profit (+$1,232 ↑), Session count (11), Hand count (142), Overall VPIP/PFR.
   - Active session quick-resume banner.
   - List of past sessions with date, venue, net profit/loss, and hand count.
   - "START NEW SESSION" button.
2. **New Session / Setup** *(Mockup 1)*:
   - Venue, Game, Buy-in, Check-in interval (20 min default / 30 min), Planned length (6h default).
   - Info callout: `"18 check-ins will be scheduled. Check-ins will arrive every 20 min during this live session"`.
   - Notification permission check with direct Settings prompt if disabled.
   - Big green `"START SESSION"` button.
3. **Live Session** *(Mockup 3)*:
   - Live elapsed time (`3h 20m`) and next check-in countdown (`in 8m`) computed from wall-clock time.
   - Buy-in / Cash-out card with `"Break Even • $0"` / Profit badge.
   - Big Performance stats: **VPIP** (large count & %) and **PFR** (large count & %).
   - Hands logged pills: `✓ Won`, `✕ Lost`, `— Whiffed` plus dealt estimate (`~30 hands/hour`).
   - Recent hands list with card suits and action notes.
   - Bottom actions: `Pause` / `Resume` and `End Session`, plus quick `Log Hand`.
4. **Check-in Sheet** *(Mockup 2)*:
   - Header: `"Check-in #N — HH:MM"`, elapsed time, game stakes.
   - Did you VPIP? (Yes / No) & Raise preflop? (Yes / No).
   - Outcome 2x2 grid: **Won**, **Lost**, **Whiffed**, **Won preflop**, plus **Split pot**.
   - Hand tag with quick-pick chips (`KK 3-bet SB`, etc.).
   - Mental state tap-selection (Feeling Good, Focused/Sharp, Patient/Calm, etc.).
   - Big `"✓ Save Check-in"` button.
5. **Session Summary** *(Mockup 4)*:
   - `"Session Complete"` with venue, game, date, and Net profit badge.
   - Cash-out input field.
   - "This Session" breakdown: In, Out, Net.
   - "Hands Played" breakdown: Won/Lost/Whiffed counts, VPIP %, PFR %, time played.
   - Mental state timeline showing emotional progression across check-ins.
   - "Running Totals" across all sessions.
   - `"New Session"` and `"View History"` buttons.

---

## 🗄 Data Model (SwiftData)

- **`Session`**: `id`, `date`, `venue`, `game`, `buyIn`, `cashOut`, `plannedLengthMinutes`, `checkInIntervalMinutes`, `status` (`active` / `paused` / `ended`), `createdAt`, `pausedAt`, `totalPausedSeconds`, `endedAt`, `checkIns`, `hands`.
  - *Derived*: hands count, VPIP count & %, PFR count & %, won / lost / whiffed / wonPreflop counts, net (`cashOut - buyIn`), hands dealt estimate (~30/hr).
- **`CheckIn`**: `id`, `sessionId`, `number`, `scheduledAt`, `answeredAt`, `mentalState`, `session`, `hands`.
- **`Hand`**: `id`, `sessionId`, `checkInId`, `tag`, `vpip` (`Bool`), `pfr` (`Bool`), `outcome` (`won`, `lost`, `whiffed`, `wonPreflop`, or `nil`), `isSplit` (`Bool`), `createdAt`, `session`, `checkIn`.

### Seeded Preview Data
Pre-populated with the exact sample dataset:
- **Session 16** (Sat Nov 28, 2026, PBKC $1/$2): $200 in, $200 out, break even $0, 3h 20m played, 13 hands (8 won / 1 lost / 4 whiffed, 4 won preflop), VPIP 13 (13.0%), PFR 8 (8.0%), ~100 dealt. Sample hand tags: `"KK 3-bet SB — won preflop"`, `"87s CO — won $67 pot"`, `"54o bluff"`.
- **Running totals across 11 sessions**: $3,400 in, $4,632 out, **+$1,232 profit**, 142 hands.

---

## 🛠 Running in Xcode

1. Open `TableMate/TableMate.xcodeproj` in Xcode 15 or 16 on macOS.
2. Select an iOS 17+ Simulator (e.g. iPhone 15 Pro, iPhone 16) or a connected iPhone.
3. Press **Cmd + R** to build and run.
4. On first launch, tap **"Start Session"** and grant notification permissions when prompted.
