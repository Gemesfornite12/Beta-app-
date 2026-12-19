# OmniStudio Flutter Prototype
for iOS building use ci/codemagic-ios-cloud-build
**Private incremental migration prototype — not the full OmniStudio Beta.** This repository stays separate from the Kotlin Android repository and production app. The confirmed Firebase project and app identifiers are preserved by the generated platform setup; no production signing or publishing is configured.

## Incremental migration currently present

- Social reads the existing `social_test/publicFeed`, accepted follows, the signed-in user's `postsByUser/{uid}`, and public-account posts listed in `social_test/directory`. It supports explicit text-post publishing using the existing Beta payload and paths, and authenticated per-post Me gusta / quitar Me gusta. The reaction schema matches Kotlin Beta: `social_test/likes/{ownerUid}/{postId}/{authenticatedUid} = true`, plus `social_test/preferences/{uid}/likedPosts/{ownerUid}_{postId}` with `{topics: {topic: true}}` and topic weights under `social_test/preferences/{uid}/topics/{topic}`. The UI changes only after the RTDB operations complete and shows the actual repository error on failure. It retains the local camera pipeline and face tracking in the camera tab. Android uses CameraX; iOS uses AVFoundation and MediaPipe Tasks Vision. Frames remain on-device; only normalized landmarks and frame dimensions cross into Flutter.
- Chat reads channels from RTDB `chats` and messages from `chats/{channelId}/messages`, with the existing `chat_channels/{channelId}/messages` Firestore compatibility fallback. A channel is displayed only when the authenticated account email is listed in its legacy `members[]` or `creatorEmail` fields. Message lists subscribe to RTDB changes and can be manually refreshed.
- Chat supports user-initiated text, image, video, and recorded voice-note sends. Gallery selection only creates a local preview; a separate Send tap starts upload. Images preview from the selected file. Videos require a real frame thumbnail generated from that video; a generic thumbnail is never substituted. The public Supabase `chat-media` bucket and Beta's authenticated `chat-media-access` signed-upload flow are used. The server chooses the path under `users/{authenticatedUid}/media/{mediaId}/{fileId}.{ext}` for both the original and video thumbnail; the client never supplies a UID, path, or original filename to the grant endpoint. Each file is limited to 50 MiB. Image messages set `mediaThumbnail` to the uploaded image URL; video messages set it to the URL of the separately uploaded JPEG frame.
- After upload, Chat preserves Beta-compatible message fields and writes only to RTDB `chats/{channelId}/messages/{messageId}`; success is shown only after the awaited RTDB write succeeds. Upload, grant, and RTDB errors are surfaced, and the message includes `mediaType`, `mediaUrl`, and `mediaThumbnail`. Firestore remains a read-only compatibility fallback; Flutter does not write the auxiliary Kotlin `media` index or new chat messages there. No Firebase rules, buckets, Supabase functions, or project configuration are changed by the client.
- Voice and video calls are reported working in the user's manual app test (see “Voice and video calls — current status”). Still pending in Chat: delivery/read marking, typing/presence, and channel/group administration. Voice-note recording and playback are implemented; confirm real device capture, signed upload, and cross-account playback before treating them as fully accepted. Still pending in Social: photo/video uploads and private media playback, comments, follow/profile/visibility management, and stories. Social text posts and likes are user-triggered writes; this increment does not alter the private `social-test-media` bucket or Firebase rules.
- A real Firebase Authentication gate precedes the prototype UI. It offers Google sign-in, email/password sign-in, email/password account creation, password-reset email, displays the authenticated account, and performs Firebase sign-out. Registration creates only the Firebase Auth identity and display name; it does not create an app profile or write to Supabase. Errors are mapped to actionable Spanish messages, including Google OAuth configuration code 10. There is no demo account or local backup identity.
- Auth and content repositories are injectable; Flutter tests use in-memory fakes only. CI tests never initialize Firebase or contact live auth/data services. Chat/Social adapters validate the current Firebase UID before reads; Chat revalidates before sending, and Social validates the session before text publishing, reaction reads, and reaction writes.
- `tool/prepare_platforms.py` re-applies platform identifiers, iOS Firebase plist/Google URL scheme, the Android Google Services plugin/config when present, the camera permission, MediaPipe settings, and iOS deployment target to generated scaffolds.

Firebase client config files are kept under `config/firebase/` and are client-side app configuration, not service-account credentials. Never add service-account keys, signing keystores, or passwords here. The iOS plist is configured for the registered iOS bundle ID. The Android `google-services.json` must also be supplied for the registered Android app before Android auth can be initialized or Android packages built.

## Voice and video calls — current status (2026-12-02)

Voice calls and video calls are reported working in the user's manual test of the app. This records the observed functional status; it does not by itself establish a complete platform/device test matrix, call quality under different network conditions, reconnection behavior, or CI coverage. Keep those as separate acceptance checks. Channel/group administration, read/delivery receipts and typing/presence remain separate work items; voice-note device acceptance remains separate.

## CI and limitations

CI runs Flutter 3.24.0, regenerates platform scaffolds, downloads/verifies the pinned MediaPipe model, and runs `flutter pub get`, `flutter analyze`, and mock-only `flutter test`; those tests do not initialize Firebase, upload files, or call live services. The macOS job builds and uploads an unsigned/no-codesign iOS debug app archive for seven days. Android debug APK/AAB creation and artifact upload are conditional on the registered Android Firebase config being present; otherwise those steps are explicitly skipped. Debug builds are test builds only, not production-signed releases. For a local build that uses media uploads, provide the existing stable public Supabase publishable key at build time with `--dart-define=SUPABASE_PUBLISHABLE_KEY=...`; do not provide a service-role key. The project URL and Firebase/app identifiers stay fixed.

Google sign-in requests only the `email` scope; it does not request extra Google API access. Firebase Authentication's Google provider must be enabled in the project. Android also depends on the registered Android app's Google Services client config and matching signing certificate fingerprints. Real Google account-picker behavior, Firebase account access, and camera behavior still require physical-device testing. Chat and Social are partial increments, not Beta parity. Maps, Documents, Music, and Downloads/settings remain unported placeholders. Sara Vault has a staging-only, read-only login preparation and form-review increment; the second authorization and login submission remain disabled.


## Sara mobile bridge — Staging only on this branch

On this Staging feature branch, Sara's mobile modules (chat, image/video analysis, API credentials, crypto tools, and autonomous tasks) use only the Sara Staging Worker:
`https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev`.
The app validates the exact HTTPS host and rejects the Production Worker or any other host before sending credentials. The `SARA_API_BASE_URL` compile-time define may select the Staging endpoint for builds, but cannot redirect this branch to Production. The Production health check and release-build job remain reserved for the default/production branches.

Task history refreshes every 30 seconds only while at least one task is queued or running. Concurrent history requests are coalesced, and per-task step requests are cached so ordinary widget rebuilds do not fan out duplicate HTTP requests. Pull-to-refresh and returning to the foreground remain available.

Sensitive-task approval opens a confirmation dialog showing the complete submitted prompt before sending the decision. The current Worker approval record exposes only a generic summary, not a structured target/resource/action breakdown. The UI warns about that limitation; this is not a complete transaction preview. Before enabling sensitive external writes, extend the API to return structured approval details and require confirmation of the exact recipient, resource, operation, and payload.

### Push notifications — current status

FCM notifications are functioning in the current app setup. The shared `OmniPushNotifications` service provides:

- FCM initialization and token registration for the signed-in Firebase user through the staging Worker endpoint `POST /v1/devices/register`; the request uses the Firebase ID token and includes the device platform.
- Token refresh handling and account-change handling; registration is not performed without notification permission or a signed-in user.
- Foreground notification presentation, background FCM handler registration, notification-open handling, and routing events for the app.
- A per-user local notification inbox with read/unread state and clear-inbox support. Notification and sound preferences are respected for foreground alerts.
- Local navigation-turn notifications are implemented separately by the Maps screen.

The connected Supabase project contains `public.fcm_device_tokens` with user ID, app ID, platform, token hash, FCM token and timestamps. It also contains `public.sara_push_event_deliveries` for task-push delivery tracking. Device-token writes must remain server-side through the authenticated Worker endpoint; never expose service-role credentials in Flutter.

Platform setup still matters: Android 13+ requires the runtime `POST_NOTIFICATIONS` permission. iOS requires the Push Notifications capability and a matching APNs authentication key in Firebase; APNs delivery should be verified on a physical iOS device. A working FCM flow in the current setup does not by itself prove every platform/device configuration.

Widget tests inject a fake Firebase ID-token provider and mock HTTP client; they do not contact Firebase or the staging Worker, and therefore are not live push-delivery tests.


## Sara Vault — staging login preparation

The Sara Vault screen now supports a metadata-only first authorization for saved HTTPS web-password items. After owner approval, Flutter sends only authorization/task/item/origin metadata to `/v1/vault/execute-login`; Worker dispatches the read-only preparation to the E2B executor. Flutter retrieves the redacted form preview and the E2B broker public key/fingerprint, verifies the key binding, and lets the owner record the exact form action/fingerprint review. It does not decrypt the vault item, send the master key or vault ciphertext, fill fields, or submit a form. The second `login.submit` authorization can be created by Worker after review, but Flutter has not yet wired its separate approval and dispatch. Final submit remains HTTP 423.

Before approving the first preparation authorization, Flutter now checks that the local vault is unlocked, the selected credential matches the requested origin, and the staging RSA public key fingerprint is valid. Temporary key/plaintext byte buffers are cleared after use.

 
## Sara Vault staging status (2026-11-20)

The Flutter client can request a metadata-only E2B preparation after the owner approves the first `login` authorization. It sends only authorization ID, task ID, item ID and exact HTTPS origin. It then retrieves the owner-scoped preview and E2B public key/fingerprint, validates the fingerprint and form origin/action, and displays redacted field descriptors for owner review.

The login review UI does not read the saved password. It clearly states that no credential is decrypted, no form field is filled and no form is submitted in this stage. The client contains a separate helper that wraps the already-unlocked 32-byte vault master key to a per-session E2B public key, but the active UI does not call it or transmit it.

The Worker can create a session-bound second `login.submit` authorization after owner review, but the Flutter screen does not yet request or approve that second grant. The executor's final submit route remains HTTP 423. Credential fill, submission, authenticated-state verification, CAPTCHA/MFA handoff and cleanup after a submit attempt are not complete.

These changes are staging-only. Worker migrations 0017–0020 have not been applied, no Worker deployment has occurred, and the app has not been released to app stores. Do not use real credentials for browser login yet.


## Sara Vault — segunda autorización independiente y vista E2B

En la rama `feat/sara-vault-login-authorization`, Flutter solicita una autorización `login.submit` independiente solo después de que el Worker haya registrado la revisión del formulario en la misma sesión E2B. La solicitud incluye session/task/item/origin/form_action/form_fingerprint; el Worker comprueba que coincidan con la sesión viva y revisada. Flutter muestra el destino exacto y pide una segunda confirmación explícita antes de aprobar o rechazar ese grant.

**Límite de seguridad vigente:** aprobar `login.submit` solo registra el permiso independiente; no ejecuta el envío. El ejecutor sigue bloqueando el envío con HTTP 423 porque aún faltan la entrega de clave/cifrado dentro del sandbox, el rellenado y envío exactos, la verificación de sesión autenticada y el cleanup end-to-end. No usar credenciales reales.

El diálogo de revisión muestra un panel de inspección E2B con estado, caducidad, origen, acción exacta, huella y campos sin valores. Esto es una visualización de metadatos de la sesión, no una transmisión de pantalla: el proveedor/executor actual no expone todavía un stream o capturas seguras para Flutter. No se capturan imágenes cuando pueda haber contraseñas u OTP.


### Captura visual de Sara en E2B

Flutter muestra una captura JPEG de Chromium recibida directamente en la respuesta autenticada de preparación. Es una captura única de solo lectura, anterior al descifrado y a cualquier interacción con credenciales. Los controles editables se enmascaran en el navegador; Flutter valida el tamaño máximo (105 KB) y la firma JPEG. La captura no se guarda en D1 ni se registra. Esto no equivale a video ni a streaming en vivo.


## Release gate and cross-platform status — 20 November 2026

This branch is a staging implementation branch. Flutter pipeline `3095343744`: `flutter_quality` passed and `android_staging_debug_build` passed, producing unsigned debug artifact `Sara-Staging-Android-Debug-ea55bd19.zip` (job `18231202880`). The separate `android_staging_signed_build` job was manually started on request and must finish successfully before any signed APK can be claimed (job `18231202881`). Debug APKs are not release-signed.

### Android signing

The signed staging job uses protected GitLab CI/CD variables `PRODUCTION_KEYSTORE_B64`, `PRODUCTION_KEYSTORE_PASSWORD`, and optionally `PRODUCTION_KEY_ALIAS` / `PRODUCTION_KEY_PASSWORD`. The keystore is materialized with restrictive permissions and removed by a shell trap; signing secrets and keystore bytes must never be committed, printed, or embedded in the app. A successful build is not proof of the expected signer until the APK is checked with `apksigner verify --print-certs` and its certificate fingerprint is compared with the approved upload/release certificate. Do not distribute the APK or upload it to Play until that comparison and device smoke tests pass.

### iOS build and signing

The shared Flutter application and plugin contain iOS implementations, including the AVFoundation + MediaPipe Tasks Vision face-tracking plugin. Root `codemagic.yaml` defines a signed staging IPA workflow (`sara-ios-cloud-build`) and a separate manually-triggered TestFlight workflow (`sara-ios-testflight-release`). The iOS signing workflow requires the configured Codemagic App Store Connect integration, Apple Developer distribution signing for bundle ID `com.omnistudio.omnistudioFlutterPrototype`, and protected `MAPBOX_ACCESS_TOKEN`. These workflows have not been executed or verified from this GitLab session; a YAML definition is not a signed IPA. TestFlight submission and App Store publication remain separate actions; do not submit or publish without explicit approval.

### Shared modules and remaining parity

Flutter UI/services are shared by Android and iOS where supported, but platform capability does not mean every Beta module is complete. Current code includes partial Authentication, Chat, Social, Maps, Sara screens/tasks, notifications, local Documents, Music, Downloads and Settings. The roadmap records remaining work: voice notes, read/delivery and typing/presence, channel/group administration, Social media uploads/comments/profiles/following/stories, cloud document sync/preview/share, playlists/sync, background downloads, global preferences, APNs credentials and physical-device delivery verification. Voice and video calls are reported working in a manual app test; platform coverage and broader device/network acceptance are not documented here. Do not mark a module complete until it has UI, real repository/API contract, per-user authorization, error/loading/empty states, automated tests and integration/device tests where required.

### Sara Vault safety gate

The E2B preview is a single pre-credential JPEG frame, not live video. Login preparation remains read-only. Credential decryption, exact-form fill/submit, authenticated-state verification and complete teardown are not implemented end-to-end; keep `vault.login.submit` at HTTP 423. Do not process real credentials. The latest Worker screenshot relay change is committed and CI-verified but not deployed to staging. Northflank executor environment wiring and the Worker↔executor live callback round-trip remain pending.

### Environment and release policy

Keep this work on the staging branch. Do not deploy production, change Firebase/Supabase production rules/data, publish to Play/App Store, or submit to TestFlight as part of CI. Never place service-role keys, signing private keys, passwords, APNs keys, E2B keys or Worker HMAC secrets in source control, Flutter assets, screenshots, traces or logs.


## iOS module increment — local playlists, share sheet and camera lifecycle

The shared local Documents, Music and Downloads screens expose the native iOS share sheet for files already stored in the app sandbox. iOS can hand a selected file to a compatible installed app; this is export/share, not cloud synchronization or an in-app Office/PDF renderer. The Music module now supports locally persisted playlists (create, filter, add tracks and delete a playlist); playlist data is device-local and is not synchronized between devices or accounts. The MediaPipe iOS camera bridge now pauses capture when the app enters the background and resumes only when a camera session was explicitly started and the app returns to the foreground; stopping/disposal clears that resume intent.

Still not complete: read receipts/typing/presence and channel administration; voice-note device acceptance remains pending; voice and video calls are reported working in a manual app test; Social media uploads/comments/follows/profiles/stories; cloud document sync and full Office/PDF preview; background downloads with an iOS background URLSession; global locale/theme wiring; APNs credentials and physical-device delivery. These require the existing Beta backend contracts/rules, additional platform capabilities or Apple account configuration and cannot be safely invented in the client. Sara Vault remains fail-closed at HTTP 423 for final login submission.

## Sara direct E2B browser integration — Android and iOS (Staging)

The Sara browser screen in Flutter now calls the direct authenticated Staging Worker endpoint `POST /v1/browser/visit` for read-only HTTPS page inspection.

- Android and iOS share the same Dart implementation in `lib/sara/sara_browser_screen.dart`; no platform-specific browser API or credential storage is used.
- The app obtains the current Firebase ID token from Firebase Authentication (or the injected token provider in tests) and sends it as `Authorization: Bearer ...`. The token is never persisted by this feature or logged.
- Request JSON: `{ "url": "https://example.com" }`. The client validates HTTPS URLs and pins requests to the exact Sara Staging Worker host before attaching the token.
- The client verifies `ok: true`, `e2b_verified: true`, `provider: "e2b"`, `browser: "chromium"`, and `mode: "read_only"` before showing the returned title, final URL, HTTP status and page text.
- A chat prompt containing an explicit HTTPS URL and a read-only navigation verb (for example, “abre”, “visita”, “revisa”, “consulta” or “lee”) opens this direct browser screen. It does not create a task or enqueue a Workflow. GitLab API requests and write-oriented tasks remain on their existing approved paths.
- This endpoint performs a bounded read-only page visit. It is not a live interactive browser session, does not click buttons or submit forms, and does not complete logins, purchases, account creation or other writes.
- Android and iOS use the same HTTPS endpoint. The Staging branch/build configuration remains pinned to `https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev`; no Production host is enabled by this integration.

**Verification boundary:** source integration and automated mock tests are part of this branch. A successful Flutter CI run is required before marking the change verified. Physical Android and iOS device tests and a live authenticated E2B request remain separate acceptance checks. No app-store release or Production deployment is implied.

## Sara Playwright Live View — Staging (2026-11-27)

This Flutter branch adds the client for Sara's same-session browser handoff. It is distinct from the read-only E2B page viewer and the earlier Sara Vault preview.

### User flow
1. The signed-in user creates a browser session through the Staging Worker with the current Firebase ID token.
2. The user selects manual control; the screen consumes the authenticated multipart MJPEG stream from that browser session.
3. Mouse, keyboard and text input are sent as manual input.
4. On resume, the stream is cancelled and Sara resumes AI control in the same browser session.
5. Closing the session releases the remote browser and local stream resources.

### Security behavior
- This branch targets the Sara Staging Worker, not Production.
- Session ownership is enforced server-side using the authenticated Firebase UID; a UID supplied by UI/request JSON is not proof of ownership.
- Credentials and verification codes are typed directly into the browser. Do not put them in prompts, logs, analytics, AI screenshots or source control.
- During manual control the Worker blocks AI navigation, inspection, commands and screenshot capture. The MJPEG stream is displayed to the user, not exposed as an AI screenshot endpoint.
- Explicitly close sessions after testing.

### Build and verification boundary
- Flutter uses continuous multipart MJPEG rather than periodic screenshot polling.
- Widget tests mock HTTP and exercise the status → manual_start → stream flow and frame parsing. They do not prove live backend connectivity or real-browser behavior.
- Backend health evidence: [Northflank pipeline 3125043921](https://gitlab.com/Gemesfornite12/Sara-AI-Egress-Proxy-for-northflank/-/pipelines/3125043921). Worker Staging evidence: [pipeline 3125039856](https://gitlab.com/Gemesfornite12/ai-agent-ultimate/-/pipelines/3125039856).
- Flutter CI record: [pipeline 3125054217](https://gitlab.com/Gemesfornite12/OmniStudio-Flutter-Prototype/-/pipelines/3125054217). Check the live Android build job before claiming an APK exists.
- Real-device streaming, manual login/2FA, credential isolation, same-session resume, cross-user denial, cleanup and network-egress protections remain acceptance tests.
- This README update does not publish an APK, release to an app store, deploy Production or change Production configuration.


### Sara Live View — video and audio status (Android Staging)

Live View has an implemented real-time video path using Metered Realtime, with raw WebRTC/TURN and MJPEG fallbacks. The Chromium publisher is implemented to send the masked browser canvas as video and capture the session-specific PulseAudio output as a WebRTC audio track. Flutter joins the same owner- and session-scoped channel, enables received audio tracks, and plays them through the native RTC renderer. The authenticated WebM/Opus endpoint remains a fallback if the Metered stream arrives without an audio track; it captures webpage HTML audio/video playback, not the Android microphone. The stream is not persisted.

Automated tests cover the WebM/Opus response contract and the Metered publisher's audio/video track contract. CI-side publisher checks do not prove audible playback on the phone. **Physical-device acceptance is still pending:** open an active Sara Live View on Android, play audio in the remote webpage, confirm that sound is audible and synchronized with the video, then test mute/volume, reconnect, and the WebM/Opus fallback. DRM, cross-origin playback, browser autoplay restrictions, and device audio routing can affect playback. This staging increment does not claim iOS audio support or completed end-to-end audio validation.
