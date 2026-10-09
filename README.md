# OmniStudio Flutter Prototype

**Private incremental migration prototype — not the full OmniStudio Beta.** This repository stays separate from the Kotlin Android repository and production app. The confirmed Firebase project and app identifiers are preserved by the generated platform setup; no production signing or publishing is configured.

## Incremental migration currently present

- The Social/cámara screen retains its native local camera pipeline and MediaPipe face tracking. Android uses CameraX; iOS uses AVFoundation and MediaPipe Tasks Vision. Frames remain on-device; only normalized landmarks and frame dimensions cross into Flutter.
- A real Firebase Authentication gate now precedes the prototype UI. It offers email/password sign-in for existing accounts and Google sign-in, displays the authenticated account, and performs Firebase sign-out. There is no demo account, local backup identity, automatic account creation, profile write, or database write.
- Auth logic is behind an injectable interface; Flutter widget tests use an in-memory fake only. Tests and CI do not initialize Firebase or contact live auth/data services.
- `tool/prepare_platforms.py` re-applies platform identifiers, iOS Firebase plist/Google URL scheme, the Android Google Services plugin/config when present, the camera permission, MediaPipe settings, and iOS deployment target to generated scaffolds.

Firebase client config files are kept under `config/firebase/` and are client-side app configuration, not service-account credentials. Never add service-account keys, signing keystores, or passwords here. The iOS plist is configured for the registered iOS bundle ID. The Android `google-services.json` must also be supplied for the registered Android app before Android auth can be initialized or Android packages built.

## CI and limitations

CI runs Flutter 3.24.0, regenerates platform scaffolds, downloads/verifies the pinned MediaPipe model, and runs `flutter pub get`, `flutter analyze`, and mock-only `flutter test`. The macOS job builds and uploads an unsigned/no-codesign iOS debug app archive for seven days. Android debug APK/AAB creation and artifact upload are conditional on the registered Android Firebase config being present; otherwise those steps are explicitly skipped. Debug builds are test builds only, not production-signed releases.

Google sign-in requests only the `email` scope; it does not request extra Google API access. Firebase Authentication's Google provider must be enabled in the project. Android also depends on the registered Android app's Google Services client config and matching signing certificate fingerprints. Real Google account-picker behavior, Firebase account access, and camera behavior still require physical-device testing. Chat, Maps, Sara, Documents, Music, and Downloads/settings remain unported placeholders.
