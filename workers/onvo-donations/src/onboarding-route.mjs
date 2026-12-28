import { verifyFirebaseHostToken } from "./firebase-auth.mjs";
import { createOnvoConnectedAccount, createOnvoOnboardingLink, getOnvoConnectedAccount, startHostOnvoOnboarding } from "./marketplace.mjs";
import { createOnvoOnboardingRepository, refreshOnvoHostMapping } from "./onboarding-store.mjs";

const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" } });
const UID = /^[A-Za-z0-9_-]{1,128}$/;

/** Host-only Marketplace onboarding. The endpoint is hard-disabled by default. */
export async function handleHostMarketplaceOnboardingRequest(request, env, { verifyToken = verifyFirebaseHostToken, fetchImpl = fetch, now = () => Date.now() } = {}) {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (env.APP_ENV !== "staging" || env.ONVO_MODE !== "test" || env.ONVO_MARKETPLACE_ONBOARDING_ENABLED !== "true") return json({ error: "marketplace_onboarding_not_enabled" }, 503);
  const auth = request.headers.get("authorization") ?? "";
  const token = auth.startsWith("Bearer ") ? auth.slice(7) : "";
  if (!token || !env.FIREBASE_PROJECT_ID) return json({ error: "unauthorized" }, 401);
  const user = await verifyToken(token, env.FIREBASE_PROJECT_ID);
  if (!user || typeof user.uid !== "string" || !UID.test(user.uid)) return json({ error: "unauthorized" }, 401);
  if (!env.DONATIONS_DB || typeof env.DONATIONS_DB.prepare !== "function") return json({ error: "onvo_store_unavailable" }, 503);
  const apiKey = env.ONVO_TEST_SECRET_KEY;
  try {
    const contact = await env.DONATIONS_DB.prepare("SELECT business_name FROM onvo_host_contacts WHERE host_uid = ? LIMIT 1").bind(user.uid).first();
    if (!contact || typeof contact.business_name !== "string" || contact.business_name.trim().length < 1 || contact.business_name.trim().length > 50) return json({ error: "host_business_name_required" }, 409);
    const existing = await env.DONATIONS_DB.prepare("SELECT connected_account_id, environment, status FROM onvo_host_connected_accounts WHERE host_uid = ? LIMIT 1").bind(user.uid).first();
    if (existing?.environment === "test" && existing.connected_account_id) {
      const account = await getOnvoConnectedAccount({ apiKey, connectedAccountId: existing.connected_account_id, fetchImpl });
      const status = await refreshOnvoHostMapping(env.DONATIONS_DB, { hostUid: user.uid, connectedAccountId: account.id, accountStatus: account.status, now: now() });
      if (account.status === "active") return json({ mode: "test", status: "active" });
      if (!["pending_onboarding", "awaiting_approval"].includes(account.status)) return json({ error: "host_marketplace_account_not_eligible", status }, 409);
      const link = await createOnvoOnboardingLink({ apiKey, connectedAccountId: account.id, fetchImpl });
      return json({ mode: "test", status, onboardingUrl: link.onboardingUrl });
    }
    const repository = createOnvoOnboardingRepository(env.DONATIONS_DB, now);
    const result = await startHostOnvoOnboarding({
      hostUid: user.uid, hostContact: { businessName: contact.business_name },
      existingAccount: null, repository, apiKey, env, fetchImpl,
    });
    if (!result.ok) return json({ error: result.reason, status: result.status }, result.status === "pending" ? 409 : 400);
    return json({ mode: "test", status: result.status, onboardingUrl: result.onboardingUrl });
  } catch {
    return json({ error: "onvo_onboarding_unconfirmed" }, 503);
  }
}