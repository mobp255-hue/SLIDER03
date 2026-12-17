# SLIDE Testing

Two automated suites run in CI and locally: Dart tests for the client and SQL
tests that rebuild the entire database from migrations.

## 1. Running the tests

```bash
# Client
cd app
flutter analyze
flutter test

# Database (requires local PostgreSQL binaries)
./supabase/tests/run.sh
```

`run.sh` drops and recreates `slide_test`, applies every migration in order,
applies `seed.sql`, grants API role privileges and runs each file in
`supabase/tests/sql/` with `ON_ERROR_STOP=1`.

## 2. Recorded results

| Suite | Command | Result | Date |
|---|---|---|---|
| Flutter static analysis | `flutter analyze` | 0 errors, 0 warnings, 20 info-level lints | 2026-12-03 |
| Flutter unit/widget tests | `flutter test` | **23 passed** | 2026-12-03 |
| SQL schema and business rules | `./supabase/tests/run.sh` | **99 assertions passed**, exit 0 | 2026-12-03 |
| Android debug build | `flutter build apk --debug` | **Built** `app-debug.apk` (202 MB, debug symbols included) | 2026-12-03 |
| Android release build | `flutter build apk --release` | **Built** `app-release.apk` (60.2 MB, debug-signed — not for distribution) | 2026-12-03 |
| Admin web build | `flutter build web --release` | **Built** `build/web` | 2026-12-03 |

These results come from this workspace. CI repeats the Flutter and Android
steps on every push. SQL tests require a PostgreSQL service and are run locally
or in a dedicated database job.

## 3. What the Dart tests cover

`test/money_test.dart`

- ZAR/USD/ZWG formatting, two decimals, no implicit conversion
- parsing numbers and numeric strings
- commission rounding to cents and zero-rate behaviour
- tolerance-based equality

`test/earnings_test.dart`

- today/week/month/total aggregation
- currency isolation (a USD row is ignored in a ZAR summary)
- net = gross − commission
- empty ledger

`test/status_test.dart`

- active and terminal booking states
- rider cancellation window (not allowed after the trip starts)
- wire round-trips for every enum value
- digital vs cash payment methods
- the three documents required for driver approval

`test/validators_test.dart`

- email, password (letters + numbers, 8+), Zimbabwean phone formats,
  vehicle registration

`test/widget_test.dart`

- the brand logo renders under the app theme

## 4. What the SQL tests cover

`01_reference_data.sql`

- seed creates ZAR, USD and ZWG
- Beitbridge operates in ZAR
- five launch services with the agreed fares (R15, R25, R40, R120, FAR)
- currencies and service areas are consistent

`02_booking_flow.sql`

- quote → booking → dispatch → accept → arrive → start → complete
- fare and currency are copied from the quote
- driver self-approval is rejected
- admin approval enables dispatch
- cash payment records earnings
- booking events are written

`03_concurrency.sql`

- two drivers accepting the same booking in parallel: exactly one succeeds
- the loser receives a typed error
- no duplicate assignment rows

`04_pricing_currency.sql`

- distance fare = base + per km, bounded by the minimum
- maximum distance is enforced
- quotes expire
- a new pricing rule does not change an existing booking
- commission is 0 before the full-share date and capped at 5% after
- currency mismatch is rejected

`05_shared_rides.sql`

- CHIPI capacity is enforced
- seat numbers are unique per trip
- passenger status transitions are valid

`06_security.sql`

- riders cannot read other riders' bookings or payments
- drivers cannot read unrelated riders or other drivers' earnings
- drivers cannot change their own status or rating
- fare fields cannot be updated after creation
- expired quotes cannot be booked
- payment webhook replay is idempotent and does not duplicate earnings
- exactly one settled payment exists per booking
- admin-only functions reject non-admins
- audit rows are append-only

## 5. Manual QA checklist (device)

Run against a staging Supabase project with two physical devices.

**Rider**

- [ ] Register, confirm email, sign in, sign out
- [ ] Sign up and sign in with Google on Android and web; verify callback and role routing
- [ ] Reset password from the sign-in screen
- [ ] Set a saved place and pick a landmark
- [ ] Quote each service and confirm the displayed currency
- [ ] Book with cash; watch status move to assigned
- [ ] See driver name, vehicle and live location
- [ ] Cancel before pickup; confirm the booking is cancelled
- [ ] Complete a trip and rate the driver
- [ ] View the receipt in history
- [ ] Kill the app mid-trip and reopen: the active trip is restored
- [ ] Turn on airplane mode: offline banner, clear error on write
- [ ] Delete the account

**Driver**

- [ ] Register, upload the three required documents
- [ ] Confirm unapproved drivers cannot go online
- [ ] After admin approval, go online and receive an offer
- [ ] Accept, navigate, mark arrived, start, complete
- [ ] Record cash and see earnings update
- [ ] Reject an offer and confirm it is released
- [ ] Go offline and confirm location updates stop

**Admin**

- [ ] Approve a driver after reviewing documents
- [ ] Reject a document with a reason and see it on the driver side
- [ ] Suspend and reactivate a driver and a rider
- [ ] Change a fare and confirm new quotes use it while old bookings do not
- [ ] Manually assign a driver to a failed dispatch
- [ ] Change dispatch mode, radius and timeout
- [ ] Verify the audit log records every action

**Payments**

- [ ] Cash amount must equal the fare
- [ ] Digital methods show as pending until a provider is configured
- [ ] A replayed webhook does not duplicate earnings (covered by SQL test)

## 6. Reliability scenarios

| Scenario | Expected | Automated? |
|---|---|---|
| Two drivers accept simultaneously | One winner | Yes (SQL) |
| Duplicate booking tap | One booking (button disabled, single-use quote) | Partly (quote consumption) |
| App restart mid-trip | Trip restored from the database | Manual |
| Webhook replay | No duplicate payment or earning | Yes (SQL) |
| Expired quote | Booking rejected | Yes (SQL) |
| Stale driver GPS | Excluded from dispatch | Yes (dispatch eligibility) |
| Network loss | Banner and retry, no silent success | Manual |
| Fare tampering | Rejected by trigger | Yes (SQL) |
| Currency mismatch | Rejected by trigger | Yes (SQL) |

## 7. Not yet tested automatically

- Real EcoCash, InnBucks and card transactions (no credentials)
- Push delivery (FCM not configured)
- iOS build and TestFlight (no macOS)
- Load and soak testing at 20+ concurrent drivers
- Penetration testing
- Google Maps tiles (no key)

These are listed as gaps in `FINAL_DELIVERY_REPORT.md` and must be completed
before a production launch.
