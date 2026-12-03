/**
 * Provider webhook receiver. Verifies the HMAC-SHA256 signature over the raw
 * request body, then lets the database decide whether the payment is valid.
 * The amount is checked against the stored payment, and a payment that is
 * already paid is never processed twice.
 *
 * Secrets: WEBHOOK_SECRET_ECOCASH, WEBHOOK_SECRET_INNBUCKS, WEBHOOK_SECRET_CARD.
 * Deploy with `--no-verify-jwt` because providers cannot send a Supabase JWT.
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { json, hmacSha256Hex, safeEqual } from "../_shared/http.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);

  const provider = new URL(req.url).searchParams.get("provider")?.toLowerCase() ?? "";
  if (!["ecocash", "innbucks", "card"].includes(provider)) {
    return json({ error: "UNKNOWN_PROVIDER" }, 404);
  }

  const secret = Deno.env.get(`WEBHOOK_SECRET_${provider.toUpperCase()}`);
  if (!secret) return json({ error: "WEBHOOK_NOT_CONFIGURED" }, 503);

  const raw = await req.text();
  const signature = (
    req.headers.get("x-signature") ??
    req.headers.get("x-hub-signature-256") ??
    ""
  ).replace(/^sha256=/, "");

  if (!signature || !safeEqual(signature.toLowerCase(), await hmacSha256Hex(secret, raw))) {
    return json({ error: "INVALID_SIGNATURE" }, 401);
  }

  let event: {
    payment_id?: string;
    reference?: string;
    amount?: number | string;
    status?: string;
    success?: boolean;
  };
  try {
    event = JSON.parse(raw);
  } catch {
    return json({ error: "INVALID_JSON" }, 400);
  }

  const paymentId = event.payment_id;
  if (!paymentId) return json({ error: "MISSING_PAYMENT_ID" }, 400);

  const amount = Number(event.amount ?? 0);
  const success = event.success === true || event.status === "paid" || event.status === "success";
  const reference = event.reference ?? `${provider}-${paymentId}`;

  const admin = createClient(SUPABASE_URL, SERVICE_ROLE, {
    auth: { persistSession: false },
  });

  const { data, error } = await admin.rpc("confirm_digital_payment", {
    p_payment_id: paymentId,
    p_provider_reference: reference,
    p_amount: amount,
    p_success: success,
    p_payload: event,
  });

  if (error) {
    // Signature was valid but the database rejected the event (for example an
    // amount mismatch). Return 422 so the provider stops retrying a bad event.
    return json({ error: error.message }, 422);
  }

  return json({ received: true, payment_id: data?.id ?? paymentId, status: data?.status });
});
