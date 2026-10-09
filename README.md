# OmniStudio Flutter Prototype

**Private incremental migration prototype — not the full OmniStudio Beta.** This standalone Flutter test app does not modify or replace the existing Kotlin Android repository, its PR, production behavior, signing, or Firebase/backend. The migration remains phase-by-phase.

## Current milestone: local face tracking and anchored camera accessories

The Social/cámara screen replaces its manually fixed sticker with a native Android camera bridge and MediaPipe Face Landmarker. The bridge owns CameraX preview, capture, and analysis in one native pipeline. Raw camera frames remain in Android memory; Flutter receives only normalized landmark coordinates and frame metadata over an EventChannel. The app does not identify a person, persist face data, or send frames to a backend.

Implemented in this prototype:

- **Android:** front-camera CameraX preview and still-photo capture to the app cache; MediaPipe Face Landmarker runs locally in synchronous `VIDEO` mode on one analysis executor. CameraX `KEEP_ONLY_LATEST` limits queued work; the model is configured for one face.
- **Accessories:** Orejas, Gafas, and Corona emoji overlays are anchored to facial landmarks and rotate/scale with the face. This is a 2D proof of concept, not the Beta's production AR effects, 3D assets, occlusion, or face identity features.
- **Orientation/mirroring:** analysis frames are rotated upright natively; Flutter's tested coordinate mapper handles front-camera mirror and center-crop preview geometry. Camera and MediaPipe resources are released on stop/dispose; the screen stops on app pause and restarts on resume.
- **Model:** CI downloads the Google-hosted MediaPipe Face Landmarker task model and verifies a pinned SHA-256 before compiling. It is not checked into this private repository.
- **Tests:** Flutter widget tests cover the menu, pending destinations, and camera UI. Unit tests cover face-event parsing, 0/90/180/270-degree point rotation, mirroring, and center-crop mapping.

A third-party Flutter package claiming Android and iOS support was reviewed, but no Google-maintained Flutter plugin with verified cross-platform support was found. The prototype therefore uses the official native MediaPipe Tasks Android library behind a small Dart-facing package interface, leaving room for a separate iOS-native implementation.

## Explicit platform and validation gaps

- **iOS face tracking/camera:** pending. The local plugin currently has Android only; no iOS native tracking implementation or claim of iOS camera support is made.
- **Physical devices:** this phase has not yet been tested on a physical Android or iOS device. CI compilation and unit/widget tests do not establish camera behavior, visual alignment, frame rate, thermal performance, or lifecycle reliability on real hardware.
- **Performance:** synchronous video inference is selected to avoid the prior asynchronous callback-stall pattern, but real-device latency/FPS still needs measurement. Face analysis currently converts the YUV camera image to a JPEG-backed bitmap before inference, so optimization may be needed after device testing.
- **Overlay alignment:** camera sensor rotation and front mirroring are handled in code/tests, but actual sensor/texture transforms and crop alignment need physical-device verification. Stickers are simple emoji overlays, not production-grade accessories.
- **Other Beta modules:** Chat, Mapas, Sara IA, Documentos, Música, and Descargas/ajustes remain explicit placeholders.
- **Firebase/backend:** intentionally parked until Cristopher registers the Flutter app and grants configuration permission. No Firebase configuration or credentials are included.

## Build and checks

CI uses Flutter 3.24.0, generates temporary Android/iOS scaffolding, fetches the pinned MediaPipe model, then runs `flutter pub get`, `flutter analyze`, `flutter test`, and debug APK/App Bundle builds. CI outputs are private debug/test artifacts and expire after seven days. The generated Android min SDK is 24 for MediaPipe Tasks. No production package identity or signing keys are changed.
