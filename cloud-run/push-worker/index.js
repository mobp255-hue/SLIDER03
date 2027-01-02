"use strict";

const http = require("node:http");
const crypto = require("node:crypto");
const { createClient } = require("@supabase/supabase-js");
const { GoogleAuth } = require("google-auth-library");

const PROJECT_ID = "slider-827c3";
const MAX_BATCH = 25;
const MAX_ATTEMPTS = 8;
const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";

const onceMode = process.env.SLIDE_PUSH_WORKER_MODE === "once";
const requiredEnv = ["SUPABASE_URL", "SUPABASE_SERVICE_ROLE_KEY", ...(onceMode ? [] : ["SLIDE_PUSH_WORKER_SECRET"])];
for (const key of requiredEnv) {
  if (!process.env[key]) {
    console.error(`Missing required environment variable: ${key}`);
    process.exit(1);
  }
}

const supabase = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_ROLE_KEY,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

const googleAuth = new GoogleAuth({ scopes: [FCM_SCOPE] });

function authorized(req) {
  const expected = Buffer.from(process.env.SLIDE_PUSH_WORKER_SECRET, "utf8");
  const supplied = Buffer.from(req.headers["x-slide-push-secret"] || "", "utf8");
  return expected.length === supplied.length && expected.length > 0 &&
    crypto.timingSafeEqual(expected, supplied);
}

async function getFcmAccessToken() {
  const client = await googleAuth.getClient();
  const result = await client.getAccessToken();
  const token = typeof result === "string" ? result : result?.token;
  if (!token) throw new Error("Cloud Run service identity did not return an access token");
  return token;
}

async function finishJob(jobId, status, error = null, retrySeconds = 0) {
  const { data, error: rpcError } = await supabase.rpc("finish_slide_push_job", {
    p_job_id: jobId,
    p_status: status,
    p_error: error,
    p_retry_seconds: retrySeconds,
    p_max_attempts: MAX_ATTEMPTS,
  });
  if (rpcError) throw new Error(`Could not finish push job ${jobId}: ${rpcError.message}`);
  return data;
}

async function dispatch() {
  const { data: jobs, error: claimError } = await supabase.rpc("claim_slide_push_jobs", {
    p_limit: MAX_BATCH,
  });
  if (claimError) throw new Error(`Queue claim failed: ${claimError.message}`);
  if (!jobs?.length) return { ok: true, claimed: 0, sent: 0, retried: 0, skipped: 0 };

  // ADC obtains a short-lived token from the Cloud Run attached service account.
  const accessToken = await getFcmAccessToken();
  let sent = 0;
  let retried = 0;
  let skipped = 0;

  for (const job of jobs) {
    const tokens = Array.isArray(job.device_tokens) ? job.device_tokens : [];
    if (tokens.length === 0) {
      await finishJob(job.id, "skipped", "No registered device tokens");
      skipped++;
      continue;
    }

    const failures = [];
    let delivered = 0;
    let inactive = false;
    const offer = job.notification_type === "driver_offer";
    for (const token of tokens) {
      let response;
      try {
        // A decline, timeout or another driver's acceptance can race a queued push.
        // Revalidate on every device and every retry. Fail closed on RPC errors.
        let ttl;
        if (offer) {
          const { data, error } = await supabase.rpc("slide_offer_deadline", { p_job_id: job.id });
          if (error) {
            failures.push("Offer verification unavailable");
            break;
          }
          ttl = Math.floor((Date.parse(data) - Date.now()) / 1000);
          if (!Number.isFinite(ttl) || ttl < 1) {
            inactive = true;
            break;
          }
        }
        response = await fetch(
          `https://fcm.googleapis.com/v1/projects/${PROJECT_ID}/messages:send`,
          {
            method: "POST",
            signal: AbortSignal.timeout(offer ? Math.min(5000, ttl * 1000) : 10000),
            headers: {
              authorization: `Bearer ${accessToken}`,
              "content-type": "application/json",
            },
            body: JSON.stringify({
              message: {
                token,
                notification: { title: job.title, body: job.body ?? "" },
                data: {
                  ...Object.fromEntries(Object.entries(job.data ?? {}).map(([key, value]) => [
                    key, typeof value === "string" ? value : JSON.stringify(value),
                  ])),
                  ...(offer ? { expires_at: new Date(Date.now() + ttl * 1000).toISOString() } : {}),
                  notification_id: job.notification_id,
                  notification_type: job.notification_type,
                  route: "notifications",
                },
                ...(offer ? {
                  apns: {
                    headers: { "apns-expiration": String(Math.floor(Date.now() / 1000) + ttl) },
                    payload: { aps: { sound: "default" } },
                  },
                } : {}),
                android: {
                  priority: "HIGH",
                  ...(offer ? { ttl: ttl + "s" } : {}),
                  notification: offer
                    ? { channel_id: "slide_driver_offers", icon: "ic_stat_slide", sound: "default", default_vibrate_timings: true,
                        tag: String(job.data.assignment_id) }
                    : { channel_id: "slide_ride_updates" },
                },
              },
            }),
          },
        );
      } catch (error) {
        failures.push("FCM transport or verification error");
        continue;
      }

      if (response.ok) {
        delivered++;
        continue;
      }
      const errorText = (await response.text()).slice(0, 500);
      let errorCode = "";
      try {
        const parsed = JSON.parse(errorText);
        errorCode = parsed?.error?.details?.find((item) => item.errorCode)?.errorCode ??
          parsed?.error?.status ?? "";
      } catch { /* FCM may return a non-JSON error body. */ }

      if (response.status === 404 && errorCode === "UNREGISTERED") {
        const { error: deleteError } = await supabase
          .from("user_device_tokens")
          .delete()
          .eq("token", token);
        if (deleteError) failures.push(`Token cleanup failed: ${deleteError.message}`);
      } else {
        failures.push(`FCM HTTP ${response.status} ${errorCode}`);
      }
    }

    // A cleaned-up UNREGISTERED token is not a successful send. Avoid replaying
    // an already accepted message to healthy devices after a partial failure.
    if (delivered > 0) {
      await finishJob(job.id, "sent", failures.length ? "Partial device failure" : null);
      sent++;
    } else if (inactive || failures.length === 0) {
      await finishJob(job.id, "skipped", inactive ? "Inactive driver offer" : "No valid device tokens");
      skipped++;
    } else {
      const delay = Math.min(3600, 15 * (2 ** Math.min(Number(job.attempt_count ?? 1), 8)));
      const result = await finishJob(job.id, "failed", failures.join("; ").slice(0, 1000), delay);
      if (result?.status === "pending") retried++;
      else skipped++;
    }
  }

  return { ok: true, claimed: jobs.length, sent, retried, skipped };
}

async function readBody(req) {
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 4096) throw new Error("Request body too large");
  }
}

if (onceMode) {
  dispatch()
    .then((result) => {
      console.log(JSON.stringify(result));
      process.exitCode = 0;
    })
    .catch((error) => {
      console.error("Push dispatch failed:", error);
      process.exitCode = 1;
    });
} else {
const server = http.createServer(async (req, res) => {
  res.setHeader("content-type", "application/json; charset=utf-8");

  if (req.method === "GET" && req.url === "/healthz") {
    res.writeHead(200).end(JSON.stringify({ ok: true, service: "slide-push-worker" }));
    return;
  }
  if (req.method !== "POST" || req.url !== "/dispatch") {
    res.writeHead(404).end(JSON.stringify({ error: "Not found" }));
    return;
  }
  if (!authorized(req)) {
    res.writeHead(401).end(JSON.stringify({ error: "Unauthorized" }));
    return;
  }

  try {
    await readBody(req);
    const result = await dispatch();
    res.writeHead(200).end(JSON.stringify(result));
  } catch (error) {
    console.error("Push dispatch failed:", error);
    res.writeHead(500).end(JSON.stringify({ error: "Push dispatch failed; claimed jobs remain recoverable by lease timeout" }));
  }
});

const port = Number(process.env.PORT || 8080);
server.listen(port, "0.0.0.0", () => {
  console.log(`SLIDE push worker listening on port ${port}`);
});
}
