# Daily Games — TestFlight publishing

The app is **Daily Games** — seven daily games (Word Trio, Group Four,
Draft Five, Rare Six, Seven Skies, Odd One, Twin Two), a date pager for
past days, a home-screen widget, and optional Sign in with Apple for
per-account history. Since the identity round (2026-12-04) the project,
scheme, targets and bundle IDs all carry the Daily Games name:
`DailyGames.xcodeproj`, scheme `DailyGames`, app bundle
`com.parthey.dailygames`, widget `com.parthey.dailygames.widget`,
App Group `group.com.parthey.dailygames`. The GitHub repo is
`beastmodepk/DailyGames`.

Pipeline: merge to `main` → `.github/workflows/release.yml`
(Xcode 27 image, Xcode 27.2 selected explicitly — the iOS 27 SDK pin
for warning 90725 — unsigned archive → distribution signing at
export) → TestFlight under the NEW App Store Connect record below.

**What to test:** see the copy-ready "What to Test" text in `README.md`.

## Owner gates (Parthey, one-time for the NEW identity)

The Apple side is a **new app**, not a rename — a bundle ID can never
be renamed, only replaced. These portal steps are Parthey's (they need
his Apple ID sign-in); until they are done, code pushes stay HELD,
because a signed release upload against an unregistered bundle ID
would fail.

1. Register the bundle IDs: developer.apple.com → Certificates,
   Identifiers & Profiles → Identifiers → + → App IDs → App —
   - Description "Daily Games", Explicit `com.parthey.dailygames`,
     with the **Sign in with Apple** capability → Register.
   - Description "Daily Games Widget", Explicit
     `com.parthey.dailygames.widget`, no capabilities → Register.
2. Register the App Group: Identifiers → + → App Groups —
   Description "Daily Games", Identifier
   `group.com.parthey.dailygames` → Register. (Both the app and widget
   entitlements already name this group.)
3. Create the app record: App Store Connect → My Apps → + → New App —
   iOS, Name **Daily Games** (if taken, tell Alfred — we pick a
   variant, the bundle ID does not change), English (U.S.), Bundle
   `com.parthey.dailygames`, SKU `dailygames-ios-001`, Full Access.
4. CI secrets: the release workflow reads the same 4 secrets as
   before — `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`,
   `ASC_TEAM_ID` (the same Alfred CI key) — from THIS repo
   (github.com/beastmodepk/DailyGames → Settings → Secrets and
   variables → Actions). They were set on the repo under its old
   name; a GitHub repo rename carries secrets over, but verify they
   are present before the first signed upload.
5. After the first upload: App Store Connect → Daily Games →
   TestFlight → clear Missing Compliance (None / no encryption) →
   add yourself to the internal test group.

Until the secrets land, release.yml dry-runs the unsigned build only.
Final App Store Submit / Release always stays Parthey's tap.
The old SaySplit record is retired only after the new TestFlight
home is proven.
