# Mac app

Last updated: 2026-12-26

Silicon Mode for the Mac: a menu bar app for macOS 26 or newer, written in SwiftUI and AppKit. It watches the coding agents on this Mac, and turns the screen into a locked status display when you tilt the lid or step away.

| Path | What it is |
| --- | --- |
| `App/Sources/` | The app: windows, menu bar, overlay, faces, settings and sync. |
| `App/Resources/` | Fonts, sounds, logos and the asset catalog. |
| `SiliconModeKit/` | A Swift package with everything that can be tested without a screen: the mode rules, lid sensor, PIN, agent readers and hook server. |
| `Hook/` | `silicon-mode-hook`, the small helper that agents run. |
| `Studio/` | Silicon Face Studio, a separate viewer for designing faces. It is never shipped inside the app. |
| `project.yml` | The project definition. `xcodegen` turns it into an Xcode project, which is not in git. |

## How it works

1. `App/Sources/App/AppModel.swift` is the centre. It owns all state and connects everything below.
2. **Agents.** Every 2 seconds `AgentHub` asks each provider in `SiliconModeKit/…/Agents/Providers/` what its agents are doing. Providers read files, local databases and local addresses.
3. **Questions.** An agent's hook runs `silicon-mode-hook`, which passes the prompt to `HookServer` through a local socket and waits for the answer.
4. **Mode.** `ModeEngine` receives lid angles, idle time and agent counts, and decides when to count down, enter, lock or sound the alarm. It has no side effects, so its tests cover the rules.
5. **Screen.** `OverlayController` shows the face, questions and unlock card on every display. The faces in `App/Sources/Faces/` are drawn with Metal.
6. **Sync.** If someone is signed in, `CloudSync` sends the status to the backend and applies answers from other devices.

## Run and test

```sh
cd apps/mac && xcodegen generate
xcodebuild -project SiliconMode.xcodeproj -scheme SiliconMode -configuration Debug -derivedDataPath build/dd build
open "build/dd/Build/Products/Debug/Silicon Mode.app"
```

```sh
cd apps/mac/SiliconModeKit && swift test
```

`scripts/smctl` drives a running debug build, for example `scripts/smctl angle=60` to imitate the lid. `scripts/release-mac.sh` signs, notarizes and packages a release. It needs the team's signing certificate.

## Settings and addresses

- `SiliconModeKit/…/ModeSettings.swift` lists every setting with its default.
- `App/Sources/Sync/CellConfig.swift` holds the backend address, its public key and the sign-in addresses.
- The version is `MARKETING_VERSION` in `project.yml`.

## Where data is kept

| Data | Place |
| --- | --- |
| Settings, usage history, sync record | `~/Library/Application Support/Silicon Mode/` |
| Hook helper and its socket | `~/.silicon-mode/` |
| PIN, recovery phrase (hashed) and sign-in | The Mac's Keychain |

## Things that surprise people

- **Sign-in and sync do not work now**, because the backend is off. See [`TODO.md`](../../TODO.md). Everything else works without an account.
- Agents keep using the helper in `~/.silicon-mode/bin`, not the one inside the app. The app copies it there when it starts.
- If the app is not running, the helper exits quietly and the agent carries on as if it had no hook.
- Installing hooks edits the agent's own configuration. The app saves a backup first and removes only its own entries.
- `SILICON_LIVE=1 swift test --filter CoreLiveTests` reads the real agents on your Mac. The normal tests do not.
- The scheme `silicon-mode-hook` builds only the helper. Use `SiliconMode` for the app.
