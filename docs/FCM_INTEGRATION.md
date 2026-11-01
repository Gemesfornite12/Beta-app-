# FCM Flutter and backend boundary

## Client implemented in `prueba`

The Flutter app initializes Firebase Messaging after Firebase Core and does not prompt on startup. The explicit **Notificaciones → Activar notificaciones** flow explains that the device token is sent to the registration service, then requests OS authorization and registers only after an authenticated Firebase session, explicit action, and successful backend response. The opt-out button unregisters this device; sign-out attempts to unregister first. Consent is stored per Firebase UID as a boolean only. FCM device tokens and Firebase ID tokens are not logged or persisted by the app. Token refresh re-registers only while that same UID has consented. The client receives foreground events, registers an isolate-safe background handler, and handles notification taps including cold-start launches. Notification bodies/data are not inspected or persisted by these handlers. On iOS it waits for APNs token availability before requesting an FCM token.

The registration client calls the already-deployed `register-fcm-device` function using the exact verified request fields: `action`, `appId` (`com.omnistudio.omnistudioFlutterPrototype`), `platform`, and `token`; request headers use the Supabase publishable client key as `apikey` and Firebase ID token as `Authorization: Bearer ...`. The CI build jobs pass `SUPABASE_PROJECT_URL` and `SUPABASE_PUBLISHABLE_KEY` into Dart only via `--dart-define`, sourced from the repository Actions secrets of those names. These are client configuration values, not service-role credentials. Missing configuration is rejected before any HTTP request. Do not add the Supabase service-role or Firebase service-account key to Flutter.

## Existing Supabase FCM functions (read-only inspection)

The Supabase project's deployed-function list already contains active `register-fcm-device` and `send-flutter-push` functions. The downloaded read-only function source shows that registration validates Firebase identity, validates app/platform/device token data, hashes the token, and writes to `fcm_device_tokens`; the push function reads that registry and calls Firebase Cloud Messaging HTTP v1. These backend paths are separate from AI Agent Ultimate chat. This confirms the existing backend path is present, but does not mean this Flutter app has registered a token or a push has been delivered. No function was invoked and no database data was written or changed.

The registration function's code independently validates the Firebase ID token, derives the UID server-side, validates app/platform/device token data, hashes the token, and scopes upsert/delete to that identity. Its `verify_jwt` is false in function metadata, so the function's own Firebase-token validation is part of its security boundary. The AI Agent Ultimate chat service and its routes are unchanged and remain independent of this FCM registration flow. No function was invoked and no database data was written or changed as part of this code change.

## iOS setup still to verify on signed device

The generator configures `UIBackgroundModes=remote-notification` and `Runner.entitlements` with APNs environment per build config. Actual signed-device validation still needs Xcode Runner's Push Notifications capability and Background Modes > Remote notifications enabled with correct provisioning profiles. No build, CI, physical-device test, function invocation, token registration, or push send was performed.

