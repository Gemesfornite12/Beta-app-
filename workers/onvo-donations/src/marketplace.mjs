const ID = /^[A-Za-z0-9_-]{1,128}$/;
const CURRENCIES = new Set(["CRC", "USD"]);
const API = "https://api.onvopay.com";
const CHECKOUT_HOST = "checkout.onvopay.com";
const ONBOARDING_HOST = "onvopay.com";

function validHttpsUrl(value, host) {
  try {
    const url = new URL(value);
    return url.protocol === "https:" && url.hostname === host && !url.username && !url.password && !url.hash;
  } catch { return false; }
}

function isSafeRedirectUrl(value) {\n  try { const url = new URL(value); return url.protocol === "https:" && !url.username && !url.password && !url.hash; } catch { return false; }\n}\n\nfunction validateTestKey(apiKey) {
  return typeof apiKey === "string" && /^onvo_test_secret_key_[A-Za-z0-9_-]{12,}$/.test(apiKey);
}

function safeResponseBody(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  return value.data && typeof value.data === "object" ? value.data : value;
}

export function buildOpenAmountPricePayload({ productId, currency, preset, minimum, maximum } = {}) {
  if (!ID.test(productId ?? "") || !CURRENCIES.has(currency) ||
      !Number.isSafeInteger(preset) || !Number.isSafeInteger(minimum) ||
      !Number.isSafeInteger(maximum) || minimum < 1 || minimum > preset || preset > maximum ||
      maximum > 1000000000) throw new Error("invalid_custom_amount_range");
  return { currency, type: "one_time", productId, customUnitAmount: { preset, minimum, maximum } };
}

export function buildOpenAmountCheckoutPayload({ priceId, connectedAccountId, redirectUrl, cancelUrl, metadata = {} } = {}) {
  if (!ID.test(priceId ?? "") || !ID.test(connectedAccountId ?? "") ||
      !validHttpsUrl(redirectUrl, new URL(redirectUrl).hostname) ||
      !validHttpsUrl(cancelUrl, new URL(cancelUrl).hostname) ||
      !metadata || typeof metadata !== "object" || Array.isArray(metadata)) {
    throw new Error("invalid_open_amount_checkout_context");
  }
  return {
    lineItems: [{ priceId, quantity: 1 }],
    onBehalfOf: connectedAccountId,
    redirectUrl: new URL(redirectUrl).href,
    cancelUrl: new URL(cancelUrl).href,
    metadata,
  };
}

export function validateConnectedAccountResponse(response, { requireOnboardingUrl = true } = {}) {
  const account = safeResponseBody(response);
  if (!account || !ID.test(account.id ?? "") || account.mode !== "test" ||
      !["pending_onboarding", "awaiting_approval", "active", "inactive", "temporally_suspended", "permanently_suspended", "deleted"].includes(account.status) ||
      (account.businessName != null && (typeof account.businessName !== "string" || account.businessName.length > 50)) ||
      (account.marketplaceAppFee != null && (!Number.isFinite(account.marketplaceAppFee) || account.marketplaceAppFee < 0 || account.marketplaceAppFee > 100))) return { ok: false };
  let onboardingUrl;
  if (account.onboardingUrl != null) {
    if (!validHttpsUrl(account.onboardingUrl, ONBOARDING_HOST) || !new URL(account.onboardingUrl).pathname.startsWith("/setup/account_onboarding_")) return { ok: false };
    onboardingUrl = account.onboardingUrl;
  } else if (requireOnboardingUrl && account.status === "pending_onboarding") return { ok: false };
  return { ok: true, id: account.id, mode: account.mode, status: account.status, businessName: account.businessName ?? null, marketplaceAppFee: account.marketplaceAppFee ?? 0, onboardingUrl };
}

async function onvoRequest(path, { apiKey, method = "GET", body, fetchImpl = fetch } = {}) {
  if (!validateTestKey(apiKey)) throw new Error("onvo_test_key_required");
  const response = await fetchImpl(API + path, {
    method, redirect: "manual",
    headers: { accept: "application/json", authorization: "Bearer " + apiKey, ...(body ? { "content-type": "application/json" } : {}) },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
  if (!response.ok || (response.status >= 300 && response.status < 400)) {
    await response.body?.cancel().catch(() => undefined);
    throw new Error("onvo_api_request_failed");
  }
  let parsed;
  try { parsed = await response.json(); } catch { throw new Error("onvo_api_invalid_json"); }
  return { status: response.status, body: parsed };
}

/** Creates a TEST connected account. Call only after host consent and commercial approval. */
export async function createOnvoConnectedAccount({ apiKey, businessName, marketplaceAppFee, fetchImpl = fetch } = {}) {
  const name = typeof businessName === "string" ? businessName.trim() : "";
  if (name.length < 1 || name.length > 50) throw new Error("invalid_business_name");
  const body = { businessName: name };
  if (marketplaceAppFee !== undefined) {
    if (!Number.isFinite(marketplaceAppFee) || marketplaceAppFee < 0 || marketplaceAppFee > 100 || Math.round(marketplaceAppFee * 100) !== marketplaceAppFee * 100) throw new Error("invalid_marketplace_fee");
    body.marketplaceAppFee = marketplaceAppFee;
  }
  const result = await onvoRequest("/v1/connected-accounts", { apiKey, method: "POST", body, fetchImpl });
  const validated = validateConnectedAccountResponse(result.body);
  if (result.status !== 201 || !validated.ok) throw new Error("onvo_connected_account_response_invalid");
  return validated;
}

/** Regenerates a host-only onboarding link; never log or share it with donors. */
export async function createOnvoOnboardingLink({ apiKey, connectedAccountId, fetchImpl = fetch } = {}) {
  if (!ID.test(connectedAccountId ?? "")) throw new Error("invalid_connected_account_id");
  const result = await onvoRequest("/v1/connected-accounts/" + encodeURIComponent(connectedAccountId) + "/onboarding-link", { apiKey, method: "POST", fetchImpl });
  const account = safeResponseBody(result.body);
  if (!account || account.id !== connectedAccountId || !validHttpsUrl(account.onboardingUrl, ONBOARDING_HOST) || !new URL(account.onboardingUrl).pathname.startsWith("/setup/account_onboarding_")) throw new Error("onvo_onboarding_link_invalid");
  return { id: connectedAccountId, onboardingUrl: account.onboardingUrl };
}

export async function getOnvoConnectedAccount({ apiKey, connectedAccountId, fetchImpl = fetch } = {}) {
  if (!ID.test(connectedAccountId ?? "")) throw new Error("invalid_connected_account_id");
  const result = await onvoRequest("/v1/connected-accounts/" + encodeURIComponent(connectedAccountId), { apiKey, fetchImpl });
  const validated = validateConnectedAccountResponse(result.body, { requireOnboardingUrl: false });
  if (!validated.ok || validated.id !== connectedAccountId) throw new Error("onvo_connected_account_response_invalid");
  return validated;
}

/** Creates a one-time open-amount price; amounts are in minor currency units. */
export async function createOnvoOpenAmountPrice({ apiKey, productName, productDescription, currency, preset, minimum, maximum, fetchImpl = fetch } = {}) {
  if (typeof productName !== "string" || productName.trim().length < 1 || productName.trim().length > 120 ||
      (productDescription != null && (typeof productDescription !== "string" || productDescription.length > 500))) throw new Error("invalid_product");
  // ONVO documents a product followed by a one-time price using customUnitAmount.
  const productResult = await onvoRequest("/v1/products", { apiKey, method: "POST", body: { name: productName.trim(), ...(productDescription ? { description: productDescription } : {}) }, fetchImpl });
  const product = safeResponseBody(productResult.body);
  if (productResult.status !== 201 || !product || !ID.test(product.id ?? "")) throw new Error("onvo_product_creation_failed");
  const pricePayload = buildOpenAmountPricePayload({ productId: product.id, currency, preset, minimum, maximum });
  const priceResult = await onvoRequest("/v1/prices", { apiKey, method: "POST", body: pricePayload, fetchImpl });
  const price = safeResponseBody(priceResult.body);
  if (priceResult.status !== 201 || !price || !ID.test(price.id ?? "")) throw new Error("onvo_price_creation_failed");
  return { productId: product.id, priceId: price.id, currency, preset, minimum, maximum };
}

/** Creates a TEST checkout for an existing open-amount price and connected host. */
export async function createOnvoOpenAmountCheckout({ apiKey, priceId, connectedAccountId, redirectUrl, cancelUrl, metadata, fetchImpl = fetch } = {}) {
  const payload = buildOpenAmountCheckoutPayload({ priceId, connectedAccountId, redirectUrl, cancelUrl, metadata });
  const result = await onvoRequest("/v1/checkout/sessions/one-time-link", { apiKey, method: "POST", body: payload, fetchImpl });
  const session = safeResponseBody(result.body);
  const url = session?.url ?? session?.checkoutUrl;
  if (result.status !== 201 || !session || !validHttpsUrl(url, CHECKOUT_HOST) || !new URL(url).pathname.startsWith("/pay/")) throw new Error("onvo_checkout_response_invalid");
  return { checkoutUrl: url, sessionId: typeof session.id === "string" ? session.id : null, mode: "test", status: "pending" };
}
/**
 * Host-initiated onboarding orchestration. The repository must atomically
 * reserve one onboarding attempt per host; no client-provided UID is used.
 * This remains disabled until ONVO approves the Marketplace configuration.
 */
export async function startHostOnvoOnboarding({ hostUid, hostContact, existingAccount, repository, apiKey, env, fetchImpl = fetch } = {}) {
  if (env?.APP_ENV !== 'staging' || env?.ONVO_MODE !== 'test' || env?.ONVO_MARKETPLACE_ONBOARDING_ENABLED !== 'true') {
    return { ok: false, status: 'disabled', reason: 'marketplace_onboarding_not_enabled' };
  }
  if (!ID.test(hostUid ?? '') || !repository || typeof repository.reserve !== 'function' || typeof repository.save !== 'function') {
    return { ok: false, status: 'invalid', reason: 'invalid_host_onboarding_context' };
  }
  const businessName = typeof hostContact?.businessName === 'string' ? hostContact.businessName.trim() : '';
  if (businessName.length < 1 || businessName.length > 50) return { ok: false, status: 'invalid', reason: 'host_business_name_required' };
  if (existingAccount?.mode === 'test' && existingAccount.status === 'active' && ID.test(existingAccount.connectedAccountId ?? '')) {
    return { ok: true, status: 'active', connectedAccountId: existingAccount.connectedAccountId };
  }
  if (existingAccount?.mode === 'test' && existingAccount.status === 'pending_onboarding' && ID.test(existingAccount.connectedAccountId ?? '')) {
    const link = await createOnvoOnboardingLink({ apiKey, connectedAccountId: existingAccount.connectedAccountId, fetchImpl });
    return { ok: true, status: 'pending_onboarding', connectedAccountId: link.id, onboardingUrl: link.onboardingUrl };
  }
  const reservation = await repository.reserve(hostUid);
  if (!reservation?.created) return { ok: false, status: 'pending', reason: 'host_onboarding_already_in_progress' };
  const account = await createOnvoConnectedAccount({ apiKey, businessName, fetchImpl });
  await repository.save({ hostUid, connectedAccountId: account.id, environment: 'test', status: account.status });
  return { ok: true, status: account.status, connectedAccountId: account.id, onboardingUrl: account.onboardingUrl };
}