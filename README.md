# SLIDE — Slide Anywhere

**FAIR PRICE. ALWAYS.**

SLIDE is a fixed-fare ride-hailing platform built for Beitbridge, Zimbabwe, and
designed to expand to other service areas. It ships as one Flutter application
with three experiences — rider, driver and administrator — on a Supabase /
PostgreSQL backend with row-level security, server-side pricing, atomic driver
assignment, an auditable earnings ledger and a tamper-evident admin audit trail.

> **Status:** functionally complete for a pilot, **not yet production-ready**.
> Digital payments, push notifications, Google Maps and release signing require
> external credentials that are not in this repository. See
> [`FINAL_DELIVERY_REPORT.md`](FINAL_DELIVERY_REPORT.md).

---

## What is implemented

| Area | State |
|---|---|
| Rider: register, sign in, reset password, profile, delete account | Implemented |
| Rider: map, pickup/destination, landmarks, saved places, fare quote, booking, live trip, history | Implemented |
| Driver: onboarding, documents, vehicle, approval gate, online toggle, offers, trip lifecycle, earnings | Implemented |
| Admin: overview, driver verification, rider suspension, live ops, manual assignment, pricing, finance, settings, audit log | Implemented |
| Fixed fares + distance fares, multi-currency records, fare audit trail, quote expiry | Implemented and tested (SQL) |
| Atomic dispatch (nearest and broadcast), acceptance race protection | Implemented and tested (SQL concurrency test) |
| Cash payments and the driver earnings ledger | Implemented and tested |
| Commission policy (0% until six months after launch, max 5%, never retroactive) | Implemented and tested |
| Shared CHIPI rides with capacity enforcement | Implemented and tested |
| RLS for riders, drivers, admins | Implemented and tested (SQL security test) |
| Digital payments (EcoCash, InnBucks, card) | Integration interface implemented; awaiting provider credentials |
| Push notifications (FCM) | In-app notifications implemented; FCM transport not wired |
| Google Maps tiles | Adapter implemented; defaults to OpenStreetMap, awaiting API key |
| Android APK / AAB pipeline | Implemented (debug APK in CI; debug and release APKs verified locally) |
| Admin web build | Implemented (`flutter build web` verified) |
| iOS build | Prepared; requires macOS + Apple signing |

---

## Repository layout

```
app/                     Flutter application (rider, driver, admin)
  lib/core/              config, theme, router, models, services, widgets
  lib/features/auth      authentication and account
  lib/features/rider     rider home, booking, active trip, history
  lib/features/driver    onboarding, dashboard, offers, trip, earnings, profile
  lib/features/admin     web dashboard
  lib/features/shared    notifications, safety
  test/                  unit and widget tests
supabase/
  migrations/            schema, RLS, functions, integrity rules
  seed.sql               Beitbridge service area, services, fares, settings
  functions/             payment-intent and payment-webhook edge functions
  tests/                 SQL test suite (schema, booking flow, concurrency, RLS)
.github/workflows/       CI: format, analyze, test, debug APK, release AAB
```

---

## Quick start

### 1. Backend

```bash
# Any PostgreSQL 15+ instance can run the migrations for local testing:
createdb slide
for f in supabase/migrations/*.sql; do psql -v ON_ERROR_STOP=1 -d slide -f "$f"; done
psql -v ON_ERROR_STOP=1 -d slide -f supabase/seed.sql
```

For a real Supabase project:

```bash
supabase link --project-ref <ref>
supabase db push
psql "$DATABASE_URL" -f supabase/seed.sql
```

Create the first administrator after signing that user up in the app:

```sql
insert into public.user_roles (user_id, role)
values ('<auth-user-uuid>', 'super_admin')
on conflict do nothing;
```

Subsequent role grants can be made by an administrator through
`admin_grant_role`.

### 2. Application

```bash
cd app
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-key>
```

The app has no customer-facing backend setup screen. Both values must be supplied
at build time; if they are missing, startup shows a service-unavailable message.
For GitHub Actions builds, add `SUPABASE_URL` and `SUPABASE_ANON_KEY` as repository
Actions secrets. The anon/publishable key is a public client credential; the
service-role key is never used by the app.

### 3. Tests

```bash
cd app && flutter analyze && flutter test
./supabase/tests/run.sh        # needs local PostgreSQL binaries
```

### 4. Android

```bash
cd app
flutter build apk --debug      # installable debug artifact
flutter build appbundle --release   # requires android/key.properties
```

CI builds and uploads the debug APK on every push. See
[`DEPLOYMENT.md`](DEPLOYMENT.md) for signing and store setup.

---

## Configuration

| Define | Purpose |
|---|---|
| `SUPABASE_URL` | Supabase project URL |
| `SUPABASE_ANON_KEY` | Supabase anon/publishable key |
| `APP_ENV` | `development` or `production` |
| `MAP_PROVIDER` | `osm` (default) or `google` |
| `GOOGLE_MAPS_API_KEY` | Enables Google raster tiles when `MAP_PROVIDER=google` |
| `MAP_TILE_URL`, `MAP_TILE_ATTRIBUTION` | Override the tile source |

Never commit keys. Production uses CI secrets and `--dart-define`.

---

## Documentation

- [`ARCHITECTURE.md`](ARCHITECTURE.md) — components, flows, concurrency and failure handling
- [`DATABASE_SCHEMA.md`](DATABASE_SCHEMA.md) — tables, relationships, functions, RLS
- [`SECURITY.md`](SECURITY.md) — threat model, controls, known gaps
- [`DEPLOYMENT.md`](DEPLOYMENT.md) — Supabase, edge functions, Android, iOS, admin web
- [`TESTING.md`](TESTING.md) — test suites and recorded results
- [`PROJECT_STATUS.md`](PROJECT_STATUS.md) — current state
- [`DEVELOPMENT_TASKS.md`](DEVELOPMENT_TASKS.md) — task board
- [`FINAL_DELIVERY_REPORT.md`](FINAL_DELIVERY_REPORT.md) — feature classification and readiness

## Brand

Black `#000000`, lime `#CCFF00`, white `#FFFFFF`. The mark is an S-shaped road
with a dashed centre line, drawn in code (`SlideLogo`) and exported as
`app/assets/branding/slide_mark.svg`. No raster logo was supplied in the
repository, so the code-drawn mark is the canonical asset.

## Licence

Proprietary. All rights reserved.
