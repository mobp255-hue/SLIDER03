/**
 * Digital payment webhook is intentionally disabled during the Beitbridge
 * cash-only pilot. Re-enable only after official provider onboarding,
 * signature-contract verification and end-to-end payment testing.
 */
import { json } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-signature, x-hub-signature-256",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
      },
    });
  }
  if (req.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);
  return json({
    error: "CASH_ONLY_PILOT",
    message: "Digital payment settlement is disabled during the cash-only pilot.",
  }, 410);
});
