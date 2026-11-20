# OmniStudio Flutter Prototype
for iOS building use ci/codemagic-ios-cloud-build
**Private incremental migration prototype — not the full OmniStudio Beta.** This repository stays separate from the Kotlin Android repository and production app. The confirmed Firebase project and app identifiers are preserved by the generated platform setup; no production signing or publishing is configured.

## Incremental migration currently present

- Social reads the existing `social_test/publicFeed`, accepted follows, the signed-in user's `postsByUser/{uid}`, and public-account posts listed in `social_test/directory`. It supports explicit text-post publishing using the existing Beta payload and paths, and authenticated per-post Me gusta / quitar Me gusta. The reaction schema matches Kotlin Beta: `social_test/likes/{ownerUid}/{postId}/{authenticatedUid} = true`, plus `social_test/preferences/{uid}/likedPosts/{ownerUid}_{postId}` with `{topics: {topic: true}}` and topic weights under `social_test/preferences/{uid}/topics/{topic}`. The UI changes only after the RTDB operations complete and shows the actual repository error on failure. It retains the local camera pipeline and face tracking in the camera tab. Android uses CameraX; iOS uses AVFoundation and MediaPipe Tasks Vision. Frames remain on-device; only normalized landmarks and frame dimensions cross into Flutter.
- Chat reads channels from RTDB `chats` and messages from `chats/{channelId}/messages`, with the existing `chat_channels/{channelId}/messages` Firestore compatibility fallback. A channel is displayed only when the authenticated account email is listed in its legacy `members[]` or `creatorEmail` fields. Message lists subscribe to RTDB changes and can be manually refreshed.
- Chat supports user-initiated text, image, and video sends. Gallery selection only creates a local preview; a separate Send tap starts upload. Images preview from the selected file. Videos require a real frame thumbnail generated from that video; a generic thumbnail is never substituted. The public Supabase `chat-media` bucket and Beta's authenticated `chat-media-access` signed-upload flow are used. The server chooses the path under `users/{authenticatedUid}/media/{mediaId}/{fileId}.{ext}` for both the original and video thumbnail; the client never supplies a UID, path, or original filename to the grant endpoint. Each file is limited to 50 MiB. Image messages set `mediaThumbnail` to the uploaded image URL; video messages set it to the URL of the separately uploaded JPEG frame.
- After upload, Chat preserves Beta-compatible message fields and writes only to RTDB `chats/{channelId}/messages/{messageId}`; success is shown only after the awaited RTDB write succeeds. Upload, grant, and RTDB errors are surfaced, and the message includes `mediaType`, `mediaUrl`, and `mediaThumbnail`. Firestore remains a read-only compatibility fallback; Flutter does not write the auxiliary Kotlin `media` index or new chat messages there. No Firebase rules, buckets, Supabase functions, or project configuration are changed by the client.
- Still pending in Chat: voice notes, reactions, delivery/read marking, typing/presence, calls, and channel/group administration. Still pending in Social: photo/video uploads and private media playback, comments, follow/profile/visibility management, and stories. Social text posts and likes are user-triggered writes; this increment does not alter the private `social-test-media` bucket or Firebase rules.
- A real Firebase Authentication gate precedes the prototype UI. It offers Google sign-in, email/password sign-in, email/password account creation, password-reset email, displays the authenticated account, and performs Firebase sign-out. Registration creates only the Firebase Auth identity and display name; it does not create an app profile or write to Supabase. Errors are mapped to actionable Spanish messages, including Google OAuth configuration code 10. There is no demo account or local backup identity.
- Auth and content repositories are injectable; Flutter tests use in-memory fakes only. CI tests never initialize Firebase or contact live auth/data services. Chat/Social adapters validate the current Firebase UID before reads; Chat revalidates before sending, and Social validates the session before text publishing, reaction reads, and reaction writes.
- `tool/prepare_platforms.py` re-applies platform identifiers, iOS Firebase plist/Google URL scheme, the Android Google Services plugin/config when present, the camera permission, MediaPipe settings, and iOS deployment target to generated scaffolds.

Firebase client config files are kept under `config/firebase/` and are client-side app configuration, not service-account credentials. Never add service-account keys, signing keystores, or passwords here. The iOS plist is configured for the registered iOS bundle ID. The Android `google-services.json` must also be supplied for the registered Android app before Android auth can be initialized or Android packages built.

## CI and limitations

CI runs Flutter 3.24.0, regenerates platform scaffolds, downloads/verifies the pinned MediaPipe model, and runs `flutter pub get`, `flutter analyze`, and mock-only `flutter test`; those tests do not initialize Firebase, upload files, or call live services. The macOS job builds and uploads an unsigned/no-codesign iOS debug app archive for seven days. Android debug APK/AAB creation and artifact upload are conditional on the registered Android Firebase config being present; otherwise those steps are explicitly skipped. Debug builds are test builds only, not production-signed releases. For a local build that uses media uploads, provide the existing stable public Supabase publishable key at build time with `--dart-define=SUPABASE_PUBLISHABLE_KEY=...`; do not provide a service-role key. The project URL and Firebase/app identifiers stay fixed.

Google sign-in requests only the `email` scope; it does not request extra Google API access. Firebase Authentication's Google provider must be enabled in the project. Android also depends on the registered Android app's Google Services client config and matching signing certificate fingerprints. Real Google account-picker behavior, Firebase account access, and camera behavior still require physical-device testing. Chat and Social are partial increments, not Beta parity. Maps, Documents, Music, and Downloads/settings remain unported placeholders. Sara Vault has a staging-only, read-only login preparation and form-review increment; the second authorization and login submission remain disabled.


## Sara autonomous tasks — production

All Sara mobile screens (chat, image/video analysis, credentials, and autonomous tasks) are configured to call the production AI Agent Ultimate Worker:
`https://ai-agent-ultimate.gonzalez24029.workers.dev`.
The screen validates the exact HTTPS host to prevent accidental calls to staging or an arbitrary endpoint. The optional `SARA_API_BASE_URL` compile-time define is retained for build tooling but cannot override the production host validation.

Task history refreshes every 30 seconds only while at least one task is queued or running. Concurrent history requests are coalesced, and per-task step requests are cached so ordinary widget rebuilds do not fan out duplicate HTTP requests. Pull-to-refresh and returning to the foreground remain available.

Sensitive-task approval opens a confirmation dialog showing the complete submitted prompt before sending the decision. The current Worker approval record exposes only a generic summary, not a structured target/resource/action breakdown. The UI warns about that limitation; this is not a complete transaction preview. Before enabling sensitive external writes, extend the API to return structured approval details and require confirmation of the exact recipient, resource, operation, and payload.

### Push notification prerequisites

- Android 13+: the generated manifest declares `POST_NOTIFICATIONS`; the app still requests notification permission at runtime.
- iOS: enable **Push Notifications** for the registered Runner App ID in Apple Developer, add the Push Notifications capability to the Xcode Runner target, and upload an APNs authentication key to the matching Firebase project. Physical-device delivery must be verified; simulator builds do not prove APNs delivery.
- Push delivery is optional for task execution. Tasks continue in Cloudflare even when push permission is denied or APNs is not configured.

Widget tests inject a fake Firebase ID-token provider and mock HTTP client; they do not contact Firebase or the production Worker.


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
