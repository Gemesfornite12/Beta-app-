const ONVO_TEST_SECRET_PATTERN = /^onvo_test_secret_key_[A-Za-z0-9_-]{12,}$/;
const ID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;

export function isOnvoTestSecret(value) {
  return typeof value === "string" && ONVO_TEST_SECRET_PATTERN.test(value);
}

/**
 * Validate only client-controlled fields. The host UID is deliberately not
 * accepted as an authority: the Worker must resolve it from Stream Video.
 */
export function validateDonationInput(input) {
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    return {ok: false, reason: "invalid_body"};
  }
  const {amountMinor, currency, livestreamId} = input;
  if (!Number.isSafeInteger(amountMinor) || amountMinor < 100 || amountMinor > 1_000_000) {
    return {ok: false, reason: "amount_out_of_range"};
  }
  if (currency !== "CRC" && currency !== "USD") {
    return {ok: false, reason: "unsupported_currency"};
  }
  if (typeof livestreamId !== "string" || !ID_PATTERN.test(livestreamId)) {
    return {ok: false, reason: "invalid_livestream_id"};
  }
  return {ok: true};
}

function constantTimeEqual(left, right) {
  if (left.length !== right.length) return false;
  let difference = 0;
  for (let index = 0; index < left.length; index += 1) {
    difference |= left[index] ^ right[index];
  }
  return difference === 0;
}

export async function verifyOnvoWebhookSignature(rawBody, signatureHeader, secret, now = Date.now()) {
  if (typeof rawBody !== "string" || typeof signatureHeader !== "string" ||
      typeof secret !== "string" || !secret.startsWith("whsec_")) return false;

  let timestamp;
  const signatures = [];
  for (const part of signatureHeader.split(",")) {
    const separator = part.indexOf("=");
    if (separator < 1) continue;
    const key = part.slice(0, separator).trim();
    const value = part.slice(separator + 1).trim();
    if (key === "t" && timestamp === undefined) timestamp = value;
    if (key === "v1") signatures.push(value);
  }

  if (!timestamp || !/^\d+$/.test(timestamp)) return false;
  const timestampSeconds = Number(timestamp);
  if (!Number.isSafeInteger(timestampSeconds) ||
      Math.abs(Math.floor(now / 1000) - timestampSeconds) > 300 ||
      signatures.length === 0) return false;

  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    {name: "HMAC", hash: "SHA-256"},
    false,
    ["sign"],
  );
  const expected = new Uint8Array(await crypto.subtle.sign(
    "HMAC",
    key,
    encoder.encode(`${timestampSeconds}.${rawBody}`),
  ));

  for (const candidate of signatures) {
    if (!/^[0-9a-f]{64}$/i.test(candidate)) continue;
    const received = new Uint8Array(candidate.match(/../g).map((byte) => Number.parseInt(byte, 16)));
    if (constantTimeEqual(expected, received)) return true;
  }
  return false;
}

export function isVerifiedDonationSuccess(payment, serverVerified) {
  return serverVerified === true && payment?.status === "succeeded";
}