# Android app

Last updated: 2026-12-26

Silicon Mode for Android 8 or newer, written in Kotlin with Jetpack Compose. It does the same job as the iPhone app: it shows your Macs and their agents, lets you answer questions, and draws your usage patterns.

**Sign-in does not work now**, because the backend is off, so the app stops at the sign-in screen. See [`TODO.md`](../../TODO.md).

## How it works

Everything is under `app/src/main/java/ai/tos/mode/`.

1. `ModeApplication.kt` creates the app's long-lived objects and tells them when the app opens or closes.
2. `auth/SignIn.kt` opens the backend's sign-in page in a browser tab. The website's `/auth/android` page sends the session back to the app.
3. `data/CellClient.kt` makes every backend call and renews the session. `data/SessionStore.kt` keeps it encrypted.
4. `data/ModeRepository.kt` loads your Macs, agents, log lines and questions. `data/Realtime.kt` adds live changes.
5. The screens in `ui/` show what the repository holds. `ui/AppRoot.kt` chooses the screen.

## Run and test

```sh
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
export ANDROID_HOME=~/Library/Android/sdk
cd apps/android
./gradlew testDebugUnitTest
./gradlew assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

The tests run on the computer without a phone or a backend. `scripts/build-mobile.sh android` runs them and makes the signed release files. The app is not in the Play Store.

## Settings and addresses

- The `buildConfigField` lines in `app/build.gradle.kts` hold the backend address, its public key and the sign-in address. The version is in the same file.
- `SILICON_MODE_ANDROID_KEYSTORE_PATH`, `SILICON_MODE_ANDROID_KEY_ALIAS`, `SILICON_MODE_ANDROID_KEYSTORE_PASSWORD` and `SILICON_MODE_ANDROID_KEY_PASSWORD` sign a release. Without them, the release build is unsigned.

## Where data is kept

The session is in the app's private storage, encrypted with a key in the Android Keystore. Appearance, the chosen Mac and an install ID are in normal preferences. Everything else is read from the backend.

## Things that surprise people

- The font is copied from `shared/design/fonts` during the build, so keep this folder inside the repo.
- Release builds accept a sign-in only within 15 minutes of tapping the button. This stops a link from signing you in to someone else's account.
- Debug and release builds have different signatures. Uninstall one before installing the other.
- Losing the release key means the app can no longer be updated in place. It is on the build Mac, not in the repo.

[`docs/ANDROID.md`](../../docs/ANDROID.md) has the details.
