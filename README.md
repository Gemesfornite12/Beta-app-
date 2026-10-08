# OmniStudio Flutter Prototype

**Private proof-of-concept only — this is not the full OmniStudio Beta.** This is an independent Flutter test app. It does not modify or replace the existing Android project.

## Current scope

- Flutter app with Android and iOS project scaffolds.
- Live camera preview when a supported device grants camera access.
- Three manually selectable visual overlays: Orejas, Gafas, and Corona.
- Camera capture proof-of-concept.
- Clear on-screen notice: overlays are fixed/manual and do not track the face.

No face detector, MediaPipe Tasks, ML Kit, or identity recognition is integrated. Face-landmark detection and face-anchored filter placement are a later phase.

## Build

Use Flutter 3.24.0. CI runs `flutter pub get`, `flutter analyze`, `flutter test`, and debug APK/App Bundle builds. The CI APK is a debug/test-signed build; no production signing key is used.
