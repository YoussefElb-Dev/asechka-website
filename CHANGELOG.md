# Changelog

All notable releases for Asechka (Web, Cloudflare Worker, iPhone, and Android).

## [3.3.1] - Candidate

- Expanded the embedded Apple Watch companion with the classic heart-led action, live heart and streak status, partner mood/status, pinned note, independent signed heart sending and clearer phone-link feedback.
- Restored the earlier heart-led Home presentation across web, iPhone and Android, including the classic heart capsule, visible heart controls and floating heart feedback. Kept the newer sync, retry, accessibility, Date Night and backup behavior underneath the restored UI.
- Removed dark mode everywhere: the web theme toggle and Dark Lavender stylesheet rules, the iOS Appearance setting (the app is always light), and Android forced-dark. One soft blue/lavender look on every screen.
- Repair the Home letter and motion controls, phone-width layouts and search destinations. Keep pending changes visible and preserve the daily question across reconnects.
- Improve native digest, rating and accessibility feedback. Package without personal starter collections or the saved photo directory.
- Prevent duplicate notification on a retried save; make missing backup sections explicit. Keepsake exports are not full disaster-recovery images.
- Separate validation and QA packaging from publishing. A package is not a device test.

## [3.3.0] - 2026-12-10

### New Together Features (Web, iPhone & Android)
- Added private encrypted Voice Notes (15-60s) inside our Love Jar with instant recording, playback, and listened badges.
- Added Shared Date Night & Watchlist with a Tonight Spinner and dual 1-5 star ratings.
- Added a Home "Since you were last here" digest and Monthly Recap card celebrating hearts, Q&A days, notes, and completed dates.
- Added Cozy Mini-Games (Photo Memory Match from our album, How Well Do You Know Us quiz, and Wordle Duel) plus a live room scoreboard.
- Upgraded Daily Questions with a deterministic non-repeating shuffled cycle, custom partner-written questions, and full past answers archive.

### Polish, Push & Reliability
- Expanded real-time Web Push & native alerts across Camera rolls, Time Vault, Song of the Moment, Memories, Voice Notes, Custom Prompts, and Date Spins, plus native device registration on `/api/push`.
- Upgraded PWA offline support (`asechka-shell-v330` network-first HTML fallback), Global Search (30s TTL, manual refresh, Film Roll/Date Ideas/Voice Notes/Prompt archive coverage, deep-link highlight), and added a Printable Scrapbook view (`/api/backup?format=scrapbook`).
- Modularized Android UI screens (`VoiceNotesDialog`, `DateNightSection`, `CozyGamesDialog`, `TranslatorTab`) and kept verified v1/v2/v3 APK installer compatibility.

## [3.2.2] - 2026-12-06

### Android Installer Compatibility
- Disabled R8 code/resource shrinking on Android release builds so AGP 8.13 does not strip `type id=1` (`color`) into `?1` in `resources.arsc`, fixing "There was a problem parsing the package" on Android installers.

## [3.2.1] - 2026-12-06

### Performance & Reliability
- Stabilized `ETag` / `If-None-Match` (`304 Not Modified`) polling on `/api/together` across Android, iOS, and backend so unchanged refreshes skip redundant JSON transfers and encrypted snapshot writes.
- Added fast cache existence checks and bounded 3-way parallel media prefetching on both Android (`ApiClient.prefetchMedia`) and iOS (`UniverseStore.prefetch`).
- Added strict `checkedMessages()` schema validation and automatic 500-entry closed-message history capping (preserving Love Jar notes), plus removed the `inputmode="numeric"` login format hint.

## [3.2.0] - 2026-12-05

### Security & Infrastructure
- Replaced the static iOS widget header with signed, revocable 90-day `X-Asechka-Widget-Token` credentials issued on authenticated sync.
- Fixed real-time WebSocket live sync broadcasts in `StateStoreDO.kvCas` for `:hot` and `asechka:snapshot:` writes.
- Added atomic Durable Object fixed-window rate limiting (`incrWindow`) for login and translation endpoints.
- Separated `DATA_ENCRYPTION_KEY` (with zero-downtime `DATA_ENCRYPTION_KEY_PREVIOUS` rotation) from `SESSION_SECRET`, maintaining full backward compatibility.
- Added `Content-Security-Policy`, `Strict-Transport-Security`, and `Permissions-Policy` response headers.
- Added sliding session cookie renewal, optional per-person passwords (`SITE_PASSWORD_ASNAT` / `SITE_PASSWORD_YOUSSEF`), and configurable `GEMINI_MODELS`.
- Added `/api/health`, `/api/backup` full JSON keepsake archive export, structured redacting logging, and `wrangler.jsonc` `staging` environment.
- Added zero-dependency free Web Push (RFC 8292 VAPID + RFC 8291 `aes128gcm`) via `/api/push`.

### Web & PWA
- Added full PWA support (`manifest.webmanifest`, `sw.js` static shell caching & Web Push notifications).
- Added Dark Lavender theme toggle, Cmd/Ctrl+K Global Search across all collections, logout localStorage cleanup, and Keepsake backup download.
- Added real-time Web Games (`/games.html`) for all 7 authoritative games over WebSockets.
- Fixed head-of-line blocking in the web offline outbox and added two-stage translation progress.

### Mobile (iOS & Android)
- iOS: Added Dark Lavender appearance mode, interactive Home Screen quick-heart widget intent (`SendQuickHeartIntent`), signed widget tokens, background fetch capability, and Diagnostics copy in Settings; removed exposed Documents file sharing.
- Android: Enabled R8 code & resource shrinking with explicit ProGuard keep rules and aligned User-Agent version fallback.

## [3.1.9] - 2026-12-04
- Vivid Home Screen widget colors with standard sRGB rendering, iOS 18 `fullColor` backdrop mode, lighter vignette and glass tiles, and 3x Retina backdrop clarity.
