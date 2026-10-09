# OmniStudio Flutter Prototype

**Private incremental migration prototype — not the full OmniStudio Beta.** It remains separate from the Kotlin Android repository/PR and the production app. The Android application ID is fixed to `com.omnistudio.omnistudioFlutterPrototype` and the iOS bundle identifier to `com.omnistudio.omnistudioF`, matching the supplied Firebase registrations. Android debug artifacts on trusted CI runs use a stable test-only key stored in private GitHub Actions secrets; production signing, Firebase configuration/backend integration, and publishing remain out of scope.

## Milestone: local face tracking and face-anchored camera accessories

The Social/cámara screen uses native camera pipelines and the official MediaPipe Face Landmarker model on-device:

- **Android:** CameraX preview, still capture, and MediaPipe run inside the Android plugin.
- **iOS:** AVFoundation supplies the live preview frames and still-photo capture to a native Swift plugin. Official MediaPipe Tasks Vision runs locally in video mode on the camera queue. Flutter receives only normalized landmark coordinates and frame dimensions over the event channel; camera frames are not sent through a Dart method channel.
- **Accessories:** Orejas, Gafas, and Corona are anchored to face landmarks and rotate/scale with the face. These are simple 2D emoji overlays, not production AR assets, occlusion, 3D effects, or face identity recognition.
- **Privacy/lifecycle:** frames and inference remain local and are not retained or sent to a backend. Captures are written to temporary app storage. Camera, model, and texture resources are released on stop/dispose; the screen stops when backgrounded and restarts when resumed.
- **Model packaging:** CI downloads the same version-pinned Google-hosted `face_landmarker.task` into the Android assets and iOS plugin resource bundle, verifies its SHA-256, then builds. The large model is intentionally not committed to the repository.
- **iOS permission/registration:** the generated Runner plist has a camera-use explanation; Flutter's generated plugin registrant discovers the local plugin through its iOS platform declaration.

Flutter tests exercise normalized event parsing, camera-frame mapping through front mirroring and center crop, right-angle rotations, and the existing app/camera UI. Android behavior is retained.

## Validation and remaining limits

- The macOS CI job performs a **debug iOS build with `--no-codesign`** and uploads an unsigned `.app` archive for seven days. It contains no signing secrets and is not directly installable; installation requires an appropriately signed build.
- CI compilation cannot validate actual camera permission prompts, frame rate, alignment, device thermals, or capture quality. **Physical-device testing on iOS and Android remains required.**
- The prototype UI and sticker proof of concept are not the full Beta AR system. Chat, Mapas, Sara IA, Documentos, Música, and Descargas/ajustes remain explicit placeholders.
- Firebase registration/configuration remains a later checkpoint; no Firebase configuration or credentials are included.

## Build and checks

CI uses Flutter 3.24.0, generates the Android/iOS scaffolds, downloads and verifies the pinned model, runs `flutter pub get`, `flutter analyze`, and `flutter test`, builds a debug Android APK/App Bundle, and on macOS builds an unsigned iOS debug app. Test artifacts are private and expire after seven days. CI sets the Android application ID to `com.omnistudio.omnistudioFlutterPrototype` and the iOS bundle ID to `com.omnistudio.omnistudioF`; Android debug builds use the stable test-only key when CI secrets are available; PR builds without secrets fall back to an ephemeral debug key. No Firebase configuration or signing-key files are included in the repository.
