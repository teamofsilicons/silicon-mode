# Silicon Mode

Last updated: 2026-12-26

A native Mac app that turns a half-closed MacBook into a calm, animated status screen while your
coding agents work — and keeps it awake, locked and watched until you come back.

Each connected Silicon counts as one active agent, even with no ISI sessions. It stays **Connected**
until it disconnects. ISI questions and activity appear under the same Silicon.

With an active agent, tilt the lid below 75° and let go, or leave the Mac idle for 3 minutes. A 5-second countdown
appears before Silicon Mode opens with a face (Koi, Embers, Night Shift, Bounce, Desk or Orbit), live agent stats,
tail logs and questions you can answer. Any key, pointer or lid movement cancels the countdown. Esc
does too, without reaching the app you were in.

Tilt starts after 10 seconds without typing, pointer or lid movement (Settings → Silicon Mode). If you
keep using the Mac with the lid low, for example lying down, tilt waits for 3 idle minutes instead,
until you raise the lid or lower it at least 10° further. Neither trigger starts during detected calls,
meetings and video playback, and the waits start over when they end. The menu bar shows why it is
waiting. Manual entry always works.
Detection checks macOS display sleep requests and whether audio devices or a physical camera are in
use. It reads no audio, video or window titles. Apps that expose none of these signals can be missed.
Choose either trigger or both in Settings → Silicon Mode. Inactivity works without a lid sensor
and always requires an active agent. For the first minute, press Esc or click Turn Off to leave
without a PIN.
After that it locks. Closing the lid with an active agent triggers the alarm.

Unlock with a 6-digit PIN or Touch ID. Settings → Unlock lets you change the PIN with Touch ID
and add an optional recovery phrase. Choose **Forgot PIN?** on the keypad to set a new PIN with
a fingerprint or the previously saved phrase. The PIN and phrase are salted and hashed separately
in this Mac’s Keychain. They are independent of Silicon account sign-in.

To unlock without a keypress, enable **Settings → Unlock → Keep Touch ID ready while locked**.
After the grace period, rest your finger on Touch ID when the fingerprint appears beside Unlock.
If the request is cancelled, press any key to bring the fingerprint back. Click **Unlock**
at any time to open the usual unlock card and use your PIN.

Preview interface sounds in Settings → General and alerts in Settings → Panic.
Run `uv run scripts/make-sounds.py --report --check-player` to regenerate and test the original WAVs offline.

Download (notarized, macOS 26+): **https://mode.teamofsilicons.com/download** · Web app: https://mode.teamofsilicons.com/app

**Sign-in and sync are off for now.** Their backend was switched off on purpose in December 2026. The Mac app still works
on its own. See [`TODO.md`](TODO.md).

Spec: [`understanding.md`](understanding.md). Status and known gaps: [`docs/STATUS.md`](docs/STATUS.md).

## Repo layout

| Path | What |
|------|------|
| `apps/mac/` | macOS app (SwiftUI + AppKit, macOS 26+, xcodegen). `SiliconModeKit/` holds the testable core: mode engine, lid sensor, PIN vault, agent providers, hook server. |
| `apps/mac/Hook/` | `silicon-mode-hook`, the tiny helper agent hooks call (installed to `~/.silicon-mode/bin`). |
| `apps/ios/` | iPhone app (SwiftUI). |
| `apps/android/` | Android app (Kotlin + Compose). |
| `web/` | mode.teamofsilicons.com (Next.js static export on Vercel). |
| `backend/` | Silicon Cell `silicon-mode`: schema/RPC migrations, retention job, smoke test. |
| `shared/design/` | Design tokens + Allo font (Silicon Accounts look). |
| `docs/` | Research notes, backend contract, ecosystem problems log (`docs/PROBLEMS.md`). |
| `scripts/` | Mac release (sign + notarize + DMG), phone builds, sound synthesis, and `smctl` to drive a debug build. |

Each main folder has its own README: [Mac](apps/mac/README.md), [iPhone](apps/ios/README.md),
[Android](apps/android/README.md), [website](web/README.md) and [backend](backend/README.md).
When you change code in a folder, update its README and its "Last updated" date.

## Mac app

```bash
cd apps/mac && xcodegen generate
xcodebuild -project SiliconMode.xcodeproj -scheme SiliconMode -configuration Debug -derivedDataPath build/dd build
open "build/dd/Build/Products/Debug/Silicon Mode.app"
```

Tests: `cd apps/mac/SiliconModeKit && swift test`.

### Preview the six faces

Open the generated Xcode project and run the **SiliconFaceStudio** scheme for an independent preview.
Its simulated sessions use the same Metal scenes, provider marks and question cards as the overlay.
The preview runs without installing hooks or turning on the lock screen.

**Play demo** cycles through requests, completed jobs and errors. **Tour** changes scenes every ten
seconds. Use both together or choose individual events and agents. Press **⌘K** to hide the controls
and click the scene to bring them back. Audio starts muted.

The app keeps existing Clock, Chomp and 30 fps preferences. New settings use 60 fps.
See the [scene renderer](docs/FACE-RENDERING.md) and [provider marks](apps/mac/App/Resources/Logos/SOURCES.md).

To check scenes offscreen, pass `--snapshot scene-orbit-active /tmp/orbit.png 3008 1692 --time 1.5`
to the Silicon Mode executable. Snapshots use 2× scale. Replace `orbit` with `koi`, `embers`,
`night-shift`, `bounce` or `desk`. Other fixtures include `empty`, `solo`, `busy`, `identities`
and `crowd`. Use `--snapshot scene-benchmark 6016 3384 360` for offscreen GPU times with six agents.
These exclude presentation, compositing, UI layout and label uploads.

### Debug commands

Without tilting the lid (debug builds):

```bash
# simulate a lid angle, enter now, unlock, pick a face, dump state to ~/Library/Application Support/Silicon Mode/debug-state.json
swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("ai.tos.mode.debug"), object: "angle=60", deliverImmediately: true)'
```

A simulated angle follows the same rules, so leave the keyboard and pointer alone for 10 seconds.

Commands: `angle=<deg>|angle=off`, `enter`, `cancel`, `turnoff`, `unlock=<pin>`, `face=<id>`, `unlockui`, `dump`.
Headless view renders: `"Silicon Mode.app/Contents/MacOS/Silicon Mode" --snapshot list`.

Release: `scripts/release-mac.sh` (Developer ID + notarization via the `peek-notary` profile).

## How the pieces talk

```
agents (Claude Code, Codex, opencode, pi, Hermes, OpenClaw, Antigravity, Silicons …)
   │  transcripts / registries / local APIs (read-only)        hooks → silicon-mode-hook → unix socket
   ▼                                                                   ▼
SiliconModeKit.AgentHub ──────────────► AppModel ◄────────── HookServer (holds permission prompts)
                                          │  ▲
                lid sensor (IOKit HID) ───┘  │ answers (menu bar / overlay / phone / web)
                                          ▼  │
                               CloudSync ⇄ Silicon Cell (push_batch, realtime answers)
                                                 ▲
                                    web app · iPhone · Android
```
