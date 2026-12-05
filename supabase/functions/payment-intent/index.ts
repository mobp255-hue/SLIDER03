/**
 * Digital payment initiation is intentionally disabled for the Beitbridge
 * cash-only pilot. Keep the endpoint fail-closed until official provider
 * onboarding, credentials, signature verification and end-to-end tests exist.
 */
import { json } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
      },
    });
  }
  if (req.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);
  return json({
    error: "CASH_ONLY_PILOT",
    message: "Digital payments are disabled. Please pay your driver in cash.",
  }, 410);
});
