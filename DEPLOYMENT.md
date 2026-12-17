# SLIDE Deployment

This guide takes a clean checkout to a running pilot. Steps marked **blocked**
need credentials or accounts that are not in this repository.

## 1. Prerequisites

- Flutter 3.50.1 (stable), Dart 3.9
- Supabase CLI 2.x and a Supabase project
- Java 17 and the Android SDK (platform 35/36, build-tools 35/36) for Android
- macOS with Xcode 15+ for iOS
- A PostgreSQL client (`psql`) for seed and verification

## 2. Supabase project

1. Create a project at <https://supabase.com/dashboard>.
2. Copy the project URL and **anon** key. Never copy the service-role key into
   the app.
3. Apply migrations:

```bash
supabase link --project-ref <ref>
supabase db push
```

Or apply manually:

```bash
for f in supabase/migrations/*.sql; do
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$f"
done
```

4. Seed the launch market:

```bash
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/seed.sql
```

The seed creates:

- service area **Beitbridge** with operating currency **ZAR**
- currencies ZAR, USD, ZWG
- services CHIPI (R15), SOLO Town–Border (R25), SOLO local (R40),
  SOLO Lutumba (R120), FAR (R15 + R10/km)
- platform settings (auto nearest dispatch, 10 km radius, 30 s timeout,
  300 s quote validity)
- commission policy: 0% until six months after launch, cap 5%

5. Create the first administrator:

```sql
-- after the person has signed up in the app
insert into public.user_roles (user_id, role)
values ('<auth-user-uuid>', 'super_admin');
```

Then sign in again; `RoleHome` opens the admin dashboard. Further roles are
granted from the dashboard or with `admin_grant_role`.

## 3. Auth configuration

In Supabase → Authentication:

- Enable the Email provider. Phone OTP is not part of the current SLIDER authentication flow.
- Enable the Google provider and add the Google OAuth **Web application** client ID
  and client secret from Google Cloud Console.
- In Google Cloud Console, configure the authorized redirect URI as
  `https://uhqjqtgqtbmvklcmnfeo.supabase.co/auth/v1/callback`. Add the production
  web origin to Authorized JavaScript origins where applicable.
- In Supabase → Authentication → URL Configuration, set the Site URL to the
  production web origin and add these Redirect URLs:
  `com.slide.slide://login-callback/` and the exact production web origin
  (plus any required preview origin used for testing).
- In Google Cloud OAuth consent screen, complete the app details and publish
  the consent screen or add the intended test accounts while it remains in
  testing mode.
- The Android app already declares the `com.slide.slide://login-callback/`
  deep link. The Flutter web build returns to its current origin after OAuth.
- The same native callback is used for email confirmation and password recovery.
- Require email confirmation for production. Google accounts are verified by
  Google and do not use the email-confirmation screen.
- Enable Supabase Auth rate limits and CAPTCHA.
- Enforce MFA for administrator accounts.

## 4. Storage

Migrations create two buckets:

| Bucket | Public | Use |
|---|---|---|
| `avatars` | yes | profile images |
| `driver-documents` | no | ID, licence, vehicle papers |

Confirm the bucket-level file size limit (recommended 10 MB) and allowed MIME
types (`image/jpeg`, `image/png`, `application/pdf`) in the dashboard.

## 5. Edge Functions

```bash
# No payment provider functions are needed for the cash-only pilot.
# Keep payment-intent deployed only if you want its explicit HTTP 410 response.
# Do not deploy payment-webhook until a provider is officially onboarded.
```

Secrets (see `supabase/functions/README.md`):

```bash
supabase secrets set \
  ECOCASH_API_URL=... ECOCASH_API_KEY=... ECOCASH_MERCHANT_ID=... \
  INNBUCKS_API_URL=... INNBUCKS_API_KEY=... \
  CARD_API_URL=... CARD_API_KEY=... \
  WEBHOOK_SECRET_ECOCASH=... WEBHOOK_SECRET_INNBUCKS=... WEBHOOK_SECRET_CARD=... \
  PUBLIC_FUNCTIONS_URL=https://<ref>.supabase.co/functions/v1
```

The Beitbridge pilot is cash-only. Digital payment methods are hidden in the
app, the database rejects non-cash bookings, and `payment-intent` returns
HTTP 410. Do not deploy or enable digital payment methods during this pilot.
Digital providers can be reintroduced after official onboarding and end-to-end
verification.

## 6. Realtime

Realtime is enabled by migration for `bookings`, `driver_assignments`,
`driver_latest_locations` and `notifications`. In the dashboard confirm the
`supabase_realtime` publication includes them. If you use private realtime
authorization, keep the existing RLS policies.

## 7. Scheduled jobs

Enable `pg_cron` and schedule housekeeping:

```sql
select cron.schedule('slide-dispatch-sweep', '*/1 * * * *',
  $$select public.dispatch_sweep();$$);
select cron.schedule('slide-prune-locations', '0 3 * * *',
  $$select public.prune_driver_locations(30);$$);
select cron.schedule('slide-expire-quotes', '*/5 * * * *',
  $$select public.expire_stale_quotes();$$);
```

## 8. Flutter build

```bash
cd app
flutter pub get
flutter build apk --debug \
  --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-key>
```

For production:

```bash
flutter build appbundle --release \
  --dart-define=APP_ENV=production \
  --dart-define=SUPABASE_URL=... \
  --dart-define=SUPABASE_ANON_KEY=... \
  --dart-define=MAP_PROVIDER=google \
  --dart-define=GOOGLE_MAPS_API_KEY=...
```

The artifact is `app/build/app/outputs/bundle/release/app-release.aab`.

### Android signing

Generate a keystore once, offline:

```bash
keytool -genkey -v -keystore slide-release.jks -alias slide \
  -keyalg RSA -keysize 2048 -validity 10000
```

On Windows PowerShell, generate the keystore in a private folder (not inside
the repository):

```powershell
keytool -genkeypair -v -keystore "$PWD\slider-release.jks" -alias slider `
  -keyalg RSA -keysize 2048 -validity 10000
$bytes = [IO.File]::ReadAllBytes("$PWD\slider-release.jks")
[Convert]::ToBase64String($bytes) | Set-Clipboard
```

In GitHub → Settings → Secrets and variables → Actions, create these repository
secrets. Paste the Base64 value from the clipboard into the first one; enter the
passwords directly in GitHub and never send them in chat:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS` (value: `slider`)
- `ANDROID_KEY_PASSWORD`

Also confirm `SUPABASE_URL` and `SUPABASE_ANON_KEY` exist as Actions secrets.
Do not create a service-role secret in GitHub Actions or include it in the app.

Create `app/android/key.properties` locally (git-ignored):

```properties
storeFile=/absolute/path/slide-release.jks
storePassword=...
keyAlias=slider
keyPassword=...
```

`build.gradle.kts` now fails release tasks if this file or its keystore is
missing. Debug signing is never accepted for a release build.

GitHub secrets for the release workflow:

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Base64 contents of `slider-release.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password |
| `ANDROID_KEY_ALIAS` | `slider` |
| `ANDROID_KEY_PASSWORD` | key password |
| `SUPABASE_URL` | project URL |
| `SUPABASE_ANON_KEY` | anon key |
| `GOOGLE_MAPS_API_KEY` | optional |

Back up the keystore and passwords offline. Losing them blocks store updates.

**Blocked:** Play Console account, app listing, content rating, data-safety
form, closed testing track and production review.

### iOS

**Blocked:** requires macOS and an Apple Developer account.

1. On macOS: `flutter build ios --release --no-codesign` to verify compilation.
2. Open `app/ios/Runner.xcodeproj` in Xcode, set the team and bundle id
   (`com.slide.slide`).
3. Enable Push Notifications and Background Modes (location) capabilities.
4. Add the Google Maps API key to `AppDelegate` if using Google tiles.
5. `flutter build ipa --release` with automatic signing, then upload with
   Transporter or Xcode Organizer.
6. Complete App Store Connect privacy details, location usage strings and
   review notes explaining background location for drivers.

No IPA is produced in this environment. Do not claim an iOS build until these
steps run on macOS with signing.

## 9. Admin web

The admin dashboard is the same Flutter app:

```bash
flutter build web --release \
  --dart-define=APP_ENV=production \
  --dart-define=SUPABASE_URL=... \
  --dart-define=SUPABASE_ANON_KEY=...
```

Deploy `build/web` to any static host (Netlify, Cloudflare Pages, S3). Set the
Supabase Auth site URL to that origin. Admins land on `/admin` after sign-in;
non-admin accounts are routed to the rider or driver shell.

**Blocked:** domain registration and hosting account.

## 10. Push notifications (FCM)

**Blocked:** Firebase project.

1. Create a Firebase project and add Android app `com.slide.slide` and the iOS
   bundle.
2. Download `google-services.json` into `app/android/app/` and
   `GoogleService-Info.plist` into `app/ios/Runner/`.
3. Add `firebase_messaging` and `firebase_core` to `pubspec.yaml`.
4. Store the FCM server key in Supabase secrets and add an Edge Function that
   sends on `notifications` insert.
5. Add the device token table and registration flow.

In-app notifications already work through the `notifications` table and the
realtime subscription; only the transport to the OS is missing.

## 11. Maps

- Default: OpenStreetMap raster tiles, no key, attribution shown.
- Google: set `MAP_PROVIDER=google` and `GOOGLE_MAPS_API_KEY`. Restrict the key
  to the Android/iOS bundle IDs and the web origin.
- For turn-by-turn navigation, replace the Google Maps URL intent with the
  Directions SDK; the data model and fare logic do not change.

**Blocked:** Google Cloud billing and API key.

## 12. Monitoring and backups

- Enable Supabase daily backups (or PITR on a paid plan).
- Add uptime checks for the API and the admin web.
- Monitor Edge Function errors and `payment_transactions` failures.
- Alert on `verify_audit_chain() > 0` and on a spike in `no_drivers`.
- Review `administrator_audit_logs` weekly.

## 13. Cost expectations (free tiers)

| Service | Free tier | Watch out for |
|---|---|---|
| Supabase | 2 projects, 500 MB DB, 1 GB storage | Realtime connections, egress, function invocations |
| Google Maps | $200 monthly credit (legacy) | Tile requests once the credit ends |
| Firebase | Spark plan | FCM is unlimited on Spark; Blaze needed for scale |
| GitHub Actions | 2000 minutes/month private | Android builds use 5–10 min each |
| Hosting | Netlify/Cloudflare free tier | Bandwidth on launch day |

Budget for a paid Supabase plan and provider transaction fees before launch.

## 14. Go-live checklist

- [ ] Migrations and seed applied to production
- [ ] First `super_admin` created; MFA enabled
- [ ] RLS tests pass against the production schema
- [ ] Storage buckets and limits confirmed
- [ ] Cash flow tested with real drivers
- [ ] Digital providers live or clearly disabled in the app
- [ ] Dispatch radius and timeout tuned for Beitbridge
- [ ] Emergency contact number configured
- [ ] Android release keystore generated, backed up and registered
- [ ] Debug APK installed on a physical device and a full trip completed
- [ ] iOS build and store submission completed (or explicitly out of scope)
- [ ] Privacy policy, terms and support channel published
- [ ] Backups and monitoring active
