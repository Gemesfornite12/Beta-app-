# ONVO livestream donations — Staging implementation contract

Status: **design scaffold only; no payment requests are enabled yet.**

## Scope and safety

- Target branch: `feat/onvo-livestream-donations-test-staging-20261227`.
- Integrate donations into Stream livestreams in the Flutter app.
- Use ONVO **TEST mode only**. The backend must reject any key that does not start with `onvo_test_secret_key_`; never accept a client-supplied mode or API key.
- Keep the ONVO Secret Key exclusively in a dedicated server-side Worker secret. Never place it in Flutter, APK assets, Git, logs, or responses.
- Do not deploy a Worker, change Cloudflare secrets, enable LIVE mode, or initiate a real payment as part of this branch.
- Keep Sara's existing Worker/routes and Supabase configuration untouched. The payment API should be a separate Worker/service with its own deployment and configuration.
- Preserve the existing Stream Video livestream implementation.

## Current repository findings

- Flutter has livestream entry points in `lib/social/stream_livestream_screen.dart` and `lib/social/stream_camera_livestream_screen.dart`.
- `pubspec.yaml` already includes the HTTP client and URL launcher dependencies needed for a server-mediated checkout.
- No ONVO/payment/donation module was present in the inspected Staging tree.
- The existing AI Agent Ultimate Worker contains Sara/task functionality; it is intentionally not modified for payments.

## Intended flow

1. The signed-in user opens a livestream and chooses **Donar**.
2. Flutter sends the amount, currency, livestream ID, and host ID to the dedicated donations backend using the user's Firebase ID token.
3. The backend verifies the Firebase token and validates the amount/currency and livestream/host association. It derives the host from trusted server-side data, not an arbitrary client field.
4. The backend creates an ONVO TEST payment intent or Checkout session using its server-only TEST Secret Key. The exact request payload and redirect/confirmation path must follow the ONVO account's enabled payment methods.
5. Flutter opens only the checkout/redirect URL returned by the backend.
6. A return/deep-link is informational only. The backend verifies the payment status with ONVO or a verified signed webhook before marking a donation as successful.
7. The app displays pending, succeeded, or failed based on the backend's verified state. Duplicate webhook delivery must be idempotent.

## Marketplace and 50/50 rule

The requested business rule is 50% OmniStudio / 50% livestream host. Do **not** implement this as a guaranteed net split yet: ONVO's documented Marketplace app fee is calculated on the gross amount, while ONVO processing fees and other deductions may be applied separately. The 50/50 net calculation and settlement behavior require written confirmation from ONVO before enabling connected accounts or payouts.

Do not represent a donation as settled to the host until the corresponding ONVO settlement/payout state is verified. Marketplace onboarding eligibility for the parent merchant is still awaiting ONVO's commercial response.

## ONVO API references

- Authentication: https://docs.onvopay.com/authentication
- Create payment intent: https://docs.onvopay.com/api/crear-una-intencion-de-pago
- Confirm payment intent: https://docs.onvopay.com/api/confirmar-una-intencion-de-pago
- Marketplaces: https://docs.onvopay.com/payments/marketplaces
- Webhooks: https://docs.onvopay.com/webhooks

ONVO states that API keys are Bearer tokens, TEST Secret Keys are for server-side TEST use, and secret keys must never be exposed in mobile apps or repositories. A `processing` payment state is not proof of success.

## Required work before implementation can be called complete

- [ ] Confirm ONVO has approved the parent merchant/account and Marketplace access.
- [ ] Confirm exact payment-intent or Checkout request fields and the enabled card payment method in the TEST account.
- [ ] Agree on Firebase token verification and trusted host/livestream ownership lookup for the dedicated Worker.
- [ ] Implement the isolated TEST-only Worker and its unit tests.
- [ ] Implement Flutter donation UI, backend client, redirect handling, and status display.
- [ ] Add verified, signature-checked, idempotent webhook handling.
- [ ] Test success, decline, cancel, duplicate webhook, invalid token, wrong host, and amount tampering in TEST.
- [ ] Verify connected-account onboarding and the actual 50/50 settlement calculation with ONVO.
- [ ] Build and test a new Staging APK before claiming the feature is available.

Until these checks pass, donations must remain visibly unavailable/disabled and no payment may be initiated.
