import { validateDonationInput } from "./security.mjs";

const ID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;
const IDEMPOTENCY_PATTERN = /^[A-Za-z0-9_-]{16,128}$/;

function validUid(value) {
  return typeof value === "string" && ID_PATTERN.test(value);
}

async function fingerprint(input) {
  const canonical = JSON.stringify({
    donorUid: input.donorUid,
    trustedHostUid: input.trustedHostUid,
    livestreamId: input.livestreamId,
    amountMinor: input.amountMinor,
    currency: input.currency,
  });
  const digest = new Uint8Array(await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(canonical),
  ));
  return [...digest].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

/**
 * Reserve one donation before making any provider request.
 *
 * trustedHostUid MUST come from the server-side Stream Video call lookup,
 * never from the client request body. A repeated key with a changed payload
 * is rejected. A repeated identical key returns the existing state and must
 * never trigger a second provider request.
 */
export async function reserveDonation(db, input, now = Date.now()) {
  if (!db || typeof db.prepare !== "function" ||
      !input || typeof input !== "object" || Array.isArray(input)) {
    throw new Error("donation_store_invalid_input");
  }
  const validation = validateDonationInput(input);
  if (!validation.ok || !validUid(input.donorUid) ||
      !validUid(input.trustedHostUid) ||
      !IDEMPOTENCY_PATTERN.test(input.idempotencyKey ?? "")) {
    throw new Error("donation_store_invalid_input");
  }

  const requestFingerprint = await fingerprint(input);
  const id = crypto.randomUUID();
  const timestamp = Math.floor(now);

  const inserted = await db.prepare(`
    INSERT INTO onvo_donations (
      id, donor_uid, host_uid, livestream_id, amount_minor, currency,
      idempotency_key, request_fingerprint, status, created_at, updated_at
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'reserved', ?, ?)
    ON CONFLICT(donor_uid, idempotency_key) DO NOTHING
    RETURNING id, donor_uid, host_uid, livestream_id, amount_minor, currency,
      idempotency_key, request_fingerprint, status, provider_intent_id,
      checkout_url, created_at, updated_at
  `).bind(
    id,
    input.donorUid,
    input.trustedHostUid,
    input.livestreamId,
    input.amountMinor,
    input.currency,
    input.idempotencyKey,
    requestFingerprint,
    timestamp,
    timestamp,
  ).first();

  if (inserted) return { kind: "reserved", donation: inserted };

  const existing = await db.prepare(`
    SELECT * FROM onvo_donations
    WHERE donor_uid = ? AND idempotency_key = ?
    LIMIT 1
  `).bind(input.donorUid, input.idempotencyKey).first();

  if (!existing) throw new Error("donation_store_reservation_missing");
  if (existing.request_fingerprint !== requestFingerprint) {
    return { kind: "conflict" };
  }
  return { kind: "replay", donation: existing };
}

/** Attach the provider's TEST intent and hosted checkout URL exactly once. */
export async function markDonationPending(db, input, now = Date.now()) {
  if (!input || typeof input.donationId !== "string" ||
      !ID_PATTERN.test(input.donationId) ||
      typeof input.providerIntentId !== "string" ||
      !ID_PATTERN.test(input.providerIntentId) ||
      typeof input.checkoutUrl !== "string") return false;

  let checkout;
  try { checkout = new URL(input.checkoutUrl); } catch { return false; }
  if (checkout.protocol !== "https:" || checkout.hostname !== "checkout.onvopay.com" ||
      !checkout.pathname.startsWith("/pay/") || checkout.pathname.length <= 5 ||
      checkout.username || checkout.password || checkout.href.length > 2048) return false;

  const result = await db.prepare(`
    UPDATE onvo_donations
    SET provider_intent_id = ?, checkout_url = ?, status = 'pending', updated_at = ?
    WHERE id = ? AND status = 'reserved' AND provider_intent_id IS NULL
  `).bind(
    input.providerIntentId,
    checkout.href,
    Math.floor(now),
    input.donationId,
  ).run();

  return result?.meta?.changes === 1;
}

/**
 * If the provider call times out or its result is ambiguous, mark the record
 * unknown. Unknown records cannot be sent to ONVO again automatically.
 */
export async function markDonationUnknown(db, donationId, now = Date.now()) {
  if (typeof donationId !== "string" || !ID_PATTERN.test(donationId)) return false;
  const result = await db.prepare(`
    UPDATE onvo_donations
    SET status = 'unknown', updated_at = ?
    WHERE id = ? AND status = 'reserved'
  `).bind(Math.floor(now), donationId).run();
  return result?.meta?.changes === 1;
}

/**
 * Persist a successful donation only after the caller has verified the raw
 * ONVO webhook signature. Event deduplication and the state update are one D1
 * batch transaction. Amount, currency and provider intent must all match.
 */
export async function recordVerifiedOnvoSuccess(db, event, now = Date.now()) {
  const payment = event?.payment;
  if (!db || typeof db.batch !== "function" ||
      event?.signatureVerified !== true ||
      event.eventType !== "payment_intent.succeeded" ||
      typeof event.eventId !== "string" || !ID_PATTERN.test(event.eventId) ||
      !payment || payment.status !== "succeeded" ||
      typeof payment.id !== "string" || !ID_PATTERN.test(payment.id) ||
      !Number.isSafeInteger(payment.amount) ||
      (payment.currency !== "CRC" && payment.currency !== "USD")) {
    return false;
  }

  const timestamp = Math.floor(now);
  const results = await db.batch([
    db.prepare(`
      INSERT INTO onvo_webhook_events (event_id, event_type, received_at)
      VALUES (?, ?, ?)
      ON CONFLICT(event_id) DO NOTHING
    `).bind(event.eventId, event.eventType, timestamp),
    db.prepare(`
      UPDATE onvo_donations
      SET status = 'succeeded', updated_at = ?
      WHERE provider_intent_id = ? AND amount_minor = ? AND currency = ?
        AND status IN ('reserved', 'pending', 'unknown')
    `).bind(timestamp, payment.id, payment.amount, payment.currency),
  ]);

  return results?.[1]?.meta?.changes === 1;
}