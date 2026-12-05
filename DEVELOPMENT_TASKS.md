# SLIDE Development Tasks

Status legend: `[x]` done, `[~]` implemented but awaiting external credentials,
`[ ]` open.

## Phase 1 — Foundation

- [x] Inspect repository and define architecture
- [x] Flutter project with Material 3, Riverpod, GoRouter
- [x] Brand theme (black/lime/white), logo, typography, core widgets
- [x] Supabase migrations for every domain
- [x] Seed Beitbridge, currencies, services and fares
- [x] GitHub Actions: format, analyze, test, debug APK, release AAB
- [x] Documentation set

## Phase 2 — Authentication and roles

- [x] Rider registration, login, logout, password reset request and new-password completion
- [x] Profile management and account deletion request
- [x] Driver registration through onboarding
- [x] Admin role bootstrap and role-based routing
- [x] RLS for profiles, roles, bookings, payments, documents
- [x] Guards against self-approval and privilege escalation

## Phase 3 — Rider application

- [x] Home map with current location
- [x] Pickup and destination selection, landmarks, saved places
- [x] Service selection and live server fare quote
- [x] Currency displayed before confirmation
- [x] Booking creation and driver search
- [x] Driver details, vehicle details and live location
- [x] Cancellation with policy window
- [x] Trip progress and completion
- [x] Rating and payment confirmation
- [x] History with receipts and cancelled trips
- [x] Notifications screen
- [x] Safety screen with emergency contact

## Phase 4 — Driver application

- [x] Onboarding form (identity, licence, vehicle)
- [x] Document upload to private storage
- [x] Verification status and approval gate
- [x] Online/offline toggle with location updates
- [x] Offer list with pickup, destination, distance and fixed fare
- [x] Accept/reject with server-side expiry
- [x] Navigate, arrived, start, complete
- [x] Cash collection at the confirmed fare
- [x] Earnings summary (today, week, month, total)
- [x] Earnings ledger with commission breakdown
- [x] Driver profile, vehicle and documents
- [x] Shared passenger list for CHIPI

## Phase 5 — Dispatch and realtime

- [x] Eligibility rules (status, online, freshness, seats, service area)
- [x] Nearest-driver dispatch
- [x] Broadcast dispatch
- [x] Atomic acceptance with row locking
- [x] Offer timeout and re-dispatch
- [x] Stale GPS handling
- [x] Location pruning
- [x] Realtime subscriptions with restart recovery
- [x] In-app notifications on every transition
- [ ] FCM transport (needs Firebase project)

## Phase 6 — Payments and finance

- [x] Cash payment recording at the confirmed amount
- [x] Payment and transaction records with currency
- [x] Driver earnings ledger with gross/commission/net
- [x] Commission policy (0% until six months, max 5%, no retroactive changes)
- [x] Idempotent payment confirmation
- [x] Amount verification and duplicate protection
- [x] Payment intent Edge Function (provider adapter)
- [x] Signed webhook Edge Function
- [ ] Digital payments excluded from cash-only pilot; future provider integration requires onboarding
- [ ] InnBucks excluded from cash-only pilot
- [ ] Card payments excluded from cash-only pilot
- [ ] Refund and reconciliation UI (records exist; provider APIs needed)

## Phase 7 — Admin dashboard

- [x] Overview counters and revenue
- [x] Driver list, search, document review, approve/reject/suspend
- [x] Vehicle verification
- [x] Rider list and suspension
- [x] Live map with online drivers and active bookings
- [x] Failed dispatch list and manual assignment
- [x] Pricing editor with versioned rules
- [x] Currency list
- [x] Payments and earnings ledger
- [x] Commission policy display
- [x] Platform settings (dispatch mode, radius, timeout, quote TTL, safety, launch date)
- [x] Payment provider status (pending until configured)
- [x] Audit log viewer
- [ ] Financial CSV export
- [ ] Service area creation UI (schema supports it; seed/insert currently)

## Phase 8 — Security and testing

- [x] RLS on every table
- [x] Server-side fare and state validation
- [x] Atomic assignment test
- [x] Fare tampering test
- [x] Currency mismatch test
- [x] Duplicate payment/webhook test
- [x] Shared capacity test
- [x] Account deletion path
- [x] Audit hash chain
- [x] 23 Dart tests
- [x] 99 SQL assertions
- [x] Server-side per-user rate limiting for fare quotes and booking creation
- [ ] External penetration test
- [ ] Load test with 20+ drivers

## Phase 9 — Release preparation

- [x] Debug APK build
- [x] CI artifact upload
- [x] Release signing configuration in Gradle (fails closed without a real keystore)
- [x] Signing and secrets documentation
- [ ] Android keystore generation and GitHub signing secrets (operator task)
- [ ] Play Console listing and testing track
- [ ] Release AAB build with production signing
- [ ] iOS build on macOS
- [ ] App Store submission
- [ ] Domain and admin hosting
- [ ] Production Supabase project and monitoring

## Documentation

- [x] README
- [x] ARCHITECTURE
- [x] DATABASE_SCHEMA
- [x] SECURITY
- [x] DEPLOYMENT
- [x] TESTING
- [x] PROJECT_STATUS
- [x] FINAL_DELIVERY_REPORT
- [x] AGENTS.md
- [x] Edge Functions README
