# SLIDE — production-readiness validation, iteration 1

**Date:** 27 December 2026
**Baseline:** `mobp255-hue/SLIDER03`, `build/slide-platform`, `86eb063` (signed Android release run #308).

## What changed

- Rider coverage now resolves against all enabled service areas and their active circular zones. No first-city assumption; pickups outside coverage cannot request quotes. The map offers explicit pickup selection and lets riders switch between configured cities. Beitbridge shortcuts remain available only in Beitbridge. All payable fares, quote expiry, seat counts, luggage and driver eligibility remain server-authoritative.
- Fare refresh waits for the catalogue instead of silently returning when the first request races loading. Changing pickup invalidates old quotes. Added a recovery path for failed fares and an explicit current-ride check before allowing a fresh booking.
- A completed or cancelled ride can be dismissed without deleting its history. Manual driver selection is shown only for an active ride, and each ride has an independent UI state. Driver offer controls prevent conflicting accept/decline taps; distance to pickup is distinguished from trip distance.
- Real-time rides and offers use a non-overlapping polling fallback that recovers from a failed first request and handles a disconnected socket. The server remains authoritative for acceptance and lifecycle changes.
- Driver GPS is session-bound. Pending fixes are discarded when tracking stops or the signed-in identity changes. Signing out stops tracking and attempts to take the driver offline. The dashboard does not request a map position while offline and does not falsely render the fallback location as the driver's actual position.
- A forward-only SQL migration (`20261227132500_restrict_driver_location_writes.sql`) prevents direct client inserts into location history and allows the existing location RPC only for approved online drivers. Presence changes and GPS publication lock the same driver record. Existing records, booking states, pricing and payment processing are untouched.
- Driver onboarding can select an active service area, while earnings can be viewed separately in USD or ZAR, with no currency conversion or mixed totals.
- Release builds are gated by both Flutter and SQL tests. The signed APK and AAB share a GitHub workflow-run version code (check it exceeds the highest already uploaded Play version code before first use). A pinned bundletool and a Python artifact check validate application ID, target SDK, version code and 16 KB native-library alignment before AAB upload. The missing Google sign-in lockfile entries were resolved without upgrading the previously locked dependencies.

## Verification performed

| Check | Result |
|---|---|
| Flutter SDK | 3.50.1 (same pinned version as the existing CI) |
| Flutter analysis | 0 errors, 0 warnings; 21 informational lints (existing SDK deprecations/style) |
| Dart/Flutter tests | 42/42 passed, including regression tests for coverage, initial quote loading, out-of-area pickup, GPS shutdown/session changes, poll recovery, mutually exclusive offer actions, completed-ride dismissal, and currency-separated earnings |
| PostgreSQL 16.16 | 173 passing assertions/notices; full migration, seed, dispatch, concurrency, RLS, cash, security and GPS test suite passed in an isolated database |
| Flutter web release compilation | Passed (compile-only test; no production backend credentials or web deployment) |
| Bundle verification script | Passed against the actual existing run #308 signed AAB; deliberately incorrect expected version was rejected |
| New signed APK/AAB | **Pending GitHub write access and signed Android CI**; no new APK or AAB was produced locally |
| Live Supabase | **Not changed**; the new migration was tested locally only |

## Actual prior AAB inspected

Source: [run #308 AAB artifact](https://github.com/mobp255-hue/SLIDER03/actions/runs/51332147956/artifacts/17661893724).

- Package `com.slide.slide`, version name `1.0.0`, version code **1**.
- Minimum API 24; **target API 36** (compile SDK 37). Target is not inferred from compile SDK.
- Bundletool 1.18.3 validation passed. The bundle contains the SLIDE signing entries, requests `PAGE_ALIGNMENT_16K`, and all eight ARM64/x86_64 shared libraries have ELF load alignment of at least 16 KiB. New releases must be rechecked.
- This is evidence about the **23 December artifact**, not the newly edited source or a Play Store publication. New artifact signature verification requires the JDK/CI.

## Release blockers and next priority

**Do not call SLIDE production-ready or publish a new build until these checks pass.**

1. Publish this reviewed work on a new branch off `build/slide-platform`, run the existing CI on the branch, review differences, and merge only after tests pass. The connected account currently cannot write this repository (HTTP 403). Do not overwrite main or recreate the app/signing identity.
2. Reconcile migration history on the intended backend (the prior dispatch migration was previously applied under a differently numbered live migration). Apply only the new, reviewed location migration to an authorized staging environment first. Verify existing online drivers, offers, accepted trips, offline behavior, and receipts. Do not reapply historical migrations or modify production as a test.
3. Test the signed APK on two real Android phones with synthetic rider/driver accounts. Fresh install should open welcome/login without backend setup. Check precise GPS permission denial, offline/online and reconnect, driver visibility and selection, reject/accept and no duplicate acceptance, foreground/background push, arrival/start/complete, cash in both currencies, CHIPI/SOLO group quotes, luggage, rating/history and repeat booking. Run configured Beitbridge and Masvingo inside/outside boundary examples. Verify app upgrade preserves sessions and historical bookings. Record version, OS and observed behavior; CI is not physical-device evidence.
4. **Account and data deletion:** current `request_account_deletion` anonymizes/suspends the public profile and retains some records; it does not prove Auth identity, storage objects, location history, and other associated data are actually removed. Design and test the full deletion/retention workflow, revoke access, and provide a working external request path. Confirm retention and legal obligations with the operator before destroying customer data. [Google Play account-deletion requirements](https://support.google.com/googleplay/android-developer/answer/13327111).
5. **Privacy/data safety:** publish the approved SLIDE privacy notice and support/deletion URL, link from inside the app, report actual location/auth/push/storage data flows and retention, and complete Console data safety and app access forms. Account deletion and privacy disclosures must accurately reflect real operations; avoid the unrelated legacy root website. [Google Play user data policy](https://support.google.com/googleplay/android-developer/answer/10144311).
6. **Location, notifications and packaging:** explain driver foreground location before permission, include the location service justification/demo in Play Console, and review location policy for background-equivalent tracking. Validate the new AAB target API, signature, 16 KB alignment, version code and app icon. Run a real device or emulator in 16 KB mode. [Foreground services](https://support.google.com/googleplay/android-developer/answer/13392821), [background location](https://support.google.com/googleplay/android-developer/answer/9799150), [target API](https://support.google.com/googleplay/android-developer/answer/11926878), [16 KB support](https://developer.android.com/guide/practices/page-sizes).
7. Verify operational ownership for support/emergency contacts, driver approvals, privacy deletion requests, and incidents. Confirm authorized test users and review credentials; avoid real rides for QA. Conduct a load test in staging before opening registrations. Recheck actual Play Console account type: qualifying newer personal accounts require at least 12 opted-in closed-test testers for 14 consecutive days before applying for production access. [Google Play closed testing](https://support.google.com/googleplay/android-developer/answer/14151465).
8. Further iteration: finish saved-place management and scope its local storage to the signed-in account without silently attributing old device-level shortcuts to a new account; review account-switch cache isolation across administration, notification and driver views; implement safe duplicate-booking protection after verifying business rules and existing data; measure cold start, startup/reconnect performance and crash recovery. No paid service, Play Console purchase, live dispatch, or digital-payment activation is needed for this work.

## Test commands (developer use)

```bash
cd app
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-fatal-infos
flutter test --reporter expanded
flutter build web --release --no-pub --no-wasm-dry-run
cd ..
# Only in a disposable, local PostgreSQL environment, never production:
./supabase/tests/run.sh
```

The signed CI passes public build configuration via the existing protected environment. Never include a service-role key or release keystore in a ZIP, patch, app, or source control. This iteration does not authorize publication or apply production migrations.
