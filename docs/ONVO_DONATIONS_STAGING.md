# ONVO Marketplace donations — Staging

Status: **backend source scaffold added to this feature branch; not wired into the deployed Worker, not migrated, and not deployed. Payments remain disabled.**

## Confirmed by ONVO support

- Marketplace credits the configured Marketplace fee to OmniStudio and the remaining net to the seller automatically.
- Each host completes their own ONVO onboarding and enters their IBAN in ONVO's hosted flow. OmniStudio must not collect or store IBAN details.
- ONVO has not commercially approved the requested 50% Marketplace fee. Its public API docs describe `marketplaceAppFee` as 0–100%, with up to two decimals, but technical range is not commercial approval for this use case.
- ONVO supports an open amount via a one-time `Price` with `customUnitAmount.preset`, `minimum`, and `maximum`; Checkout then references that price with one line item and `quantity: 1`.
- Refunds, chargebacks, definitive processing rates, reserves, and settlement timelines still require commercial confirmation.

## Architecture and safety

- Target: `feat/sara-api-provider-request-ui-staging-20261120` only. No Main changes.
- Keep the dedicated `onvo-donations-staging` Worker isolated from Sara's Worker and Supabase.
- Use TEST mode only. Server code accepts only `onvo_test_secret_key_...`; webhook signature secret is a separate `whsec_...` value.
- `ONVO_MARKETPLACE_ONBOARDING_ENABLED` must remain unset/false until ONVO confirms commercial eligibility and the user explicitly authorizes onboarding.
- Never put API keys or webhook secrets in Flutter, Git, APK assets, logs, or responses.
- Do not set `marketplaceAppFee: 50` or describe the host as receiving exactly half the net. The account-creation helper omits the fee by default.
- No deployment, D1 migration, Cloudflare secret change, connected-account creation, or payment was performed by this branch.

## ONVO API contract

### Host Marketplace onboarding

1. Host saves a separate contact email and business/display name in OmniStudio.
2. Authenticated host explicitly starts onboarding; server derives UID from Firebase token and business name from the stored host record.
3. Server creates a TEST connected account using the primary Marketplace secret key and `businessName` only. Do not send an undocumented `email` field.
4. ONVO returns an expiring onboarding URL. Return it only to the authenticated host; do not log or expose it to donors.
5. Host completes ONVO's hosted onboarding and enters their IBAN directly with ONVO.
6. Server refreshes connected-account status. Checkout requires the server-side mapping to be `active`.

ONVO requires `businessName` from 1 to 50 characters. The Flutter host-contact screen and Firebase-backed contact validator now enforce this limit. The host's contact email is separate and is not passed to connected-account creation.

### Open amount per livestream

1. Create a product for the donation purpose.
2. Create a one-time price with `customUnitAmount: { preset, minimum, maximum }` in minor currency units.
3. Create a one-time Checkout Session with one line item `{ priceId, quantity: 1 }`, `onBehalfOf` set to the host's connected-account ID, and server-owned redirect/cancel URLs.
4. Save the resulting product/price IDs against the livestream so the same livestream reuses its price rather than creating a new product for each donation.

Do not send `unitAmount` together with `customUnitAmount`. The current deployed checkout still uses a fixed `unitAmount`; the new helpers in this branch are not yet wired into that route or backed by a livestream-to-price mapping table.

### Signed webhooks

- Read the raw request body and verify `X-Onvo-Signature` before JSON parsing.
- Use HMAC-SHA256 over `t + '.' + rawBody`, accept any matching `v1` signature, and reject timestamps more than 300 seconds away.
- Require `mode: test` and the configured primary account ID.
- Deduplicate using the stable event `id`, not delivery/attempt IDs.
- A `payment_intent.succeeded` event only marks a donation succeeded when payment intent ID, amount, and currency match the stored donation.
- Unknown events are durably recorded and acknowledged; refunds, disputes, and payouts remain reconciliation events and must not be inferred from payment success.

## Work added in this branch

- `workers/onvo-donations/src/marketplace.mjs`: TEST-only connected-account creation, host onboarding link, account status lookup, custom-amount price and Checkout payload helpers, and gated host onboarding orchestration.
- `workers/onvo-donations/src/onboarding-route.mjs` and `onboarding-store.mjs`: host-authenticated onboarding route and atomic D1 mapping adapter. Route remains disabled unless the explicit feature flag is enabled.
- `workers/onvo-donations/src/webhooks.mjs`, `webhook-route.mjs`, and `webhook-store.mjs`: signature-first webhook boundary, D1 inbox persistence, duplicate handling, and amount/currency reconciliation.
- `workers/onvo-donations/src/firebase-auth.mjs`: current Firebase ID-token verification helper copied from the isolated Worker source.
- `workers/onvo-donations/migrations/0001_onvo_webhooks_and_onboarding.sql`: D1 tables for webhook inbox and onboarding reservations. Migration has not been applied.
- Flutter host-contact UI now caps business/display name at 50 characters.
- Node contract tests cover custom amount, TEST account validation, HMAC signatures, event envelope, and disabled-by-default onboarding.

## Remaining work before Staging integration can be called complete

- [ ] Wire `/v1/marketplace/onboarding` and `/v1/webhooks/onvo` into the existing deployed Worker router without removing current host-contact or checkout routes.
- [ ] Add D1 migration application procedure and verify schema without changing existing donation/host tables unexpectedly.
- [ ] Add persistent per-livestream product/price mapping and connect the open-amount helper to checkout creation.
- [ ] Confirm ONVO's 50% Marketplace fee, parent merchant eligibility, refund/chargeback responsibilities, fees, reserves, and settlement timeline in writing.
- [ ] Keep the onboarding feature flag disabled until approval; then test host consent, secure onboarding URL delivery, and status refresh with TEST accounts.
- [ ] Test webhook endpoint connection, successful/failed payments, duplicates, stale signatures, mismatched amount/currency/account, refunds, and disputes in TEST.
- [ ] Integrate Flutter donation UI with the open-amount Checkout and verified donation status.
- [ ] Run the full Flutter quality suite, worker tests, and create a new Staging APK before calling it available.

Until all gates pass, donations remain unavailable to regular users and no real payment may be initiated.

## Checkouts de prueba disponibles

Los siguientes enlaces abren formularios alojados por ONVO en **modo TEST**. Son enlaces fijos de $5.00 para probar la experiencia de checkout; no prueban creación dinámica de donaciones, asociación verificada con anfitriones ni reparto/liquidación 50/50. No son pagos de producción.

- [Checkout TEST A — tarjeta](https://checkout.onvopay.com/en/pay/test_rO7_TcAOSzoHc0VY4CHave0iyDI): total $5.00; muestra tarjeta de débito/crédito. El enlace original de compra `buy.onvopay.com` redirige a este checkout alojado.
- [Checkout TEST B — tarjeta y Google Pay](https://checkout.onvopay.com/en/pay/test_5danOj9_v37oJPhS0jTXWFIER28): total $5.00; muestra tarjeta de débito/crédito y Google Pay.

Ambos muestran el concepto “Donación a livestream - OmniStudio”. No se ingresaron datos de pago ni se completó una transacción al revisar estos enlaces.
