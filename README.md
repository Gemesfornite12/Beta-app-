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

The Sara Vault screen now supports a first, preparation-only authorization for saved HTTPS web-password items. The app decrypts the selected item locally, fetches and fingerprints the staging RSA public key, creates the RSA-OAEP-256 + AES-256-GCM envelope on-device, and submits only ciphertext to `/v1/vault/execute-login`. It displays the Worker-validated redacted form preview and can mark the exact form action/fingerprint as owner-reviewed. It never submits credentials. The Worker now supports creating a separate session-bound `login.submit` authorization after owner review, but the Flutter screen does not yet request or approve that second grant. Credential fill, form submission, authenticated-result verification, and cleanup after a submit attempt remain blocked by the executor's HTTP 423 gate. The Flutter changes are staging-only and are not deployed to app stores.

Before approving the first preparation authorization, Flutter now checks that the local vault is unlocked, the selected credential matches the requested origin, and the staging RSA public key fingerprint is valid. Temporary key/plaintext byte buffers are cleared after use.

 
## Sara Vault — E2B-only credential boundary (2026-11-20)

The app no longer decrypts saved login items or creates a credential envelope for the Northflank executor. The previous client-side login handoff is not compliant with the requirement that credential decryption happen only inside an isolated E2B sandbox. The first-stage login authorization is now explicitly rejected in the UI until an E2B-generated ephemeral public key is registered and bound to the exact owner/device/task/item/origin/session. The client must then wrap only its already-unlocked vault master key to that E2B public key; it must never decrypt the stored credential item for browser login.

The app's `prepareLogin` API fails closed as a second defensive layer. The review model and owner-review API remain for the future session flow, but no browser login preparation is currently enabled. This does not affect ordinary vault storage/recovery. Do not use real credentials for browser login until E2B-only key handoff, second independent submit authorization, isolated form handling, authenticated-result verification and sandbox teardown are implemented and tested.

 
### E2B master-key wrapping primitive

Flutter now has a separate `SaraVaultMasterKeyEnvelope` helper that wraps only the already-unlocked 32-byte vault master key to a per-session E2B RSA public key. Its RSA-OAEP-256 label binds the key ID, owner, device, task, item, HTTPS origin, session and 90-second expiry to match the E2B broker. It does not decrypt a vault item or create plaintext username/password data. This helper is not yet connected to the Worker session API; no key is currently sent and login remains blocked.

 
### E2B public-key preview and second-authorization client methods

The Flutter client can now fetch an owner-scoped form preview together with the registered E2B public key, verify its SHA-256 fingerprint and origin/session binding, and request a separate pending `login.submit` authorization only for an `owner_reviewed` preview. This does not approve the second authorization or submit a form. The active UI remains fail-closed until the executor's isolated submit/verify/cleanup path is implemented.


### Sara Vault preview UI quality fix (2026-11-20)

The metadata-only preview dialog now uses standard Dart string interpolation for the origin, method and redacted field labels. This is a lint-only cleanup; it does not change the preview scope, authorization state or blocked submit behavior.

### Sara Vault E2B read-only preparation

The staging Flutter client now calls the metadata-only `/v1/vault/execute-login` route after the owner approves the first `login` authorization. It then retrieves the session's redacted form preview and the E2B broker public key/fingerprint, validates that fingerprint, and displays the exact HTTPS form action and safe field descriptors. The owner can record the preview review; this does not decrypt the vault item, wrap or transmit the master key, fill fields, create the second submit grant, or submit a form. The final submit remains blocked until the second independent authorization and isolated browser execution are implemented.

 
### Read-only E2B preview

The app now calls the metadata-only Worker preparation route, then fetches the owner-scoped preview and verifies the E2B public-key fingerprint, exact origin, form action and field descriptors. The login review UI does not read the saved password for this flow and clearly states that no credential is decrypted, no field is filled and no form is submitted. It records owner review only; final submit remains blocked with HTTP 423.
