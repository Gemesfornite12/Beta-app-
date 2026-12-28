# ONVO livestream donations — Flutter client / Staging contract

Status: **host contact UI is present; donation checkout is not enabled in Flutter.** The backend implementation is maintained separately in `Gemesfornite12/ai-agent-ultimate`, under `workers/onvo-donations/` (MR !353).

## Repository boundary

- Flutter repository owns host-contact UI, donor UI when implemented, API client calls, and checkout presentation.
- `ai-agent-ultimate` owns ONVO API credentials, connected-account onboarding, host/livestream verification, product/price creation, Checkout Session creation, D1 persistence, and webhook verification.
- Do not copy Worker source, D1 migrations, ONVO secrets, or provider API logic into this Flutter repository.
- Sara's existing Supabase and Worker services remain separate and unchanged.

## Current Flutter state

- Host contact screen and its validation tests are present in this Staging branch.
- The Flutter client must send only a Firebase ID token and user-entered request data. It must never send an ONVO secret, connected-account ID, provider price ID, or trusted host UID as authority.
- Added a guarded Flutter donor panel in the livestream viewer, host Price preparation control, Firebase-token API client, hosted Checkout URL validation, and donor-scoped status refresh. The compile-time gate `ONVO_DONATIONS_UI_ENABLED` defaults to `false`; no checkout is callable in the default build.
- Checkout return is informational only; the donor must refresh the status endpoint, and only a verified webhook can confirm success.
- A complete donation history list is not implemented; the client can refresh the current donation ID only.
- Do not show donations as available until the backend TEST flow is validated and the Flutter integration is implemented and tested.

## Backend endpoints owned by ai-agent-ultimate

- `POST /v1/host/contact`: save host contact email/business name under authenticated Firebase UID.
- `POST /v1/marketplace/onboarding`: host-only connected-account onboarding; disabled unless explicitly enabled in Staging TEST.
- `POST /v1/marketplace/livestream-price`: host-authenticated, Stream-verified creation/reuse of one TEST custom-amount Price per livestream/currency; disabled unless explicitly enabled in Staging TEST.
- `POST /v1/donations/checkout`: donor-authenticated Checkout using the server-owned price and connected-account mappings.
- `POST /v1/webhooks/onvo`: signature-verified, idempotent provider event handling.

The backend branch is [ai-agent-ultimate MR !353](https://gitlab.com/Gemesfornite12/ai-agent-ultimate/-/merge_requests/353). It is not merged or deployed. Its D1 migrations have not been applied and its feature flags are off.

## Provider and payment safety

- ONVO TEST keys remain server-side only. No key belongs in Flutter, APK assets, Git or logs.
- ONVO has not yet confirmed in writing the requested 50% Marketplace fee, fee basis, refund/chargeback treatment, reserves, minimums and settlement timing. Do not configure a 50% fee or promise a 50/50 net payout.
- Each host enters their IBAN directly with ONVO's hosted onboarding; OmniStudio must not collect or store it.
- Checkout redirects are informational. Only a verified ONVO webhook can establish payment success.
- The backend compares webhook payment intent, amount and currency against the donation reservation. The exact hosted custom-amount Checkout amount-capture behavior still requires a provider TEST journey. Mismatches fail closed and require reconciliation.

## Remaining work

- [ ] Complete backend MR review and pass the latest tests.
- [ ] After separate explicit authorization, deploy only the dedicated ONVO Staging Worker and apply its dedicated D1 migrations.
- [ ] Validate host onboarding, livestream Price provisioning, donor Checkout, declined/cancelled checkout, signed webhook, duplicate webhook and amount reconciliation in ONVO TEST.
- [ ] Confirm the hosted custom-amount amount-entry behavior and written Marketplace commercial terms with ONVO.
- [x] Implement guarded Flutter donor panel, API client, Checkout launch, and donor-scoped status refresh.
- [ ] Validate Checkout return handling and status reconciliation against the deployed ONVO TEST Worker.
- [ ] Implement donation history list after the backend exposes a donor-history endpoint.
- [ ] Build and test a Staging APK before declaring donations available.

No production payments, payouts, or live onboarding are enabled.
