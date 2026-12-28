const ID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;
const LIVESTREAM_ID_PATTERN = /^live-\d+-[a-z0-9]{6,12}$/;
const ONVO_CHECKOUT_HOST = "checkout.onvopay.com";

function isHttpsUrl(value) {
  if (typeof value !== "string" || value.length > 2048) return false;
  try {
    const url = new URL(value);
    return url.protocol === "https:" && !url.username && !url.password &&
      !url.hash && url.href.length <= 2048;
  } catch {
    return false;
  }
}

/**
 * Build the fixed-amount ONVO Checkout Session contract.
 * All identity fields and connected-account mapping must be server-derived.
 * The caller must supply the provider minimum for the selected currency.
 */
export function buildOnvoCheckoutSessionPayload({
  donation,
  hostConnectedAccountId,
  redirectUrl,
  cancelUrl,
  minimumAmountMinor,
} = {}) {
  if (!donation || typeof donation !== "object" || Array.isArray(donation) ||
      !ID_PATTERN.test(donation.id ?? "") ||
      !ID_PATTERN.test(donation.host_uid ?? "") ||
      !LIVESTREAM_ID_PATTERN.test(donation.livestream_id ?? "") ||
      !ID_PATTERN.test(hostConnectedAccountId ?? "") ||
      !Number.isSafeInteger(donation.amount_minor) ||
      !Number.isSafeInteger(minimumAmountMinor) || minimumAmountMinor < 1 ||
      (donation.currency !== "CRC" && donation.currency !== "USD")) {
    throw new Error("invalid_checkout_context");
  }
  if (!isHttpsUrl(redirectUrl) || !isHttpsUrl(cancelUrl)) {
    throw new Error("invalid_checkout_url");
  }
  if (donation.amount_minor < minimumAmountMinor) {
    throw new Error("amount_below_provider_minimum");
  }

  return {
    lineItems: [{
      quantity: 1,
      unitAmount: donation.amount_minor,
      currency: donation.currency,
      description: "Livestream donation",
      priceType: "one_time",
    }],
    paymentMethodTypes: ["card"],
    onBehalfOf: hostConnectedAccountId,
    redirectUrl: new URL(redirectUrl).href,
    cancelUrl: new URL(cancelUrl).href,
    metadata: {
      donationId: donation.id,
      livestreamId: donation.livestream_id,
      hostUid: donation.host_uid,
    },
  };
}

/**
 * Validate ONVO's hosted Checkout Session response before exposing its URL.
 * A created session is open/unpaid; only a verified webhook can mark success.
 */
export function validateOnvoCheckoutSessionResponse(session, expectedConnectedAccountId) {
  if (!session || typeof session !== "object" || Array.isArray(session) ||
      !ID_PATTERN.test(session.id ?? "") ||
      !ID_PATTERN.test(session.paymentIntentId ?? "") ||
      !ID_PATTERN.test(expectedConnectedAccountId ?? "") ||
      session.mode !== "test" || session.status !== "open" ||
      session.paymentStatus !== "unpaid" ||
      session.onBehalfOfId !== expectedConnectedAccountId ||
      typeof session.url !== "string") {
    return {ok: false, reason: "invalid_onvo_checkout_response"};
  }

  let checkout;
  try { checkout = new URL(session.url); } catch {
    return {ok: false, reason: "invalid_onvo_checkout_response"};
  }
  if (checkout.protocol !== "https:" || checkout.hostname !== ONVO_CHECKOUT_HOST ||
      !checkout.pathname.startsWith("/pay/") || checkout.pathname.length <= 5 ||
      checkout.username || checkout.password) {
    return {ok: false, reason: "invalid_onvo_checkout_response"};
  }

  return {
    ok: true,
    sessionId: session.id,
    checkoutUrl: checkout.href,
    paymentIntentId: session.paymentIntentId,
  };
}