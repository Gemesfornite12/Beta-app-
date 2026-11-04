# OmniStudio Flutter Prototype

**Private incremental migration prototype — not the full OmniStudio Beta.** This repository stays separate from the Kotlin Android repository and production app. The confirmed Firebase project and app identifiers are preserved by the generated platform setup; no production signing or publishing is configured.

## Incremental migration currently present

- Social reads the existing `social_test/publicFeed`, accepted follows, the signed-in user's `postsByUser/{uid}`, and public-account posts listed in `social_test/directory`. It supports explicit text-post publishing using the existing Beta payload and paths, and authenticated per-post Me gusta / quitar Me gusta. The reaction schema matches Kotlin Beta: `social_test/likes/{ownerUid}/{postId}/{authenticatedUid} = true`, plus `social_test/preferences/{uid}/likedPosts/{ownerUid}_{postId}` with `{topics: {topic: true}}` and topic weights under `social_test/preferences/{uid}/topics/{topic}`. The UI changes only after the RTDB operations complete and shows the actual repository error on failure. It retains the local camera pipeline and face tracking in the camera tab. Android uses CameraX; iOS uses AVFoundation and MediaPipe Tasks Vision. Frames remain on-device; only normalized landmarks and frame dimensions cross into Flutter.
- Chat reads channels from RTDB `chats` and messages from `chats/{channelId}/messages`, with the existing `chat_channels/{channelId}/messages` Firestore compatibility fallback. A channel is displayed only when the authenticated account email is listed in its legacy `members[]` or `creatorEmail` fields. Message lists subscribe to RTDB changes and can be manually refreshed.
- Chat supports user-initiated text, image, and video sends. Gallery selection only creates a local preview; a separate Send tap starts upload. Images preview from the selected file. Videos require a real frame thumbnail generated from that video; a generic thumbnail is never substituted. The public Supabase `chat-media` bucket and Beta's authenticated `chat-media-access` signed-upload flow are used. The server chooses the path under `users/{authenticatedUid}/media/{mediaId}/{fileId}.{ext}` for both the original and video thumbnail; the client never supplies a UID, path, or original filename to the grant endpoint. Each file is limited to 50 MiB. Image messages set `mediaThumbnail` to the uploaded image URL; video messages set it to the URL of the separately uploaded JPEG frame.
- After upload, Chat preserves Beta-compatible message fields and writes only to RTDB `chats/{channelId}/messages/{messageId}`; success is shown only after the awaited RTDB write succeeds. Upload, grant, and RTDB errors are surfaced, and the message includes `mediaType`, `mediaUrl`, and `mediaThumbnail`. Firestore remains a read-only compatibility fallback; Flutter does not write the auxiliary Kotlin `media` index or new chat messages there. No Firebase rules, buckets, Supabase functions, or project configuration are changed by the client.
- Still pending in Chat: voice notes, reactions, delivery/read marking, typing/presence, calls, and channel/group administration. Still pending in Social: photo/video uploads and private media playback, comments, follow/profile/visibility management, and stories. Social text posts and likes are user-triggered writes; this increment does not alter the private `social-test-media` bucket or Firebase rules.
- A real Firebase Authentication gate precedes the prototype UI. It offers email/password sign-in for existing accounts and Google sign-in, displays the authenticated account, and performs Firebase sign-out. There is no demo account, local backup identity, automatic account creation, or profile write.
- Auth and content repositories are injectable; Flutter tests use in-memory fakes only. CI tests never initialize Firebase or contact live auth/data services. Chat/Social adapters validate the current Firebase UID before reads; Chat revalidates before sending, and Social validates the session before text publishing, reaction reads, and reaction writes.
- `tool/prepare_platforms.py` re-applies platform identifiers, iOS Firebase plist/Google URL scheme, the Android Google Services plugin/config when present, the camera permission, MediaPipe settings, and iOS deployment target to generated scaffolds.

Firebase client config files are kept under `config/firebase/` and are client-side app configuration, not service-account credentials. Never add service-account keys, signing keystores, or passwords here. The iOS plist is configured for the registered iOS bundle ID. The Android `google-services.json` must also be supplied for the registered Android app before Android auth can be initialized or Android packages built.

## CI and limitations

CI runs Flutter 3.24.0, regenerates platform scaffolds, downloads/verifies the pinned MediaPipe model, and runs `flutter pub get`, `flutter analyze`, and mock-only `flutter test`; those tests do not initialize Firebase, upload files, or call live services. The macOS job builds and uploads an unsigned/no-codesign iOS debug app archive for seven days. Android debug APK/AAB creation and artifact upload are conditional on the registered Android Firebase config being present; otherwise those steps are explicitly skipped. Debug builds are test builds only, not production-signed releases. For a local build that uses media uploads, provide the existing stable public Supabase publishable key at build time with `--dart-define=SUPABASE_PUBLISHABLE_KEY=...`; do not provide a service-role key. The project URL and Firebase/app identifiers stay fixed.

Google sign-in requests only the `email` scope; it does not request extra Google API access. Firebase Authentication's Google provider must be enabled in the project. Android also depends on the registered Android app's Google Services client config and matching signing certificate fingerprints. Real Google account-picker behavior, Firebase account access, and camera behavior still require physical-device testing. Chat and Social are partial increments, not Beta parity. Maps, Sara, Documents, Music, and Downloads/settings remain unported placeholders.


## Sara staging push notifications

This branch connects Flutter device registration directly to the isolated Sara staging
Worker at `https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev`.
It does not use the Supabase `register-fcm-device` Edge Function for push registration.

- After the signed-in user explicitly grants OS notification permission, Flutter sends
  the FCM token to `POST /v1/devices/push` with the Firebase ID token and platform.
- On opt-out or sign-out, the app sends `DELETE /v1/devices/push` for that same token.
- The Worker derives the owner UID from the verified Firebase ID token; the app never
  submits a UID for device ownership.
- Token refresh re-registers only for a UID that previously consented.
- The FCM service does not persist device tokens locally or log notification payloads.
- This is staging-only. Do not replace the endpoint with production in this test branch.

The Worker must be configured separately with the Firebase service-account email and
private key as Cloudflare secrets, and the staging Supabase migration
`202611030001_push_devices.sql` must be applied to the staging project. iOS also
requires the APNs key configured in Firebase. No real-device delivery is claimed until
those steps and Android/iOS device tests are completed.
