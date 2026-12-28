function constantTimeEqual(left, right) {
  if (left.length !== right.length) return false;
  let mismatch = 0;
  for (let i = 0; i < left.length; i += 1) mismatch |= left[i] ^ right[i];
  return mismatch === 0;
}

export async function verifyOnvoWebhookSignature(rawBody, signatureHeader, secret, now = Date.now()) {
  if (typeof rawBody !== "string" || typeof signatureHeader !== "string" || typeof secret !== "string" || !secret.startsWith("whsec_")) return false;
  let timestamp;
  const signatures = [];
  for (const part of signatureHeader.split(",")) {
    const index = part.indexOf("=");
    if (index < 1) continue;
    const key = part.slice(0, index).trim();
    const value = part.slice(index + 1).trim();
    if (key === "t" && timestamp === undefined) timestamp = value;
    if (key === "v1") signatures.push(value);
  }
  if (!timestamp || !/^\d+$/.test(timestamp)) return false;
  const seconds = Number(timestamp);
  if (!Number.isSafeInteger(seconds) || Math.abs(Math.floor(now / 1000) - seconds) > 300 || signatures.length === 0) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const expected = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(String(seconds) + "." + rawBody)));
  for (const candidate of signatures) {
    if (!/^[0-9a-f]{64}$/i.test(candidate)) continue;
    const received = new Uint8Array(candidate.match(/../g).map((part) => Number.parseInt(part, 16)));
    if (constantTimeEqual(expected, received)) return true;
  }
  return false;
}

export function validateOnvoWebhookEvent(event, { mode = "test", primaryAccountId } = {}) {
  if (!event || typeof event !== "object" || Array.isArray(event) ||
      typeof event.id !== "string" || !/^evt_[A-Za-z0-9_-]{1,128}$/.test(event.id) ||
      event.object !== "event" || event.mode !== mode || mode !== "test" ||
      typeof primaryAccountId !== "string" || event.accountId !== primaryAccountId ||
      typeof event.type !== "string" || event.type.length < 1 || event.type.length > 128 ||
      !event.data || typeof event.data !== "object" || Array.isArray(event.data) ||
      !event.data.object || typeof event.data.object !== "object" || Array.isArray(event.data.object)) return { ok: false };
  return { ok: true, eventId: event.id, eventType: event.type, object: event.data.object };
}

/**
 * Signature-first webhook boundary. persistEvent must use event.id as the
 * idempotency key and durably store before returning 2xx. Unknown event types
 * are intentionally acknowledged after durable storage to prevent retries.
 */
export async function handleOnvoWebhookRequest(request, env, { persistEvent, now = () => Date.now() } = {}) {
  const json = (body, status) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" } });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (env.APP_ENV !== "staging" || env.ONVO_MODE !== "test" || typeof env.ONVO_WEBHOOK_SECRET !== "string" || typeof env.ONVO_PRIMARY_ACCOUNT_ID !== "string") return json({ error: "onvo_webhook_not_configured" }, 503);
  const contentType = request.headers.get("content-type") ?? "";
  if (!contentType.toLowerCase().startsWith("application/json")) return json({ error: "json_required" }, 415);
  const length = request.headers.get("content-length");
  if (length && /^\d+$/.test(length) && Number(length) > 1048576) return json({ error: "payload_too_large" }, 413);
  const rawBody = await request.text();
  if (new TextEncoder().encode(rawBody).byteLength > 1048576) return json({ error: "payload_too_large" }, 413);
  const validSignature = await verifyOnvoWebhookSignature(rawBody, request.headers.get("x-onvo-signature") ?? "", env.ONVO_WEBHOOK_SECRET, now());
  if (!validSignature) return json({ error: "invalid_signature" }, 400);
  let event;
  try { event = JSON.parse(rawBody); } catch { return json({ error: "invalid_json" }, 400); }
  const validated = validateOnvoWebhookEvent(event, { mode: "test", primaryAccountId: env.ONVO_PRIMARY_ACCOUNT_ID });
  if (!validated.ok) return json({ error: "invalid_event" }, 400);
  if (typeof persistEvent !== "function") return json({ error: "webhook_store_unavailable" }, 503);
  try {
    const result = await persistEvent(event, validated);
    return json({ received: true, duplicate: result?.duplicate === true }, 200);
  } catch {
    return json({ error: "webhook_persistence_failed" }, 503);
  }
}