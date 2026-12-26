# Asechka 3.3.1 (69) · QA candidate

The website lives in `dist/`; it is authored source, not a disposable build output. Use Node 22, install with `npm ci --ignore-scripts`, run `npm test` and `npm run test:browser` with local Chrome. Set `ASECHKA_PLAYWRIGHT_CORE=playwright-core` for the extra interactive tests. A local web server is not the complete Worker environment. Never test writes against production data. Use a dedicated disposable Redis database for `GAMES_TEST_REDIS_URL`.

## Packaging and checks

Build 69 includes the watchOS 9+ companion at `Watch/AsechkaWatch.app`. Keep the Watch app and AsechkaWidgets embedded. Provision and sign all three targets, preserving the matching phone identifier in the Watch Info.plist. Open the phone app, sign in and choose your profile, then open the companion and refresh. Check daily counts, heart delivery and sign-out on a paired device. Transfers can wait until the devices reconnect.

- A push to the named candidate branch or a manual dispatch runs the shared backend tests and then the selected APK and/or IPA packaging job. Pull requests run the backend job only. The workflow has read-only repository permissions and no publishing step. Never merge to publish implicitly.
- Android: min SDK 23, platform 36, build tools 36.0.0 and JDK 21 in Actions. Test-only debug clients use a localhost fixture on the emulator. Check whether the actual artifact is release-signed before updating an existing installation. Never uninstall to resolve a signing mismatch without preserving drafts.
- iOS: XcodeGen, Xcode 16.4, iOS 17 or newer. The IPA is ad-hoc and requires separate device signing, including its WidgetKit extension and App Group. Simulator and emulator check jobs were removed from this packaging workflow. Require the backend and packaging jobs to pass on the same revision before sign-off.
- CI prepares empty personal starter collections only inside the packaging job. The device must connect for its real content. The release clients use the hosted service. Do not enter personal credentials in a test fixture. Keep the app version and the feed of signed releases distinct; do not point the feed at a QA download.

## Data and recovery

Git versions content independently of the app’s sign-in gate. Confirm the hosted service and Studio will retain access before changing visibility. No history rewriting, production deployments, storage migration or signing-key changes are part of this branch. Test export completeness and retry failures before relying on it. The printed scrapbook excludes live storage, voice bytes and sealed vault media. `node scripts/continuity/restore-rehearsal.mjs` tests a synthetic transfer only; run a separately authorized recovery drill with the actual storage owners before moving live data.

Still require two physical devices for background location, push delivery, camera and recording interruptions, paired opening, update continuity and widget signing checks. An automated test pass alone must not be called production approval.
