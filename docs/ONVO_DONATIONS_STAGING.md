# ONVO livestream donations — Flutter client only

The ONVO backend has been moved to the dedicated `Gemesfornite12/ai-agent-ultimate` repository under `workers/onvo-donations/`. Its implementation is tracked in MR !353. This Flutter branch retains only the host-contact UI and its validation tests.

- Do not add ONVO API keys, connected-account IDs, D1 migrations, webhook handlers, or Worker source to this repository.
- Flutter is responsible for host contact UI, donor UI, API client, Checkout presentation and payment status display.
- The backend is responsible for Firebase/Stream host verification, Marketplace onboarding, per-livestream custom amount prices, Checkout, D1 and signed webhooks.
- The backend feature flags are disabled; it is not deployed and its migrations have not been applied.
- ONVO has not yet confirmed the requested 50% Marketplace fee or final commercial settlement terms.
- No production payments, payouts, or live onboarding are enabled.

Backend: https://gitlab.com/Gemesfornite12/ai-agent-ultimate/-/merge_requests/353

Before the Flutter donation flow can be enabled, complete ONVO TEST onboarding, custom amount Checkout, signed webhook reconciliation, and then implement the donor UI/client and build a Staging APK. Do not merge or deploy to Main as part of this work.
