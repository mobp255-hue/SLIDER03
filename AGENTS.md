# AGENTS.md — repository memory

SLIDE (Slide Anywhere) is a fixed-fare ride-hailing platform for Beitbridge,
Zimbabwe. One Flutter app serves riders, drivers and administrators; Supabase /
PostgreSQL is the backend and the authority for fares, dispatch and money.

Read `ARCHITECTURE.md`, `DATABASE_SCHEMA.md`, `SECURITY.md` and
`PROJECT_STATUS.md` before changing behaviour.

## Layout

```
app/                        Flutter app (package name: slide)
admin-web/                  React + Vite browser-based admin dashboard
  lib/core/                 config, theme, router, models, services, widgets
  lib/features/auth|rider|driver|admin|shared|setup/
  test/                     Dart tests
supabase/migrations/        forward-only SQL migrations
supabase/seed.sql           Beitbridge, services, fares, settings
supabase/functions/         Deno edge functions (payments)
supabase/tests/             SQL suite + runner
.github/workflows/flutter.yml
```

## Commands

```bash
# Flutter (toolchain lives outside the repo)
export PATH=/workspace/.toolchain/flutter/bin:$PATH
cd app
flutter pub get
dart format lib test
flutter analyze
flutter test

# Android (SDK is at /workspace/.toolchain/android-sdk, JDK 21)
export ANDROID_HOME=/workspace/.toolchain/android-sdk
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
flutter build apk --debug

# Browser admin dashboard (Codespaces or local Node.js 22+)
cd admin-web && npm install && npm run dev
npm run build

# Database
./supabase/tests/run.sh          # rebuilds slide_test from migrations + seed
psql -d slide_test -c '\df+ public.quote_fare'
```

For long Gradle builds, run detached (`setsid nohup … &`) or directly with
`./gradlew assembleDebug`; a plain background `nohup flutter build` can be
killed when the shell command returns.

## Flutter conventions

- Import widgets with `package:material_ui/material_ui.dart` (Flutter 3.50 moved
  Material here). Do not import `package:flutter/material.dart` directly.
- Riverpod for state. Repositories in `features/*/data`, providers in
  `features/*/state`.
- Money is `num` plus an explicit `currencyCode`. Use `Money.format`,
  `Money.parse`, `Money.commission`. Never convert between currencies
  implicitly.
- Status enums live in `lib/core/models/enums.dart` and have `wire`/`fromWire`.
  Keep them in sync with the PostgreSQL enums.
- Brand colours come from `AppColors`; black `#000000`, lime `#CCFF00`, white
  `#FFFFFF`. Use `SlideLogo`, not a raster logo.
- Screens use the shared widgets (`SlideCard`, `SlideButton`, `SlideTextField`,
  `StatusPill`, `EmptyState`, `ErrorView`, `LoadingView`, `SlideMap`).
- Reuse the same widget for rider and driver where the data shape matches.

## Database conventions

- Migrations are numbered `202601010000NN_name.sql`; add a new file, never edit
  an applied one.
- All privileged work is a `SECURITY DEFINER` function with
  `set search_path = public`, explicit caller checks and typed exceptions.
- RLS is enabled on every table. Add policies in `20260101000008_rls.sql` or a
  new migration, and extend `supabase/tests/sql/06_security.sql`.
- Never expose the service-role key. It exists only in Edge Functions.
- Fares are computed by `quote_fare` and snapshotted into `bookings`;
  `protect_booking_financials` forbids later edits.
- Dispatch and acceptance use row locks. Do not bypass `accept_booking`.
- Admin mutations must call `write_audit_log`.
- Service-area, service-zone and passenger-service changes use the audited `admin_*` RPCs; do not write these tables directly from clients.
- Active service zones are booking boundaries. `fare_quotes` and `bookings` inserts are checked against both pickup and drop-off coverage.

## Testing expectations

- Add Dart tests for pure logic (money, status transitions, validators,
  summaries).
- Add SQL assertions for any schema, RLS, dispatch or money change. `run.sh`
  must finish with `ALL SQL TESTS PASSED`.
- Do not claim a feature works unless the relevant test ran, or clearly mark it
  as awaiting credentials/manual verification.

## Known environment notes

- `supabase/functions/` is Deno; it is not compiled by `flutter analyze`.
- The app can run without Supabase credentials: it opens a setup screen that
  stores the URL/anon key in shared preferences. Production uses
  `--dart-define`.
- Google Maps tiles are opt-in (`MAP_PROVIDER=google`); OpenStreetMap is the
  default and needs no key.
- Release Android builds fall back to debug signing when
  `app/android/key.properties` is absent. Do not publish such builds.
- iOS has not been built here; no macOS toolchain is available.

## Open work

See `DEVELOPMENT_TASKS.md`. Highest-value unfinished items: FCM push, live
payment providers, Android release signing, iOS build, rate limiting, load test.
