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
