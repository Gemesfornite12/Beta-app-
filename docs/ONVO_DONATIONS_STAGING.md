# ONVO livestream donations — Flutter client / Staging contract

Status: **host contact and guarded host onboarding UI are implemented; onboarding and donation checkout remain disabled by default.** The backend implementation is maintained separately in `Gemesfornite12/ai-agent-ultimate`, under `workers/onvo-donations/` (MR !353).

## Repository boundary

- Flutter repository owns host-contact UI, donor UI, API client calls, and hosted portal presentation.
- `ai-agent-ultimate` owns ONVO API credentials, connected-account onboarding, host/livestream verification, product/price creation, Checkout Session creation, D1 persistence, and webhook verification.
- Do not copy Worker source, D1 migrations, ONVO secrets, or provider API logic into this Flutter repository.
- Sara's existing Supabase and Worker services remain separate and unchanged.

## Current Flutter state

- Host contact screen saves contact email and business name using the authenticated Firebase ID token.
- Host onboarding now calls `POST /v1/marketplace/onboarding` only after the host saves contact details, confirms consent, and the compile-time `ONVO_HOST_ONBOARDING_UI_ENABLED` gate is explicitly enabled. The gate defaults to `false`.
- The onboarding client accepts only TEST responses and validates hosted links against HTTPS `onvopay.com/setup/account_onboarding_...`; arbitrary URLs are rejected.
- The host is sent to ONVO's hosted onboarding page. OmniStudio does not request, transmit, or store an IBAN.
- The backend independently requires `APP_ENV=staging`, `ONVO_MODE=test`, and `ONVO_MARKETPLACE_ONBOARDING_ENABLED=true`. The backend gate remains off; this UI code does not enable it or create an account by itself.
- Added a guarded Flutter donor panel, Checkout URL validation, and donor-scoped status refresh. `ONVO_DONATIONS_UI_ENABLED` defaults to `false`.
- Checkout return is informational only; the donor must refresh status, and only a verified webhook can confirm success.
- A complete donation history list is not implemented; the client can refresh the current donation ID only.

## Backend endpoints owned by ai-agent-ultimate

- `POST /v1/host/contact`: save host contact email/business name under authenticated Firebase UID.
- `POST /v1/marketplace/onboarding`: host-only connected-account onboarding; disabled unless separately enabled in Staging TEST.
- `POST /v1/marketplace/livestream-price`: host-authenticated, Stream-verified creation/reuse of one TEST custom-amount Price per livestream/currency.
- `POST /v1/donations/checkout`: donor-authenticated Checkout using server-owned price and connected-account mappings.
- `POST /v1/webhooks/onvo`: signature-verified, idempotent provider event handling.

The backend branch is [ai-agent-ultimate MR !353](https://gitlab.com/Gemesfornite12/ai-agent-ultimate/-/merge_requests/353). It is not merged or deployed. Its D1 migrations have not been applied and its feature flags are off.

## Provider and payment safety

- ONVO TEST keys remain server-side only. No key belongs in Flutter, APK assets, Git or logs.
- ONVO has not confirmed in writing the requested 50% Marketplace fee, fee basis, refund/chargeback treatment, reserves, minimums and settlement timing. Do not configure a 50% fee or promise a 50/50 net payout.
- Each host enters their IBAN directly with ONVO's hosted onboarding; OmniStudio must not collect or store IBANs.
- Checkout redirects are informational. Only a verified ONVO webhook can establish payment success.
- The backend compares webhook payment intent, amount and currency against the donation reservation. Exact hosted custom-amount Checkout behavior still requires a provider TEST journey. Mismatches fail closed and require reconciliation.

## Remaining work

- [ ] Complete backend MR review and pass the latest tests.
- [ ] After separate explicit authorization, deploy only the dedicated ONVO Staging Worker and apply its dedicated D1 migrations.
- [ ] Validate host onboarding, livestream Price provisioning, donor Checkout, declined/cancelled checkout, signed webhook, duplicate webhook and amount reconciliation in ONVO TEST.
- [ ] Confirm hosted custom-amount amount-entry behavior and written Marketplace commercial terms with ONVO.
- [x] Implement guarded Flutter donor panel, API client, Checkout launch, and donor-scoped status refresh.
- [x] Implement guarded host onboarding client and consent-driven hosted ONVO handoff; feature gate defaults off.
- [ ] Validate Checkout return handling and status reconciliation against deployed ONVO TEST Worker.
- [ ] Implement donation history list after backend exposes a donor-history endpoint.
- [ ] Build and test a Staging APK before declaring donations available.

No production payments, payouts, live onboarding, or connected accounts have been created or enabled.
