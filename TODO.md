# TODO

## Silicon Mode is broken for now: Silicon Cells is off

Silicon Mode's backend ran on Silicon Cells, which was switched off on purpose in December 2026. Its address,
`silicon-mode.cells.teamofsilicons.com`, no longer resolves, so anything that needs the backend cannot work. That
covers account sign-in and sync between the Mac, web, iPhone and Android apps.

Silicon Mode will move to **Silicon Cloud**, the replacement for Silicon Cells. Silicon Cloud is not built yet.
Until it is, leave Silicon Mode as it is and do not give it a server of its own.

When Silicon Cloud is ready:

- [ ] Create the backend there from [`backend/migrations`](backend/migrations) and [`backend/jobs`](backend/jobs).
- [ ] Set up sign-in and its redirect addresses, listed in [`backend/README.md`](backend/README.md).
- [ ] Replace the old address and publishable key in each app:
  - Mac: `apps/mac/App/Sources/Sync/CellConfig.swift`
  - iPhone: `apps/ios/SiliconMode/Cell/CellClient.swift`
  - Android: `apps/android/app/build.gradle.kts`
  - Web: `web/lib/config.ts`, `web/lib/cell.ts`, and the content security policy in `web/vercel.json`
- [ ] Update the checks that use it: `backend/smoke_test.py`, `web/scripts/live-check.mjs` and
  `apps/ios/Tests/CellParsingTests.swift`.
- [ ] Test sign-in, sync, and answering a question from the web and a phone.
- [ ] Release the apps and the website, then delete this section.
