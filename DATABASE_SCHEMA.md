# SLIDE Database Schema

PostgreSQL 15+ on Supabase. Migrations live in `supabase/migrations/` and are
applied in filename order. `supabase/seed.sql` inserts the Beitbridge service
area, the five launch services, their initial fares and platform settings.

## 1. Extensions and enums

`pgcrypto`, `citext`, `postgis` (when available) and `pg_cron` (optional).

| Enum | Values |
|---|---|
| `user_role` | rider, driver, admin, super_admin |
| `driver_status` | pending, approved, rejected, suspended |
| `document_type` | national_id, drivers_licence, vehicle_registration, vehicle_photo, profile_photo, insurance, police_clearance |
| `document_status` | pending, approved, rejected |
| `booking_status` | requested, searching, assigned, driver_arriving, driver_arrived, in_progress, completed, cancelled, expired, no_drivers |
| `assignment_status` | offered, accepted, rejected, timed_out, cancelled, completed |
| `trip_status` | pending, in_progress, completed, cancelled |
| `shared_passenger_status` | pending, boarded, dropped_off, cancelled, no_show |
| `payment_method` | cash, ecocash, innbucks, card |
| `payment_status` | pending, authorised, paid, failed, refunded, cancelled |
| `payment_txn_type` | initiate, verify, webhook, refund, reconcile |
| `payout_status` | pending, paid, withheld |
| `service_category` | shared, solo, distance |
| `dispatch_mode` | auto_nearest, broadcast, manual |

## 2. Identity

| Table | Purpose | Key columns |
|---|---|---|
| `profiles` | one row per auth user | `id` → `auth.users`, `full_name`, `phone`, `is_suspended`, `suspended_at`, `suspension_reason`, `deleted_at` |
| `user_roles` | role assignments | `user_id`, `role`, unique `(user_id, role)` |
| `notifications` | in-app inbox | `user_id`, `type`, `title`, `body`, `data`, `read_at` |
| `emergency_contacts` | rider safety contacts | `rider_id`, `name`, `phone`, `relationship` |

`handle_new_user()` (trigger on `auth.users`) inserts a profile and the `rider`
role. `request_account_deletion()` marks the profile deleted and anonymises
personal fields while retaining financial records for reconciliation.

## 3. Service areas, services and pricing

| Table | Purpose | Notes |
|---|---|---|
| `service_areas` | operating cities | `name`, `country`, `currency_code`, `timezone`, `is_active` |
| `service_zones` | named circular coverage zones | `service_area_id`, `code`, `name`, `centre_lat`, `centre_lng`, `radius_km`, `is_active` |

| `currencies` | supported currencies | `code`, `symbol`, `decimal_places`, `is_active` |
| `exchange_rates` | auditable conversions | `from_code`, `to_code`, `rate`, `effective_from`; never used implicitly |
| `services` | CHIPI, SOLO variants, FAR | `service_area_id`, `code`, `category`, `max_passengers`, `is_shared`, `is_active` |
| `pricing_rules` | versioned fares | `service_id`, `currency_code`, `base_fare`, `per_km_rate`, `per_minute_rate`, `minimum_fare`, `maximum_distance_km`, `effective_from`, `effective_to` |
| `fare_quotes` | priced quotes | `rider_id`, `service_id`, `pickup/dropoff`, `distance_km`, `breakdown`, `total`, `currency_code`, `expires_at`, `consumed_at` |

Active zones are enforced at both fare-quote creation and booking insertion: pickup and drop-off must each fall inside at least one active zone. If no active zones remain, new quotes are rejected.

Only one pricing rule per service is open (`effective_to is null`) at a time;
`admin_upsert_pricing_rule` closes the previous rule and inserts a new one in
one transaction.

## 4. Drivers

| Table | Purpose | Key columns |
|---|---|---|
| `driver_profiles` | driver identity and state | `user_id`, `full_name`, `phone`, `status`, `is_online`, `rating_avg`, `completed_trips`, `approved_at`, `suspended_reason` |
| `vehicles` | driver vehicles | `driver_id`, `make`, `model`, `year`, `colour`, `registration`, `seats`, `is_verified` |
| `driver_documents` | uploaded documents | `driver_id`, `doc_type`, `storage_path`, `status`, `reviewed_by`, `rejection_reason` |
| `driver_locations` | location history | `driver_id`, `lat`, `lng`, `accuracy_m`, `recorded_at` |
| `driver_latest_locations` (view) | latest point per driver | used by dispatch and live ops |

Documents live in the private `driver-documents` bucket. Access is limited to
the owner and admins; admins receive short-lived signed URLs.

## 5. Bookings, trips and shared rides

| Table | Purpose | Key columns |
|---|---|---|
| `bookings` | rider request and fare snapshot | `reference`, `rider_id`, `service_id`, `status`, `pickup_*`, `dropoff_*`, `distance_km`, `fare_base`, `fare_distance`, `fare_total`, `currency_code`, `payment_method`, `passenger_count`, `requested_at`, `cancelled_at`, `cancellation_reason` |
| `booking_events` | append-only timeline | `booking_id`, `event_type`, `actor_id`, `actor_role`, `payload`, `created_at` |
| `driver_assignments` | offers and assignments | `booking_id`, `driver_id`, `status`, `offered_at`, `responded_at`, `expires_at`; partial unique index prevents two active assignments per booking |
| `trips` | started/completed trip record | `booking_id`, `driver_id`, `status`, `arrived_at`, `started_at`, `completed_at`, `start/end` coordinates |
| `shared_trip_passengers` | CHIPI occupancy | `trip_id`, `booking_id`, `seat_number`, `status`; unique `(trip_id, seat_number)` and capacity trigger |

Constraints:

- `bookings.fare_total >= 0`, `passenger_count between 1 and 8`.
- `protect_booking_financials()` trigger rejects changes to fare, currency or
  rider after creation.
- `check_shared_capacity()` rejects a seat beyond `services.max_passengers`.
- `rider_has_active_booking_with_driver()` prevents duplicate active bookings.

## 6. Money

| Table | Purpose | Key columns |
|---|---|---|
| `payments` | one payment per booking/method | `booking_id`, `rider_id`, `driver_id`, `method`, `status`, `amount`, `currency_code`, `provider`, `provider_reference`, `idempotency_key` (unique), `collected_by_driver`, `paid_at`, `verified_at`, `failure_reason` |
| `payment_transactions` | provider audit | `payment_id`, `provider`, `transaction_type`, `status`, `external_reference`, `request_payload`, `response_payload` |
| `driver_earnings` | earnings ledger | `driver_id`, `booking_id` (unique), `currency_code`, `gross_amount`, `commission_rate`, `commission_amount`, `net_amount`, `earned_at`, `payout_status` |
| `commission_settings` | policy | `service_area_id`, `percentage`, `driver_full_share_until`, `effective_from`, `effective_to`, `notes` |

`check_payment_currency()` and `check_earning_currency()` reject a currency that
differs from the booking. `calculate_commission()` enforces the six-month
full-share window and the 5% cap.

## 7. Administration and settings

| Table | Purpose |
|---|---|
| `platform_settings` | key/value configuration (dispatch mode, radius, timeout, quote TTL, emergency contact, payment provider state, launch date) |
| `administrator_audit_logs` | append-only admin actions with `prev_hash` / `row_hash` chain |

`write_audit_log()` computes the chain. `verify_audit_chain()` returns the
number of broken links (0 = intact). There is no update or delete policy.

## 8. Views

| View | Used by |
|---|---|
| `v_booking_detail` | rider and driver trip screens, admin bookings; joins rider, driver, vehicle and avatar |
| `v_admin_overview` | dashboard counters and revenue |
| `v_live_drivers` | admin live map |
| `v_driver_daily_earnings` | earnings summaries |
| `driver_latest_locations` | dispatch and tracking |

Views run with the invoker's rights, so RLS still applies.

## 9. Functions

**Identity / access**: `has_role`, `is_admin`, `is_super_admin`,
`is_service_role`, `current_driver_id`, `is_assigned_driver`, `is_trip_driver`,
`is_passenger_on_drivers_trip`, `is_booking_rider`, `can_access_booking`.

**Pricing**: `quote_fare`, `round_money`, `calculate_commission`,
`haversine_km`, `road_distance_km`, `expire_stale_quotes`.

**Booking**: `create_booking`, `cancel_booking`, `reject_mutation`.

**Dispatch**: `_eligible_drivers`, `dispatch_booking`, `dispatch_sweep`,
`accept_booking`, `reject_booking`.

**Trip**: `driver_arrived`, `start_trip`, `complete_trip`.

**Money**: `create_payment_intent`, `record_cash_payment`,
`confirm_digital_payment`.

**Driver**: `set_driver_online`, `update_driver_location`,
`prune_driver_locations`, `guard_driver_profile_update`,
`guard_vehicle_update`, `submit_rating`.

**Admin**: `admin_review_document`, `admin_set_driver_status`,
`admin_assign_driver`, `admin_upsert_pricing_rule`, `admin_update_setting`,
`admin_grant_role`, `write_audit_log`, `verify_audit_chain`.

**Account**: `request_account_deletion`.

All privileged functions are `SECURITY DEFINER` with `search_path = public`
pinned, validate the caller and raise typed errors
(`NOT_AUTHORISED`, `BOOKING_ALREADY_ASSIGNED`, `QUOTE_EXPIRED`,
`PAYMENT_AMOUNT_MISMATCH`, …).

## 10. RLS summary

| Table | Rider | Driver | Admin |
|---|---|---|---|
| `profiles` | own row | own row | all |
| `driver_profiles` | approved drivers (limited fields) | own row (guarded update) | all |
| `vehicles` | approved vehicles | own rows | all |
| `driver_documents` | none | own rows | all |
| `bookings` | own rows | assigned/offered rows | all |
| `booking_events` | own booking | assigned booking | all |
| `driver_assignments` | own booking | own assignments | all |
| `payments`, `driver_earnings` | own payments | own earnings | all |
| `fare_quotes` | own quotes | none | all |
| `notifications` | own rows | own rows | own rows |
| `services`, `pricing_rules`, `currencies`, `service_areas` | read active | read active | read/write |
| `platform_settings` | read | read | read/write |
| `administrator_audit_logs` | none | none | read |

Every table has RLS enabled. Policies are in
`supabase/migrations/20260101000008_rls.sql` and verified by
`supabase/tests/sql/06_security.sql`.

## 11. Retention

- `driver_locations` is pruned by `prune_driver_locations()` (default 30 days).
- `notifications` older than 90 days can be deleted by a scheduled job.
- Financial records (`payments`, `payment_transactions`, `driver_earnings`,
  `bookings`) are retained for reconciliation and are never hard-deleted by the
  application.
- Account deletion anonymises the profile but keeps booking and payment rows
  with the original ids for audit.

## 12. Migration policy

- Migrations are forward-only and idempotent where practical
  (`create table if not exists`, `drop policy if exists`).
- Destructive changes require a new migration and a backup.
- `supabase/tests/run.sh` rebuilds a throw-away database from scratch on every
  run, so a broken migration fails CI immediately.
