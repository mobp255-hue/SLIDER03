# SLIDE Final Delivery Report

**Date:** 2026-12-03
**Version:** 1.0.0+1
**Market:** Beitbridge, Zimbabwe
**Verdict:** cash-only pilot candidate after the new migrations pass CI, staging deployment and manual device testing. **Not production-ready** until the remaining external and operational blockers below are resolved.

---

## 1. Deliverables

| Deliverable | Location | State |
|---|---|---|
| Flutter application (rider, driver, admin) | `app/` | Delivered |
| Supabase schema and migrations | `supabase/migrations/` | Delivered |
| Seed data (Beitbridge, services, fares, settings) | `supabase/seed.sql` | Delivered |
| Payment Edge Functions | `supabase/functions/` | Delivered, providers blocked |
| SQL test suite | `supabase/tests/` | 99 assertions passing |
| Dart test suite | `app/test/` | 23 tests passing |
| CI pipeline | `.github/workflows/flutter.yml` | Delivered |
| Android debug APK | `app/build/app/outputs/flutter-apk/app-debug.apk` | Built locally (202 MB) |
| Android release APK | `app/build/app/outputs/flutter-apk/app-release.apk` | Built locally (60.2 MB, debug-signed) |
| Admin web bundle | `app/build/web` | Built locally |
| Documentation | root `*.md` | Delivered |

### Download the Android build

The APK produced in this workspace is served temporarily at:

- Debug: <https://work-1-mtnktblwpconyzqj.prod-runtime.all-hands.dev/app-debug.apk>
- Release (debug-signed): <https://work-1-mtnktblwpconyzqj.prod-runtime.all-hands.dev/app-release.apk>
- Index: <https://work-1-mtnktblwpconyzqj.prod-runtime.all-hands.dev/>

This server exists only while the workspace is running. For a durable artifact,
open a pull request or merge to `main`; CI uploads `slide-debug-apk`,
`slide-admin-web` and (on manual dispatch) `slide-release-aab` to GitHub Actions
artifacts.

---

## 2. Feature classification

### Implemented and tested

| Feature | Evidence |
|---|---|
| Rider registration, login, logout, password reset request and password update | Auth screens, recovery event routing, SQL identity tests |
| Profile management and account deletion request | `request_account_deletion`, account screen |
| Driver registration and document upload | Onboarding, storage policies, SQL |
| Administrator authentication and role routing | `user_roles`, `RoleHome`, RLS tests |
| Driver approval and rejection | `admin_set_driver_status`, approval gate |
| Map and location selection | `SlideMap`, saved places, landmarks |
| Server-calculated fixed fares | `quote_fare`, SQL fare tests |
| Distance fare (R15 + R10/km) with minimum and max distance | `04_pricing_currency.sql` |
| Multi-currency records (ZAR, USD, ZWG) | Currency columns, mismatch triggers |
| Persistent booking creation | `create_booking`, quote consumption |
| Automatic nearest-driver matching | `dispatch_booking`, `_eligible_drivers` |
| Broadcast dispatch | `dispatch_mode`, offer rows |
| Atomic driver assignment | `accept_booking` row lock, concurrency test |
| Manual admin assignment | `admin_assign_driver`, live ops screen |
| Driver live tracking | `driver_latest_locations`, realtime |
| Trip lifecycle | arrive/start/complete RPCs and events |
| Cash payment recording | `record_cash_payment`, earnings test |
| Driver earnings ledger | `driver_earnings`, gross/commission/net |
| Six-month commission policy, max 5% | `calculate_commission`, SQL tests |
| Editable pricing with effective dates | `admin_upsert_pricing_rule` |
| Service-area model and Beitbridge seed | `service_areas`, `services` |
| Shared CHIPI rides with capacity | `shared_trip_passengers`, capacity test |
| Admin dashboard (overview, drivers, riders, live, pricing, finance, settings, audit) | `features/admin` |
| RLS and security tests | `06_security.sql` |
| App restart recovery | State in PostgreSQL, `v_booking_detail` reload |
| Automated Android build | Local build and CI job |
| Installable APK artifact | `app-debug.apk` built |

### Implemented but awaiting external credentials

| Feature | What exists | What is missing |
|---|---|---|
| EcoCash payments | `payment-intent`, `payment-webhook`, pending payment records, provider status UI | Merchant account, API URL/key, official signature spec |
| InnBucks payments | Same | Merchant account and API credentials |
| Card payments | Same | Acquirer account and API credentials |
| Push notifications | In-app `notifications`, realtime | Firebase project, FCM keys, send function |
| Google Maps tiles | `MAP_PROVIDER=google` adapter | Billing-enabled API key |
| Phone verification | Deliberately excluded from this release | No SMS provider is configured or required |

### Partially implemented

| Feature | Limitation |
|---|---|
| Turn-by-turn navigation | Opens Google Maps externally; no in-app Directions SDK |
| Refunds and reconciliation | Tables and transaction types exist; provider refund APIs not implemented |
| Financial export | Data is queryable; no CSV/PDF export button |
| Service area creation UI | Schema supports it; new areas require SQL/seed |
| Route optimization for shared rides | Basic shared workflow and capacity only |

### Not implemented

| Feature | Reason |
|---|---|
| iOS IPA | No macOS/Xcode/Apple signing in this environment |
| Android Play Store release | No keystore, Play Console account or review |
| App-level rate limiting | Deferred; platform limits only |
| Load/soak testing at scale | Needs a staging environment and drivers |
| Penetration test | External engagement |

### Blocked by external dependency

| Item | Blocker |
|---|---|
| Live digital payments | Provider onboarding and credentials |
| Push delivery | Firebase project |
| Production maps | Google Cloud billing |
| iOS distribution | Apple Developer account and macOS |
| Production domain and hosting | Domain and hosting account |
| Production Supabase | Project, billing plan, backups |

---

## 3. Acceptance criteria

| # | Criterion | Status |
|---|---|---|
| 1 | Rider registration and login | Implemented and tested |
| 2 | Driver registration and document submission | Implemented and tested |
| 3 | Administrator authentication | Implemented and tested |
| 4 | Driver approval | Implemented and tested |
| 5 | Map and location selection | Implemented (OSM); Google key pending |
| 6 | Server-calculated fixed fares | Implemented and tested |
| 7 | Multi-currency records | Implemented and tested |
| 8 | Persistent booking creation | Implemented and tested |
| 9 | Automatic driver matching | Implemented and tested |
| 10 | Broadcast driver matching | Implemented and tested |
| 11 | Atomic driver assignment | Implemented and tested |
| 12 | Manual admin assignment | Implemented and tested |
| 13 | Driver live tracking | Implemented; realtime subscription |
| 14 | Trip lifecycle management | Implemented and tested |
| 15 | Cash payment recording | Implemented and tested |
| 16 | Secure digital payment architecture | Implemented, awaiting credentials |
| 17 | Driver earnings | Implemented and tested |
| 18 | Six-month commission policy | Implemented and tested |
| 19 | Editable pricing | Implemented and tested |
| 20 | Service-area management | Backend and seed; no create UI |
| 21 | Shared rides | Implemented and tested |
| 22 | Admin dashboard | Implemented |
| 23 | Database RLS and security tests | Implemented, 99 assertions |
| 24 | App restart recovery | Implemented; manual verification pending |
| 25 | Automated Android build | Implemented in CI |
| 26 | Installable APK artifact | Built locally; CI uploads on push |
| 27 | Deployment and operational documentation | Delivered |

---

## 4. Test evidence

| Run | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings, 17 info lints |
| `flutter test` | 23 passed |
| `./supabase/tests/run.sh` | 99 assertions passed, exit 0 |
| `flutter build apk --debug` | `app-debug.apk` produced (202 MB) |
| `flutter build apk --release` | `app-release.apk` produced (60.2 MB, debug-signed) |
| `flutter build web --release` | `build/web` produced |

No test is reported as passing unless it was executed in this workspace.

The GitHub Actions workflow (`.github/workflows/flutter.yml`) has not run on
GitHub yet. Its steps mirror the local commands above and it will run on the
first pull request or push to `main`.

---

## 5. External credentials and approvals required

1. Supabase production project URL and anon key (and a staging project).
2. Supabase service-role key stored only as a function secret.
3. EcoCash merchant account, API base URL, API key, merchant ID and the official
   webhook signature specification.
4. InnBucks merchant account and API credentials.
5. Card acquirer / payment gateway account and API credentials.
6. Google Cloud project with Maps Tiles/Directions API enabled and a restricted
   key.
7. Firebase project with Android and iOS apps, `google-services.json`,
   `GoogleService-Info.plist` and an FCM sender.
8. Android release keystore, passwords, and Play Console account with app
   listing and data-safety declarations.
9. Apple Developer account, macOS build machine, certificates and App Store
   Connect record.
10. Domain name and static hosting for the admin dashboard.
12. Zimbabwe data-protection registration and published privacy policy.

---

## 6. Outstanding bugs and limitations

- Digital payment methods can be selected but remain `pending`; the UI explains
  this. No fake success is possible.
- Push notifications do not reach the OS; the in-app bell works.
- Google Maps tiles are untested without a key; OpenStreetMap is the default.
- Release builds now fail closed unless a real Android keystore is configured; keystore and GitHub secrets remain operator tasks.
- No in-app turn-by-turn navigation.
- No financial export button.
- No UI to create a new service area or currency.
- Commission and pricing changes are audited but there is no scheduled report.
- Shared rides do not optimise route order; the driver sees all passengers.
- iOS is uncompiled in this environment.
- No app-level rate limiting.
- No load test beyond the SQL concurrency assertions.

No known crash or data-corruption bug is open in the previously tested paths. The latest cash-only and password-recovery changes still require CI and device validation.

---

## 7. Production-readiness assessment

**Not production-ready.** The core ride-hailing loop, money ledger, dispatch
concurrency and RLS are implemented and tested, but a commercial launch also
requires:

- live digital payments or an explicit cash-only launch decision,
- push notifications for offers (drivers cannot rely on an open app),
- a signed Android release and a tested iOS build,
- a staging environment and a full manual device pass,
- rate limiting and a penetration test,
- operational monitoring, backups and support processes,
- legal documents and data-protection compliance.

### Recommended path to launch

1. **Week 1 — Staging.** Create Supabase staging, apply migrations, seed, create
   the first admin. Run the manual checklist with two phones. Fix anything found.
2. **Week 2 — Cash pilot.** Onboard 10 drivers, verify documents, run cash trips
   in Beitbridge. Watch dispatch success rate, cancellations and earnings.
3. **Week 3 — Notifications.** Add Firebase and FCM so drivers receive offers
   with the app closed. This is essential for real operations.
4. **Week 4 — Payments.** Complete provider onboarding, deploy functions with
   secrets, test small real transactions and webhook replay.
5. **Week 5 — Release.** Generate the keystore, build the AAB, run a closed test
   on Play, complete the iOS build, commission a penetration test.
6. **Week 6 — Launch.** Enable production monitoring, backups, support rota and
   the emergency contact line.

Cash-only operation is viable for the pilot. Do not advertise digital payments
until a real transaction has been verified end to end through the signed
webhook.
