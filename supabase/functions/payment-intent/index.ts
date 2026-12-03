/**
 * Initiates a digital payment for a booking.
 *
 * The database creates the payment record and refuses to trust any client
 * amount. This function then talks to the provider using official API
 * credentials held only in Supabase secrets. Without those secrets the
 * function reports `provider_not_configured` and the payment stays pending;
 * the app never shows a digital payment as successful on its own.
 *
 * Secrets per provider (uppercase method): ECOCASH_API_URL, ECOCASH_API_KEY,
 * ECOCASH_MERCHANT_ID, INNBUCKS_API_URL, INNBUCKS_API_KEY, CARD_API_URL,
 * CARD_API_KEY.
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { corsHeaders, json } from "../_shared/http.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);

  const authorization = req.headers.get("Authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) {
    return json({ error: "UNAUTHORISED" }, 401);
  }

  let body: { booking_id?: string; method?: string };
  try {
    body = await req.json();
  } catch {
    return json({ error: "INVALID_JSON" }, 400);
  }
  const bookingId = body.booking_id;
  const method = (body.method ?? "").toLowerCase();
  if (!bookingId || !["ecocash", "innbucks", "card"].includes(method)) {
    return json({ error: "INVALID_REQUEST" }, 400);
  }

  const userClient = createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false },
  });

  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData.user) return json({ error: "UNAUTHORISED" }, 401);

  const { data: payment, error } = await userClient.rpc("create_payment_intent", {
    p_booking_id: bookingId,
    p_method: method,
  });
  if (error) return json({ error: error.message }, 400);

  const prefix = method.toUpperCase();
  const endpoint = Deno.env.get(`${prefix}_API_URL`);
  const apiKey = Deno.env.get(`${prefix}_API_KEY`);
  const merchantId = Deno.env.get(`${prefix}_MERCHANT_ID`) ?? "";

  if (!endpoint || !apiKey) {
    return json(
      {
        status: "provider_not_configured",
        payment_id: payment.id,
        currency: payment.currency_code,
        amount: payment.amount,
        message:
          `The ${method} provider is not configured. Add ${prefix}_API_URL and ` +
          `${prefix}_API_KEY as Supabase secrets after official onboarding.`,
      },
      503,
    );
  }

  const callbackBase = Deno.env.get("PUBLIC_FUNCTIONS_URL");
  const payload = {
    merchant_id: merchantId,
    reference: payment.id,
    amount: payment.amount,
    currency: payment.currency_code,
    callback_url: callbackBase ? `${callbackBase}/payment-webhook?provider=${method}` : null,
  };

  const providerResponse = await fetch(endpoint, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${apiKey}`,
    },
    body: JSON.stringify(payload),
  });
  const providerBody = await providerResponse.text();

  const admin = createClient(SUPABASE_URL, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  await admin.from("payment_transactions").insert({
    payment_id: payment.id,
    provider: method,
    transaction_type: "initiate",
    status: providerResponse.ok ? "requested" : "failed",
    external_reference: null,
    request_payload: payload,
    response_payload: { status: providerResponse.status, body: providerBody.slice(0, 4000) },
  });

  if (!providerResponse.ok) {
    return json(
      { status: "provider_error", payment_id: payment.id, provider_status: providerResponse.status },
      502,
    );
  }

  return json({
    status: "pending",
    payment_id: payment.id,
    provider_payload: safeParse(providerBody),
  });
});

function safeParse(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    return text.slice(0, 2000);
  }
}
