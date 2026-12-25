# iPhone app

Last updated: 2026-12-26

Silicon Mode for iPhone, written in SwiftUI for iOS 26 or newer. It shows what your Macs and their agents are doing, lets you answer questions, and draws your usage patterns. It runs no agents itself.

**Only the demo works now**, because the backend is off. See [`TODO.md`](../../TODO.md).

## How it works

1. `SignIn.swift` opens the backend's sign-in page. The website's `/auth/ios` page sends the session back to the app through the `ai.tos.mode://` link.
2. `CellClient.swift` keeps the session in the Keychain, renews it, and makes every call to the backend.
3. `AppStore.swift` loads your Macs, then the chosen Mac's agents, log lines and questions. All screens read from it.
4. `Realtime.swift` keeps a live connection while the app is open, and starts again from where it stopped.
5. When you answer a question, the backend passes it to the Mac. The card shows whether the Mac applied it or someone answered first.

| Path | What it is |
| --- | --- |
| `SiliconMode/App/` | App start, `AppStore`, usage numbers and demo data. |
| `SiliconMode/Cell/` | Sign-in, backend calls, live updates and row types. |
| `SiliconMode/Screens/` | Sign-in, Now, Patterns and Settings. |
| `SiliconMode/Design/` | Colours, type and shared pieces. |
| `Tests/`, `UITests/` | Unit tests, and end-to-end checks that need the live backend. |
| `project.yml` | The project definition for `xcodegen`. |

## Run and test

```sh
cd apps/ios && xcodegen generate
xcodebuild -project SiliconModeIOS.xcodeproj -scheme SiliconMode \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath build/dd build
```

For the unit tests, replace the last `build` with `test -only-testing:SiliconModeTests`.

To see the app without a backend, start it with the launch argument `-SMDemo YES`. [`docs/IOS.md`](../../docs/IOS.md) lists the other arguments.

`scripts/build-mobile.sh ios` makes a build for the team's registered iPhones. The app is not in the App Store.

## Settings and addresses

The backend address, its public key and the website address are at the top of `SiliconMode/Cell/CellClient.swift`. The version is in `project.yml`.

## Where data is kept

The session is in the iPhone's Keychain. The chosen Mac and profile are in the app's preferences. Everything else is read from the backend each time.

## Things that surprise people

- The font comes from `shared/design/fonts`, so this folder does not build on its own outside the repo.
- Each renewal token works once. Two apps that share a session sign each other out.
- The UI tests change real data. Use a throwaway Mac.
