# SLIDE Project Status

**Last updated:** 2026-12-03
**Release:** pilot candidate (`1.0.0+1`)
**Market:** Beitbridge, Zimbabwe (ZAR)

## Summary

All three experiences are implemented against a complete PostgreSQL backend:
rider, driver and administrator. Fares are calculated server-side, dispatch is
atomic, cash payments produce an auditable earnings ledger, and admin actions
are hash-chained. The Flutter app builds an installable Android APK and passes
23 unit/widget tests; the database passes 99 SQL assertions including
concurrency and RLS tests.

Digital payments, push notifications, Google Maps tiles and iOS distribution
need external credentials and are marked as such rather than simulated.

## Phase status

| Phase | Status | Notes |
|---|---|---|
| 1. Foundation | Complete | Flutter app, Supabase schema, migrations, CI |
| 2. Auth and roles | Complete | Email auth, reset, roles, RLS |
| 3. Rider app | Complete | Map, saved places, quote, booking, trip, history |
| 4. Driver app | Complete | Onboarding, documents, approval gate, dashboard, trip, earnings, profile |
| 5. Dispatch and realtime | Complete | Nearest and broadcast, atomic accept, location updates, in-app notifications |
| 6. Payments and finance | Cash complete; digital interface ready | Providers blocked by credentials |
| 7. Admin dashboard | Complete | Overview, drivers, riders, live ops, pricing, finance, settings, audit |
| 8. Security and testing | Complete for the implemented surface | 99 SQL assertions, 23 Dart tests; no external pen test yet |
| 9. Release preparation | Android debug APK built | AAB signing and iOS need external accounts |

## What works end to end

1. A rider registers, sets a destination and sees a server-calculated ZAR fare.
2. Booking creation stores the fare snapshot and starts dispatch.
3. An approved, online, verified driver receives an offer.
4. Acceptance is atomic; a second driver cannot take the same booking.
5. Rider sees driver and vehicle details and the driver's live location.
6. Driver arrives, starts and completes the trip.
7. Cash is recorded at the confirmed amount and an earnings row is created.
8. Rider sees the completed trip and rates the driver.
9. Admin sees the trip, the payment and the earnings, and can audit every
   administrative action.

## Verified results

| Check | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings |
| `flutter test` | 23 passed |
| `supabase/tests/run.sh` | 99 assertions passed |
| `flutter build apk --debug` | APK produced (202 MB) |
| `flutter build apk --release` | APK produced (60.2 MB, debug-signed until a keystore is configured) |
| `flutter build web --release` | Admin web bundle produced |

The CI workflow has been validated syntactically but has not executed on GitHub
yet; every step it runs (format, analyze, test, APK, web) was executed locally
with the same commands.

## Known limitations

- **Digital payments** are not live. The client can create a pending payment,
  and the Edge Functions implement initiation and signed webhook verification,
  but no provider credentials exist. Cash is the only working method.
- **Push notifications** are in-app only. FCM requires a Firebase project.
- **Maps** use OpenStreetMap by default. Google tiles need a billing-enabled
  API key; turn-by-turn uses an external maps intent.
- **iOS** has not been built. It needs macOS, Xcode and Apple signing.
- **Android release signing** is not configured. Release builds fall back to
  debug signing until `android/key.properties` and CI secrets are added.
- **Rate limiting** for quotes and bookings is not implemented; rely on
  platform limits until added.
- **Phone verification** depends on Supabase SMS credits.
- **No load test** beyond the concurrency assertions.
- **No external penetration test.**

## Immediate next steps

1. Create the production Supabase project, apply migrations and seed, and add
   the first `super_admin`.
2. Configure Auth (email confirmation, MFA, rate limits) and storage limits.
3. Run the manual device checklist in `TESTING.md` with two phones.
4. Onboard payment providers and deploy the Edge Functions with secrets.
5. Generate the Android keystore and register Play App Signing.
6. Create the Firebase project and wire FCM.
7. Build and sign iOS on macOS.
8. Commission a penetration test and a 20-driver load test.

## Repository health

- `main` contains the working tree described here.
- Migrations are forward-only; the SQL test suite rebuilds from scratch.
- CI runs format check, analysis, tests and the Android debug build.
- No secrets, keystores or service-role keys are committed.
