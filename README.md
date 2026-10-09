# OmniStudio Flutter Prototype

**Private incremental migration prototype — this is not the full OmniStudio Beta.** This standalone Flutter test app does not modify or replace the existing Android repository or its pull request.

## This milestone: navigation shell

The Flutter app now has an Inicio page and a navigation menu for the major Beta areas:

- **Social/cámara — partially migrated:** retains the working camera preview/capture proof of concept and its three manually selected overlays (Orejas, Gafas, Corona). The overlays are fixed and do not track faces.
- **Chat, Mapas, Sara IA, Documentos, Música, Descargas/ajustes — pending:** destinations exist so the shell can be exercised, but each page explicitly says “Siguiente fase · aún no conectado.” These are placeholders, not implemented functionality.

This change migrates navigation only. It does **not** connect Firebase, add production credentials, or port the full Beta feature set. The Android application ID/package identity and signing configuration are unchanged; CI builds test-signed artifacts only.

## Build and checks

Use Flutter 3.24.0. CI runs `flutter pub get`, `flutter analyze`, `flutter test`, and debug APK/App Bundle builds. Widget tests cover the menu destinations, placeholder messaging, and retained camera UI. The CI artifacts are private debug/test builds and expire after seven days.
