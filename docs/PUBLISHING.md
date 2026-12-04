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

1. Register the APP bundle ID: developer.apple.com → Certificates,
   Identifiers & Profiles → Identifiers → + → App IDs → App —
   Description "Daily Games", Explicit `com.parthey.dailygames`,
   with the **Sign in with Apple** capability → Register.
   (This is the ONLY identifier registration asked for now — see
   "Deferred" below for the widget ID and App Group.)
2. Create the app record: App Store Connect → My Apps → + → New App —
   iOS, Name **Daily Games** (if taken, tell Alfred — we pick a
   variant, the bundle ID does not change), English (U.S.), Bundle
   `com.parthey.dailygames`, SKU `dailygames-ios-001`, Full Access.
3. CI secrets: the release workflow reads the same 4 secrets as
   before — `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`,
   `ASC_TEAM_ID` (the same Alfred CI key) — from THIS repo
   (github.com/beastmodepk/DailyGames → Settings → Secrets and
   variables → Actions). They were set on the repo under its old
   name; a GitHub repo rename carries secrets over, but verify they
   are present before the first signed upload.
4. After the first upload: App Store Connect → Daily Games →
   TestFlight → clear Missing Compliance (None / no encryption) →
   add yourself to the internal test group.

## Deferred (Parthey's call, 2026-12-04: "idc for the widget right now")

The widget's portal registrations are NOT part of the gates above:

- Widget bundle ID `com.parthey.dailygames.widget` — not yet
  registered. (In code it already carries the new ID: an extension's
  bundle ID must be prefixed by its parent app's ID, so the old
  `.saysplit.widget` could not survive the rename.)
- App Group `group.com.parthey.dailygames` — not yet registered.
  (Both entitlements already name it in code.)

**Provisioning risk, stated plainly:** the first signed upload may
fail at export if automatic provisioning (the export runs with
`-allowProvisioningUpdates` under the API key) cannot create the
widget's profile — an extension profile needs its bundle ID
registered, and the App Group entitlement needs the group to exist
and be assigned to both App IDs. Whether Xcode's automatic
provisioning creates those registrations under this API key cannot
be verified from here; it is proven only by the first real upload.
If it fails, the fallback is a first upload with the widget target
excluded, the widget restored once its registrations are done —
that call is Parthey's, and the widget target is NOT excluded in
code unless he makes it.

Until the secrets land, release.yml dry-runs the unsigned build only.
Final App Store Submit / Release always stays Parthey's tap.
The old SaySplit record is retired only after the new TestFlight
home is proven.
