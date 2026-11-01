# FCM Flutter and backend boundary

## Client implemented in `prueba`

The Flutter app initializes Firebase Messaging after Firebase Core and does not prompt on startup. The explicit **Notificaciones → Activar notificaciones** flow asks the OS for authorization. The client receives foreground events, registers an isolate-safe background handler, and handles taps from a notification including a cold-start launch. Notification bodies/data are not inspected, displayed, logged, or persisted by these handlers. On iOS it waits for APNs token availability before requesting an FCM token. Token value is discarded immediately; no registration API is called from the app.

## Existing Supabase FCM functions (read-only inspection)

The Supabase project's deployed-function list already contains active `register-fcm-device` and `send-flutter-push` functions (both version 1). The downloaded read-only function source shows that `register-fcm-device` independently validates Firebase identity, validates app/platform/device token data, hashes the token, and writes to `fcm_device_tokens`; `send-flutter-push` reads that registry and calls Firebase Cloud Messaging HTTP v1. These are backend integration paths, beyond the AI Agent Ultimate chat path. This confirms the backend is not missing, but does not mean this Flutter app has registered a token or a push has been delivered. No function was invoked and no database data was written or changed.

The registration function's code expects an authenticated Firebase ID token and a request carrying the FCM token, the app ID, platform and action (plus validation-defined details). A future client wiring change should be reviewed against the full deployed request validator/authorization contract and must explicitly register/unregister after consent and on sign-out/device-token refresh; this commit deliberately does none of that. `verify_jwt` is false on the function metadata, so the function's own Firebase-token validation is part of its security boundary. Do not put Supabase service-role or Google service-account credentials in Flutter.

## iOS setup still to verify on signed device

The generator configures `UIBackgroundModes=remote-notification` and `Runner.entitlements` with APNs environment per build config. Actual signed-device validation still needs Xcode Runner's Push Notifications capability and Background Modes > Remote notifications enabled and correct provisioning profiles. No build, CI, physical-device test, or push send was performed.
