# Supabase Edge Functions

| Function | Purpose | Auth |
|---|---|---|
| `payment-intent` | Creates the payment record, then initiates the provider request using secrets held server-side | Supabase JWT (rider) |
| `payment-webhook` | Verifies provider HMAC signature and confirms payment server-side | Provider signature, deploy with `--no-verify-jwt` |

## Deploy

```bash
supabase functions deploy payment-intent
supabase functions deploy payment-webhook --no-verify-jwt
```

## Required secrets

```
supabase secrets set \
  ECOCASH_API_URL=... ECOCASH_API_KEY=... ECOCASH_MERCHANT_ID=... \
  INNBUCKS_API_URL=... INNBUCKS_API_KEY=... \
  CARD_API_URL=... CARD_API_KEY=... \
  WEBHOOK_SECRET_ECOCASH=... WEBHOOK_SECRET_INNBUCKS=... WEBHOOK_SECRET_CARD=... \
  PUBLIC_FUNCTIONS_URL=https://<project>.supabase.co/functions/v1
```

Until these are set, `payment-intent` returns HTTP 503 with
`provider_not_configured` and the app shows the provider as pending. No payment
is ever marked paid from a client response; only the signed webhook can do that.


## Textbee phone OTP (Supabase Auth Send SMS Hook)

The `send-sms` Edge Function delivers Supabase-generated phone OTPs through a
registered Android phone and its SIM. Supabase Auth remains responsible for
generating, expiring, and verifying every OTP. Email/password authentication
and the existing Gmail SMTP confirmation flow remain unchanged. The Flutter app
now routes signed-in users to Account until their phone is verified.

### 1. Prepare the Textbee gateway

1. Create and verify your account at https://textbee.dev.
2. Install the Textbee Android app from https://textbee.dev/download on the
   phone containing the Econet SIM (Android 7.0 or newer).
3. Sign in and register the phone as a device. Grant SMS and background-running
   permissions, keep the phone online, disable battery optimization for
   Textbee, and set it as the default device. If the phone has two SIMs, set
   Econet as the default SMS SIM.
4. Generate an API key in the Textbee dashboard. Do not put it in Flutter or
   commit it to this repository.
5. Send a test SMS from the Textbee dashboard before connecting Supabase.

### 2. Deploy the Edge Function

Set the provider API key as a Supabase Edge Function secret:

```bash
npx supabase secrets set --project-ref uhqjqtgqtbmvklcmnfeo TEXTBEE_API_KEY='YOUR_TEXTBEE_API_KEY'
npx supabase functions deploy send-sms --project-ref uhqjqtgqtbmvklcmnfeo --no-verify-jwt
```

Do not paste the real key into source files, GitHub Actions variables exposed to
build logs, or this README.

### 3. Configure the Supabase Auth hook

1. Open Supabase Dashboard → Authentication → Hooks.
2. Add a **Send SMS** hook and choose **HTTP Endpoint**.
3. Use this endpoint (replace the project ref if deploying elsewhere):

   `https://uhqjqtgqtbmvklcmnfeo.supabase.co/functions/v1/send-sms`

4. Let Supabase generate the Standard Webhooks signing secret for this hook.
5. Copy that exact secret into the Edge Function secrets:

   ```bash
   npx supabase secrets set --project-ref uhqjqtgqtbmvklcmnfeo SEND_SMS_HOOK_SECRET='v1,whsec_YOUR_GENERATED_SECRET'
   ```

6. Save/enable the hook. The function is deployed with JWT verification disabled
   because Auth hooks run before a user JWT is issued; the function verifies the
   Supabase Standard Webhooks signature instead.

Never use a hand-made bearer token in place of the Supabase hook signing secret.
If the hook secret is rotated in the Dashboard, update the Edge Function secret
and redeploy/restart the function configuration.

### 4. Enable phone OTP in Supabase

In Authentication → Providers → Phone, enable phone authentication and ensure
SMS auto-confirm is disabled. OTPs must be generated and verified by Supabase.
Use international E.164 numbers, for example `+263771234567`.

### 5. Verify delivery

Use a test account and a phone number you control. Never test OTP delivery using
someone else's number without their consent. Trigger a Supabase phone OTP,
confirm the SMS arrives from the Econet SIM, then verify the code through
Supabase Auth. Check Supabase Edge Function logs and Textbee Messaging History
if delivery fails.

### Operational notes

- The Android gateway phone must stay powered, connected to the internet, and
  permitted to run Textbee in the background.
- Textbee's published Free plan currently allows 50 messages per day and 300
  per month, with one active Android device and 60 API requests per hour.
- The Econet SIM may still consume airtime or an SMS bundle; Textbee's free
  allowance does not pay Econet's carrier charges.
- A phone/SIM gateway is suitable for a controlled pilot, not a high-availability
  production SMS service. Add a second provider before a broad public launch.
- Do not log OTP values, full phone numbers, API keys, or webhook secrets.
- The app's existing email confirmation and email/password sign-in are not
  replaced by this SMS hook. Phone OTP can be added as a separate verified
  phone verification step for signed-in users. The account screen requests a
phone-change OTP with `updateUser(phone)` and verifies it using `OtpType.phoneChange`.
