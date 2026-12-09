# SLIDE Security

Security is enforced in depth: the client validates for usability, the database
is the authority, and privileged side effects only happen in controlled server
code.

## 1. Assets

| Asset | Sensitivity |
|---|---|
| Rider and driver accounts, phone numbers | Personal data |
| Driver documents (ID, licence, vehicle papers) | High — identity documents |
| Live location while online/on trip | High — real-time personal data |
| Payment records and references | Financial |
| Administrator sessions | Highest — full operational control |
| Supabase service-role key | Critical — never leaves the server |

## 2. Threats and controls

### Account takeover

- Supabase Auth handles password hashing, session refresh and reset tokens.
- Passwords require at least 8 characters with letters and numbers.
- Password reset uses Supabase's email flow; no custom token handling.
- Sessions persist in secure storage; sign-out clears the session and stops
  location updates.
- Suspended profiles cannot authenticate into operational flows: the session
  provider and RLS deny access.

### Privilege escalation

- Roles live in `user_roles`, not in client metadata.
- `has_role`, `is_admin` and `is_super_admin` are the only role checks; they
  read the table as the definer.
- `guard_profile_update` and `guard_driver_profile_update` block users from
  changing their own roles, driver status, approval fields, rating or earnings.
- `admin_grant_role` requires `super_admin`; admins cannot grant roles.
- Client-side route guards are convenience only; every table and RPC enforces
  the same rules.

### Data leakage between users

- RLS is enabled on every table.
- Riders see only their own bookings, payments, quotes, notifications and
  emergency contacts.
- Drivers see their own documents, vehicles, earnings and the bookings assigned
  to them. They cannot read unrelated riders' profiles.
- `v_booking_detail` is invoker-rights, so the underlying policies apply.
- `driver-documents` is a private bucket; admins use signed URLs valid for one
  hour.

### Fare manipulation

- Fares are computed by `quote_fare` from active `pricing_rules`; the client
  never sends a price.
- `create_booking` consumes a server quote and copies the total and currency.
- `protect_booking_financials` rejects updates to fare fields.
- Drivers cannot alter fares; `complete_trip` reads the stored fare.
- A pricing change closes the old rule and never edits historical bookings.

### Dispatch abuse

- `accept_booking` locks the booking row and re-checks state, assignment and
  driver availability inside the transaction.
- Partial unique indexes prevent two active assignments for a booking.
- A driver with an active trip is excluded from `_eligible_drivers`.
- Acceptance timeouts and offer expiry are enforced server-side.

### Payment fraud

- Cash amounts must equal the stored fare; the driver cannot record a different
  amount.
- Digital payments start as `pending`. Only `confirm_digital_payment` can mark
  them `paid`, and it requires service role or admin.
- The webhook verifies an HMAC-SHA256 signature over the raw body with a
  constant-time comparison.
- Amounts are re-checked against the payment; mismatches raise an error and the
  event is logged.
- `confirm_digital_payment` is idempotent: a replayed webhook returns the
  existing payment and never creates a second earning.
- `payments.idempotency_key` is unique, preventing duplicate intents.
- The client never treats a provider redirect or client response as proof of
  payment.

### Document upload abuse

- Uploads go to a private bucket under the driver's own folder.
- Storage policies allow insert only where `owner = auth.uid()` and read only
  for the owner or an admin.
- Storage enforces a 10 MB maximum and JPEG-only uploads; the insert policy
  also requires the object path to begin with the authenticated driver's id.
- Documents are reviewed by an administrator; rejection requires a reason.

### Audit tampering

- `administrator_audit_logs` has no update or delete policy.
- Each row stores `prev_hash` and `row_hash`; `verify_audit_chain()` checks both
  the previous-row link and the recomputed row hash. Writes are serialized to
  prevent concurrent administrator actions from forking the chain.
- The audit writer is not executable by API roles; role changes must use the
  audited `admin_grant_role()` workflow.
- Admin RPCs call `write_audit_log()` in the same transaction as the change.

### Secret exposure

- No keys, passwords or keystores are committed.
- The app only ever uses the anon key, supplied with `--dart-define` or entered
  on the local setup screen.
- Service-role access exists only inside Edge Functions, read from Supabase
  secrets.
- CI secrets are referenced by name; the release keystore is base64-decoded at
  build time into the runner's temp directory.

## 3. Transport and storage

- All traffic is HTTPS. Supabase enforces TLS.
- `flutter_secure_storage` holds the session on device.
- Location history is pruned by `prune_driver_locations()`; the app stops
  location updates when the driver goes offline or signs out.
- Rider location is only shared with the assigned driver for the duration of
  the trip.

## 4. Input validation

- Server-side validation in every RPC: state checks, ownership checks, amount
  checks and enum casts.
- The client mirrors validation for UX (email, phone, password, registration,
  positive numbers) but never replaces server checks.
- Free-text fields (addresses, notes, rejection reasons) are stored as text and
  rendered as text, not HTML.
- Typed exceptions map to user-facing messages without leaking internals.

## 5. Rate limiting

Supabase Auth applies its own rate limits to sign-up, sign-in and reset emails.
PostgREST and Edge Functions sit behind the platform gateway.

- Database triggers now apply per-user limits: 40 fare quotes and 8 booking
  creations per 10 minutes. Counters are stored in a table inaccessible to API
  roles and are enforced server-side.
- Enable Supabase Auth rate limits and CAPTCHA in the dashboard.
- Provider webhook IP allowlists remain dependent on the selected provider.

## 6. Privacy

- Account deletion anonymises `profiles` and marks `deleted_at`; financial
  records remain for reconciliation.
- Location is collected only while the driver is online or on a trip.
- No third-party analytics or ad SDKs are included.
- Data exports for administrators are limited to operational fields; documents
  require an explicit signed URL.
- A production deployment must publish a privacy policy and obtain consent for
  location and document processing under Zimbabwe's Data Protection Act.

## 7. Operational security

- Separate Supabase projects for staging and production.
- Rotate the service-role key if it is ever exposed; rotate provider secrets
  after staff changes.
- Restrict dashboard access with MFA.
- Back up the database daily and test restores.
- Review `administrator_audit_logs` and `payment_transactions` weekly.
- Use least-privilege roles: only one `super_admin`, a small `admin` group.

## 8. Security checklist before launch

- [ ] Supabase Auth email/phone templates configured with the SLIDE domain
- [ ] Supabase Auth rate limits and CAPTCHA enabled in the dashboard
- [ ] MFA required for administrator accounts
- [ ] Production service-role key stored only in Supabase secrets
- [x] Digital payment initiation disabled for the cash-only pilot
- [ ] Edge Functions deployed with only the secrets required by enabled services
- [ ] Provider IP allowlists and signature schemes confirmed against official docs
- [ ] RLS tests run against the production schema
- [ ] Penetration test of booking, dispatch and payment flows
- [ ] Backup and restore rehearsal completed
- [ ] Incident response contacts documented
- [ ] Privacy policy and terms published
- [ ] Account deletion verified end to end
- [ ] Android keystore generated, backed up offline and registered with Play App Signing

## 9. Known gaps

| Gap | Risk | Mitigation |
|---|---|---|
| No IP-level/anonymous abuse throttling in database RPCs | Distributed abuse across accounts | Enable Supabase Auth CAPTCHA and gateway rate limits; monitor abuse |
| FCM not wired | Notifications only in-app | Configure Firebase and a send function |
| Google Maps key absent | OSM tiles used | Acceptable; configure for production |
| Digital providers not live | Only cash works | Provider onboarding required |
| No independent penetration test | Unknown unknowns | Commission before launch |
| Email confirmation required; phone verification is not used | Fake email accounts possible | Require email confirmation, auth rate limits and CAPTCHA |
| iOS not built | No iOS distribution | Requires macOS + Apple account |

These gaps are tracked in [`FINAL_DELIVERY_REPORT.md`](FINAL_DELIVERY_REPORT.md).
