// SLIDE server-side FCM dispatcher. Never expose this endpoint to app clients.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const PROJECT_ID = "slider-827c3";
const SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
const MAX_BATCH = 25;
const MAX_ATTEMPTS = 8;

function b64url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}
function pemBytes(pem: string): Uint8Array {
  const clean = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const raw = atob(clean);
  return Uint8Array.from(raw, (c) => c.charCodeAt(0));
}
async function googleAccessToken(account: Record<string, string>): Promise<string> {
  if (account.project_id !== PROJECT_ID || !account.client_email || !account.private_key) {
    throw new Error("Firebase service account is missing required fields or has the wrong project_id");
  }
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(new TextEncoder().encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const claim = b64url(new TextEncoder().encode(JSON.stringify({
    iss: account.client_email, scope: SCOPE,
    aud: "https://oauth2.googleapis.com/token",
    iat: now, exp: now + 3600,
  })));
  const unsigned = header + "." + claim;
  const key = await crypto.subtle.importKey(
    "pkcs8", pemBytes(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = new Uint8Array(await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned),
  ));
  const assertion = unsigned + "." + b64url(signature);
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const payload = await response.json();
  if (!response.ok || !payload.access_token) {
    throw new Error("Google OAuth token exchange failed: " + JSON.stringify(payload).slice(0, 500));
  }
  return payload.access_token as string;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const workerSecret = Deno.env.get("SLIDE_PUSH_WORKER_SECRET");
  if (!workerSecret || req.headers.get("x-slide-push-secret") !== workerSecret) {
    return Response.json({ error: "Unauthorized" }, { status: 401 });
  }

  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const firebaseRaw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON");
  if (!serviceKey || !supabaseUrl || !firebaseRaw) {
    return Response.json({ error: "Server push configuration is incomplete" }, { status: 503 });
  }

  let account: Record<string, string>;
  try { account = JSON.parse(firebaseRaw); }
  catch { return Response.json({ error: "Firebase service account secret is invalid JSON" }, { status: 503 }); }

  const db = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // The SQL RPC claims rows atomically with FOR UPDATE SKIP LOCKED.
  const { data: jobs, error: claimError } = await db.rpc("claim_slide_push_jobs", {
    p_limit: MAX_BATCH,
  });
  if (claimError) return Response.json({ error: "Queue claim failed" }, { status: 500 });
  if (!jobs?.length) return Response.json({ ok: true, claimed: 0, sent: 0, retried: 0 });

  let accessToken: string;
  try { accessToken = await googleAccessToken(account); }
  catch (error) {
    // Leave claimed rows recoverable by the lease timeout; do not mark them sent.
    return Response.json({ error: String(error).slice(0, 500), claimed: jobs.length }, { status: 502 });
  }

  let sent = 0, retried = 0, skipped = 0;
  for (const job of jobs) {
    const tokens: string[] = job.device_tokens ?? [];
    if (!tokens.length) {
      await db.rpc("finish_slide_push_job", {
        p_job_id: job.id, p_status: "skipped", p_error: "No registered device tokens",
        p_retry_seconds: 0, p_max_attempts: MAX_ATTEMPTS,
      });
      skipped++;
      continue;
    }

    let transientErrors: string[] = [];
    for (const token of tokens) {
      const response = await fetch(
        `https://fcm.googleapis.com/v1/projects/${PROJECT_ID}/messages:send`,
        {
          method: "POST",
          headers: { authorization: `Bearer ${accessToken}`, "content-type": "application/json" },
          body: JSON.stringify({
            message: {
              token,
              notification: { title: job.title, body: job.body ?? "" },
              data: {
                ...Object.fromEntries(Object.entries(job.data ?? {}).map(([k, v]) => [
                  k, typeof v === "string" ? v : JSON.stringify(v),
                ])),
                // Keep routing metadata authoritative; job.data cannot override it.
                notification_id: job.notification_id,
                notification_type: job.notification_type,
                route: "notifications",
              },
              android: { priority: "HIGH", notification: { channel_id: "slide_ride_updates" } },
            },
          }),
        },
      );
      if (response.ok) continue;
      const errText = await response.text();
      let errCode = "";
      try {
        const parsed = JSON.parse(errText);
        errCode = parsed?.error?.details?.find((d: Record<string, string>) =>
          d.errorCode)?.errorCode ?? parsed?.error?.status ?? "";
      } catch { /* response may not be JSON */ }

      if (response.status === 404 && errCode === "UNREGISTERED") {
        await db.from("user_device_tokens").delete().eq("token", token);
      } else if (response.status === 429 || response.status >= 500 || response.status === 401) {
        transientErrors.push(`HTTP ${response.status}: ${errText.slice(0, 160)}`);
      } else {
        // Invalid payload / sender mismatch are permanent for this attempt; retain token.
        transientErrors.push(`HTTP ${response.status}: ${errText.slice(0, 160)}`);
      }
    }

    if (transientErrors.length === 0) {
      await db.rpc("finish_slide_push_job", {
        p_job_id: job.id, p_status: "sent", p_error: null,
        p_retry_seconds: 0, p_max_attempts: MAX_ATTEMPTS,
      });
      sent++;
    } else {
      const delay = Math.min(3600, 15 * (2 ** Math.min(Number(job.attempt_count ?? 1), 8)));
      const { data: result } = await db.rpc("finish_slide_push_job", {
        p_job_id: job.id, p_status: "failed",
        p_error: transientErrors.join("; ").slice(0, 1000) || "FCM delivery failed",
        p_retry_seconds: delay, p_max_attempts: MAX_ATTEMPTS,
      });
      if (result?.status === "pending") retried++;
      else skipped++;
    }
  }

  return Response.json({ ok: true, claimed: jobs.length, sent, retried, skipped });
});
