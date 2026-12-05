import { Webhook } from "https://esm.sh/standardwebhooks@1.0.0";

const TEXTBEE_URL = "https://api.textbee.dev/api/v1/gateway/send-sms";

function json(body: Record<string, unknown>, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  const hookSecret = Deno.env.get("SEND_SMS_HOOK_SECRET");
  const textbeeApiKey = Deno.env.get("TEXTBEE_API_KEY");

  if (!hookSecret || !textbeeApiKey) {
    console.error("SMS hook is missing required server secrets");
    return json({ error: "SMS service is not configured" }, 503);
  }

  const payload = await req.text();
  if (payload.length > 20_000) {
    return json({ error: "Payload too large" }, 413);
  }

  let event: {
    user?: { phone?: string };
    sms?: { otp?: string };
  };

  try {
    const secret = hookSecret.replace(/^v1,whsec_/, "");
    const webhook = new Webhook(secret);
    event = webhook.verify(payload, Object.fromEntries(req.headers)) as typeof event;
  } catch (_error) {
    console.warn("Rejected SMS hook with an invalid signature");
    return json({ error: "Invalid webhook signature" }, 401);
  }

  const phone = event.user?.phone?.trim();
  const otp = event.sms?.otp?.trim();

  // Textbee requires international E.164 phone numbers. Zimbabwe numbers
  // should arrive from Supabase in +263... format.
  if (!phone || !/^\+[1-9]\d{7,14}$/.test(phone)) {
    return json({ error: "A valid E.164 phone number is required" }, 400);
  }

  if (!otp || !/^\d{4,10}$/.test(otp)) {
    return json({ error: "A valid one-time code is required" }, 400);
  }

  const message =
    `Your SLIDER verification code is ${otp}. Do not share this code with anyone.`;

  try {
    const response = await fetch(TEXTBEE_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-api-key": textbeeApiKey,
      },
      body: JSON.stringify({
        recipients: [phone],
        message,
      }),
      signal: AbortSignal.timeout(12_000),
    });

    if (!response.ok) {
      // Do not log the phone number, OTP, API key, or full message.
      console.error("Textbee rejected an SMS request", {
        status: response.status,
      });
      return json({ error: "SMS delivery provider rejected the request" }, 502);
    }

    // Supabase Auth treats an empty HTTP 200 response as successful delivery.
    return new Response(null, { status: 200 });
  } catch (error) {
    console.error("Textbee request failed", {
      reason: error instanceof Error ? error.name : "unknown",
    });
    return json({ error: "SMS delivery is temporarily unavailable" }, 503);
  }
});
