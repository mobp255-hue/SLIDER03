# SLIDE Architecture

## 1. System context

```
┌──────────────────────────┐        ┌──────────────────────────┐
│  Flutter app (Android,   │        │  React Admin Web         │
│  iOS, Web)               │        │  (admin-web/)            │
│  rider · driver · admin  │        │                          │
└───────────┬──────────────┘        └───────────┬──────────────┘
            │ HTTPS / Realtime                  │
            ▼                                   ▼
┌─────────────────────────────────────────────────────────────┐
│ Supabase                                                     │
│  Auth (JWT) · PostgREST · Realtime · Storage · Edge Functions│
└───────────┬─────────────────────────────────────────────────┘
            ▼
┌─────────────────────────────────────────────────────────────┐
│ PostgreSQL                                                   │
│  tables · RLS · SECURITY DEFINER functions · views · triggers│
└─────────────────────────────────────────────────────────────┘
            ▲
            │ signed webhooks
┌───────────┴──────────────┐
│ Payment providers        │
│ EcoCash · InnBucks · Card│
└──────────────────────────┘
```

The mobile/browser client never holds the service-role key. Every privileged
operation is a `SECURITY DEFINER` database function that checks `auth.uid()`,
roles and state before writing.

## 2. Browser administration

`admin-web/` is a separate React + Vite operations dashboard for desktop and mobile browsers. It shares the existing Supabase project with the Flutter app; it does not create a second backend. The browser uses only the Supabase anon/publishable key, checks the signed-in user's `admin` or `super_admin` role, and performs privileged changes through audited `admin_*` RPCs. It can initialize missing Beitbridge launch reference data, manage active service areas and geofenced zones, configure passenger services and fares, review drivers/documents/vehicles, monitor rides, and manage platform settings.

Host the Admin portal as a separate Cloudflare Pages project connected to the `build/slide-platform` branch, with `admin-web` as its root directory. This keeps the existing GitHub Pages root site unchanged. Never put the Supabase service-role key in the Vite build or browser.

## 3. Flutter application

Clean-ish architecture per feature:

```
features/<feature>/
  data/          repositories (Supabase queries and RPC calls)
  state/         Riverpod providers and controllers
  presentation/  screens and widgets
core/
  config/        compile-time and runtime configuration
  models/        immutable models with fromJson
  router/        GoRouter, auth redirect, role dispatch
  services/      location, notifications, document upload
  theme/         Material 3 dark theme, brand colours
  widgets/       logo, map, buttons, cards, pills, states
```

- **State**: Riverpod. `FutureProvider` for reads, `StreamProvider` for realtime
  and auth, `StateNotifier`/`AsyncNotifier` for multi-step flows.
- **Navigation**: GoRouter. A redirect guards every route on
  `auth.currentSession`; `RoleHome` dispatches to rider, driver or admin based
  on `sessionProvider`.
- **Models**: explicit `fromJson`; money is kept as `num` and never converted
  implicitly. `Money.format` renders the stored currency code.
- **Offline**: connectivity is monitored; screens show an offline banner and
  reads retry. Critical state lives in PostgreSQL, so an app restart restores
  the active booking from `v_booking_detail`.

## 4. Identity and roles

- Supabase Auth owns credentials. `handle_new_user()` creates `profiles` and a
  default `rider` role.
- `user_roles` supports `rider`, `driver`, `admin`, `super_admin`.
- `is_admin()`, `is_super_admin()`, `current_driver_id()`, `is_assigned_driver()`
  and `can_access_booking()` are the primitives used by RLS and RPC guards.
- Driver onboarding creates `driver_profiles` with status `pending`. A driver
  cannot go online or receive offers until an administrator sets `approved`.
- `guard_driver_profile_update()` blocks self-approval, self-suspension and
  rating manipulation.

## 5. Fare quoting

```
rider picks pickup + destination
        │
        ▼
quote_fare(service_id, pickup, dropoff)   [SECURITY DEFINER]
  · resolves service area and operating currency
  · validates pickup and drop-off against active service-zone radii
  · picks the active pricing rule (effective_from <= now < effective_to)
  · fixed services: base fare
  · distance services: max(minimum, base + per_km × road distance)
  · validates maximum distance
  · writes fare_quotes with expires_at and a full breakdown
        │
        ▼
client displays quote.currency_code and quote.total
        │
        ▼
create_booking(quote_id, ...)
  · re-reads the quote, rejects expired or reused quotes
  · copies fare and currency into bookings (immutable snapshot)
  · writes booking_events
```

Client-supplied amounts are never accepted. `protect_booking_financials()`
rejects updates to fare fields on `bookings`; pricing changes only affect new
quotes. `fare_quotes` keeps the calculation breakdown for audit.

## 6. Dispatch

Two modes, selected in `platform_settings.dispatch_mode`:

**Automatic nearest** — `dispatch_booking()` calls `_eligible_drivers()`, which
filters on:

- driver status `approved` and not suspended
- `is_online` and a location fresher than the staleness window
- service area match
- vehicle verified, sufficient seats, service compatibility
- no other active booking

It orders by haversine distance, writes a `driver_assignments` row with
`status='offered'` and an expiry, and notifies the driver.

**Broadcast** — the booking is offered to all eligible drivers. The first
`accept_booking()` wins.

**Atomicity** — `accept_booking()` locks the booking row
(`SELECT … FOR UPDATE`), verifies the assignment is still `offered`, that the
booking is still unassigned, and that the driver has no other active booking.
It then flips the booking to `assigned` and the assignment to `accepted` in one
transaction. A second driver receives `BOOKING_ALREADY_ASSIGNED`. The SQL
concurrency test launches parallel accepts and asserts exactly one winner.

`dispatch_sweep()` expires stale offers and re-dispatches or marks
`no_drivers`. Administrators can assign manually through `admin_assign_driver`,
which uses the same locking rules.

## 7. Trip lifecycle

```
requested → searching → assigned → driver_arriving → driver_arrived
          → in_progress → completed
          ↘ cancelled / no_drivers / expired
```

Each transition is an RPC that verifies actor and current state:

| RPC | Actor | Guard |
|---|---|---|
| `accept_booking` | driver | offered assignment, still unassigned |
| `reject_booking` | driver | offered assignment |
| `driver_arrived` | assigned driver | status `assigned`/`driver_arriving` |
| `start_trip` | assigned driver | status `driver_arrived` |
| `complete_trip` | assigned driver | status `in_progress` |
| `cancel_booking` | rider, driver, admin | policy window and state |
| `record_cash_payment` | assigned driver | completed trip, amount = fare |

Every transition writes `booking_events` and `notifications`.

## 8. Payments and earnings

- **Cash**: `record_cash_payment` stores amount, currency, collector and trip,
  marks the payment `paid`, and inserts a `driver_earnings` row.
- **Digital**: `create_payment_intent` creates a `pending` payment with a
  unique idempotency key. `payment-intent` (Edge Function) calls the provider
  with server-held credentials. Only `payment-webhook`, after HMAC
  verification, calls `confirm_digital_payment`, which:
  - is idempotent (returns early if already paid),
  - rejects amount mismatches,
  - writes `payment_transactions`,
  - creates the earnings row.
- **Commission**: `calculate_commission(area, at)` reads
  `commission_settings`. Before `driver_full_share_until` the rate is 0; after
  that it is capped at 5%. The rate is snapshotted into `driver_earnings` so
  later changes never rewrite history.
- **Currency safety**: payments, earnings and bookings each store
  `currency_code`; triggers (`check_payment_currency`,
  `check_earning_currency`) reject mismatches with the booking. No conversion
  happens implicitly.

## 9. Realtime

The app subscribes to:

- `bookings` for its own rows (status changes),
- `driver_assignments` for offers,
- `driver_latest_locations` for live tracking,
- `notifications` for the bell.

Because critical state is persisted, a dropped socket or app restart recovers
by refetching `v_booking_detail`. Duplicate realtime events are harmless:
screens are driven by persisted status, not by event counts. Location writes are
pruned (`prune_driver_locations`) and stale positions are ignored by dispatch.

## 10. Maps

`SlideMap` is provider-agnostic. It renders OpenStreetMap raster tiles by
default. With `MAP_PROVIDER=google` and `GOOGLE_MAPS_API_KEY` it uses Google's
2D tile endpoint. Pickup/destination selection, distance display and fare
calculation do not depend on the tile provider; road distance is computed
server-side with a haversine + road-factor function and can be swapped for a
Directions API adapter later.

## 11. Flutter admin module

The same Flutter app, built for web, renders `AdminShell` when the session has
an admin role. Layout adapts: navigation rail on desktop, drawer on small
screens. Every mutation goes through an admin RPC that writes
`administrator_audit_logs` with a hash chain (`prev_hash` → `row_hash`);
`verify_audit_chain()` reports tampering.

## 12. Failure handling

| Failure | Handling |
|---|---|
| No network | Offline banner; reads retry; writes surface a clear error |
| Duplicate booking submission | Button disables while pending; quote is single-use |
| Two drivers accept | Row lock; one wins, the other gets a typed error |
| App killed mid-trip | State is in PostgreSQL; restart reloads the active trip |
| Stale GPS | Dispatch ignores locations older than the configured window |
| Provider webhook replay | `confirm_digital_payment` is idempotent |
| Expired fare quote | `create_booking` rejects it and asks for a new quote |
| Admin mistake | Audit log is append-only and hash-chained |

## 13. Key decisions

- **Server-authoritative fares** — the client may display but never compute the
  charged amount.
- **PostgreSQL as the workflow engine** — state machines live in RPCs so every
  client (mobile, web, future integrations) obeys the same rules.
- **No silent currency conversion** — every money row carries its currency.
- **One codebase, three roles** — reduces drift between rider and driver
  releases; admin is a responsive web build of the same app.
- **OpenStreetMap by default** — the app is usable without a billing-enabled
  Google key; Google tiles are a configuration switch.
