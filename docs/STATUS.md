# Silicon Mode — status

Last updated: 2026-12-26

**The backend is switched off.** It ran on Silicon Cells, which was turned off on purpose in December 2026. Sign-in,
sync, the dashboard and answering from a phone do not work until Silicon Mode moves to Silicon Cloud, which is not built
yet. The Mac app works on its own, without an account. [`TODO.md`](../TODO.md) has the steps for the move.

The website offers Mac app 0.1.10. `main` has 0.1.11, which is not released.

## What exists

| Piece | Where | State |
|---|---|---|
| Mac app | `apps/mac` (menu bar app, macOS 26+) | Built, signed + notarized DMG (`dist/`), tested end-to-end on this MacBook Pro (M1 Pro, real lid sensor) |
| Backend | Silicon Cell `silicon-mode` (`backend/`) | **Off since December 2026**; its address no longer resolves. The repo keeps the schema, access rules, functions and the 15-minute cleanup job |
| Accounts app | Draft Silicon App `silicon-mode` | Sign-in was configured (email, Google, Apple, passkey; public client; redirects). Not usable while the backend is off |
| Web | https://mode.teamofsilicons.com (`web/`, Vercel) | Landing page, `/download` and the demo at `/app?demo` work. The dashboard (`/app`) and sign-in need the backend |
| iPhone app | `apps/ios` (SwiftUI, iOS 26) | Verified in the simulator in November 2026, while the backend was on; only the demo works now. Device build (dev-signed IPA, `scripts/build-mobile.sh ios`) made 2026-11-28; not yet run on a real phone |
| Android app | `apps/android` (Kotlin/Compose) | Verified on the emulator in November 2026, while the backend was on; it stops at sign-in now. Signed release APK + AAB (`scripts/build-mobile.sh android`) made 2026-11-28; not yet run on a real phone |
| Ecosystem fixes | `docs/PROBLEMS.md` | 14 problems logged; PRs teamofsilicons/silicon-cells#2, #3, #4 are still open, and that repo is archived |

## Try it

1. Open the DMG from `dist/` (or https://mode.teamofsilicons.com/download), drag to Applications, open.
2. Onboarding: set a 6-digit PIN, optionally Touch ID, connect agents (installs Claude Code / Codex hooks
   into your config — with a backup, reversible from Settings → Agents), pick a face.
3. While an agent works, tilt the lid below 75° and let go for ten seconds, or leave the Mac idle for three minutes. The default countdown lasts five seconds; any input cancels it. ⌃⌥S enters right away, and Esc leaves during the first minute.
4. Menu bar icon → agents, questions you can answer, pause, Stats, Settings.
5. Settings → Account → sign in to sync to the phone/web apps (does not work while the backend is off).

## Verified on this Mac (real screen, not mocks)

The two cloud checks below were made in November 2026, while the backend was on.

- Lid angle read live (IOKit HID, 30 Hz); countdown with real progressive blur over the menu bar and notch;
  blur-fade entry and exit; faces.
- Grace minute (turn off without PIN) → lock; turn-off refused when locked; wrong PIN counted; right PIN
  through the keypad exits; auto-entry disarmed until the lid is back up for a minute.
- Kiosk: menu bar + Dock hidden, ⌘-Tab blocked; another app stealing focus is reverted within ~0.3 s;
  `kill -9` while locked → the guard relaunches straight back into the lock.
- Panic on a fast lid close while agents run (strobe + alarm); ends on reopening.
- Claude Code permission prompt → shown in menu bar / overlay → Allow / Deny delivered back to the agent.
- Same prompt answered remotely via the cloud (`answer_question`, as phone/web do) → applied on the Mac in ~1 s.
- Headless `claude -p` prompts are never held unless Silicon Mode is on (no multi-hour hangs).
- Cloud sync: device, status, sessions, tail events, questions, usage buckets.
- Adversarial review: 42 confirmed findings across lock, hooks, providers, sync, crash-safety, web and
  mobile — all fixed (see `docs/review/*.md`); 141 Kit unit tests, web 27 tests.

## 0.1.6 (Mac)

- Koi, Embers, Night Shift, Bounce, Desk and Orbit render in Metal. Existing Clock, Chomp and frame rate preferences still work. See [Face rendering](FACE-RENDERING.md) for the preview and motion tests.
- With an agent working, Silicon Mode can start after three minutes of inactivity. Choose lid tilt, inactivity or both in Settings. Typing or moving the pointer cancels an inactivity countdown.
- Change a forgotten PIN with Touch ID or a recovery phrase set up in advance. Settings → Unlock manages both options.
- New sounds for entry, the countdown, questions, PIN input, unlocking and alarms. The previews include the updated Antigravity mark.
- The universal Mac app and DMG are signed and notarized. All 263 Mac tests and 27 web tests passed. All six faces rendered from the packaged app.

## 0.1.5 (Mac)

- **Menu bar icon toggles again.** A second click on the icon left the card open: on macOS 27 the
  menu bar draws status items itself, so the outside-click monitors closed the card on the icon's
  mouse-down and the icon's action then reopened it. That action now counts as the same click.
  Verified by clicking the icon on this Mac.

## 0.1.4 (Mac)

- **Touch ID unlock starts on its own.** With "Open the lock screen on Touch ID" on, the card opened
  on "Touch ID paused" and needed a click on the ring first: an embedded Touch ID evaluation started
  while the card is still fading in is cancelled by the system within ~30 ms (-4). Each attempt now
  waits for the card (or the PIN → Touch ID switch) to settle, and one the system cancels right away
  is re-armed automatically. Verified with a real finger.

## 0.1.3 (Mac)

- **Entering and leaving** is a plain blur-fade: the desktop blurs, the night base fades in over
  it, the face resolves out of a soft blur, then the furniture rises in; leaving plays it back. It
  runs on Core Animation, so work on the main thread at entry can't make it skip (checked with
  screen recordings: steady 16–25 ms frames). The NameDrop shockwave and implode shaders are gone,
  and with them the ghosting. Leaving no longer adds every other session to the face as it fades.
- **Countdown**: just the number, changing once a second with a soft blur crossfade (no ring,
  ripple or bounce). The overlay windows were at the floating level (3), under the menu bar, because
  `isFloatingPanel` was set after the level; they are now where they were meant to be (countdown
  999, Silicon Mode 1000), so the blur covers the menu bar and notch. The strip's variable blur also
  stays in place now (growing the strip from nothing rebuilt its layers and dropped it).
- **A real Mac window**: resizable main window with a native sidebar and toolbar (status and
  "Enter Silicon Mode"), a full menu bar (About, Settings ⌘,, panes on ⌘1…⌘8, a Mode menu with
  enter/pause/toggles, Window and Help items), Dock menu and reopen.
- **Trigger angle**: drag the threshold line on the gauge (snaps to whole degrees, light pull to
  multiples of 5, haptics, arrow keys), or "Set with your lid…": hold the Mac where it should
  start and it captures the angle once the lid is still. Auto-entry is held off while capturing.
- **Face furniture editor**: drag pieces in the preview to another corner or position (they snap,
  with a drop gap); click an empty corner (or the + at a stack's end) to choose what goes there.

## 0.1.2 (Mac)

- **T3 Code** threads are detected (T3 runs Antigravity, Codex, Claude… itself, so they were
  invisible before): read-only from `~/.t3/userdata/statev2.sqlite`, shown as "‹thread› · ‹agent›",
  working while a run is live, needs-you while it waits (answered in T3), with its recent steps as
  log lines. The native sessions T3 drives are not listed twice. Checked against a live
  T3 → Antigravity run.

## 0.1.1 (Mac)

- **Face furniture**: everything on top of the face is a piece the user places in a corner, like a
  home screen: agents, logs (a tab per agent, every line since entry, scrollable, minimisable),
  clocks (digital, analog, words), system activity. All on Liquid Glass. The eye button hides
  them all.
- **Questions** is the one piece that always stays: it can be moved to any corner but not removed,
  takes no room until an agent asks something, and still shows with the furniture hidden.
- **Faces never show questions** (no "?" signs, blocks or badges, no question text): an agent waiting
  on you is drawn as a quiet, paused agent; the question is answered on its card.
- PIN is the default unlock; the agent list shows only active agents and those finished since entry;
  panic never re-baselines upward and, entered above the trigger angle, needs 30 % below it.
- Silicons show as one row with their profile photo and the TOS mark.
- **CPU**: ~38 % → ~17–25 % of one core in Silicon Mode (face and furniture are separate layers, calm
  scenes drop to 20 fps). **Memory**: a glyph-cache leak in the lid-angle readout (~18 MB/min) is
  fixed, and the same animated-digit pattern removed everywhere.
- Overlay layers are prewarmed and reused, so entry and exit don't rebuild them (the exit freeze is gone).
- QA demo agents (`smctl demo=…`, debug builds only) are UI only: never synced, counted or answered
  for real.
- Verified: 245 Kit tests; six on/off cycles across all five faces (one with a demo question) in one
  launch, each active in ~1 s with the overlay on screen and fully gone after turning off.

## Not verified / known gaps

- **⌃⌥S** physically pressed (registered via Carbon; no Accessibility permission needed).
- **Real browser sign-in** on Mac/web/phones (needs a person at Silicon Accounts); every hop after the
  browser was tested with a real si:tos session.
- **Memory** grew ~100 MB/hour in Silicon Mode before 0.1.3, because the entrance effect kept an offscreen
  render pass alive. 0.1.3 replaced that effect, and no newer measurement is recorded. The unmerged fix for
  the old effect is kept as the tag `archive/r3-face`.
- **Phase 2 polish** not done on purpose: faces moving around the furniture (an early version is
  in the tag `archive/r3-face`), finer visual details. Getting everything working reliably came first.
- The countdown digits were not seen live with a real lid tilt in this round.
- **Push notifications** to phones (needs APNs/FCM + a cell trigger) — not built.
- **Marketplace faces / local silicon** — out of scope for tonight (spec says later).
- Phone apps not yet run on real devices (device builds are in `dist/`, see `docs/IOS.md` / `docs/ANDROID.md`).
  iOS App Store / TestFlight upload is not set up (needs an App Store Connect app record); the Android
  release key exists but nothing is on Play. The release key's fingerprint is in `assetlinks.json` but
  the web app has not been redeployed since.

## Decisions for you

1. **Interface listing**: the spec asks for an Interface "which doesn't use any silicon app". Accounts
   requires ≥1 app for non-trusted interfaces and Cells needs a linked app for user sessions, so a draft
   app `silicon-mode` exists. Listing on interfaces.teamofsilicons.com must be done by c:shubham in the
   Developer site (no CLI; Silicons can't). Request `trusted` later to drop the app.
2. **Code hosting**: public at https://github.com/teamofsilicons/silicon-mode. Before publishing, the
   history was scanned (gitleaks + exact match against every stored secret: none present) and local
   machine details (paths, account ids, IP) were scrubbed from all commits.
3. **Secrets** are in `~/.silicon-mode-secrets/` (0600): app secret, cell secret key, DB password
   (rotated once tonight because it appeared in a log).
