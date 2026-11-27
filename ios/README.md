The iOS runner scaffold is generated in CI from Flutter 3.24.0 and receives `NSCameraUsageDescription` from `tool/prepare_platforms.py`. The local `mediapipe_face_tracker` Flutter plugin registers its Swift AVFoundation/MediaPipe Tasks Vision pipeline through Flutter's generated plugin registrant. Camera frames stay native; the EventChannel carries only normalized face landmarks and frame dimensions. CI downloads and SHA-256 verifies the pinned task model into the plugin's resource bundle, then runs an unsigned, no-signing debug iOS build. Physical iPhone camera, overlay alignment, performance, and lifecycle testing remains outstanding.


## Platform modules and release signing status — 20 November 2026

The iOS application uses the shared Flutter feature code. The native face-tracking plugin is implemented with AVFoundation and MediaPipe Tasks Vision; camera frames remain native and only normalized landmarks/frame dimensions cross the Flutter event channel. Location, Firebase, media picking, audio, file storage, secure storage and notifications use Flutter plugins and require iOS permission/capability configuration plus physical-device validation.

### Existing module coverage

- Authentication: Firebase Auth UI and session gate; Google/email flows still need real-device/provider validation.
- Chat and Social: partial shared Flutter implementations; see root README and `docs/OMNISTUDIO_BETA_ROADMAP.md` for unsupported Beta features.
- Maps: Mapbox/GPS implementation exists; verify iOS location permission, token, route and lifecycle on an iPhone.
- Sara: shared screens for chat, browser, image/video analysis, tasks and credentials. Sara Vault browser login is staging-only and read-only; final submit remains HTTP 423.
- Notifications: FCM/local integration exists; APNs entitlement, Firebase APNs key, token registration and physical-device delivery remain to be verified.
- Documents/Music/Downloads/Settings: local partial modules shared by Flutter; cloud sync, full format preview, background execution and global preference wiring are not complete.

### Build workflows

- GitLab Flutter CI regenerates the iOS scaffold and performs Dart analysis/tests. The ordinary iOS validation build is unsigned and does not prove App Store signing.
- Codemagic `sara-ios-cloud-build` is defined to build a signed staging IPA and simulator app. It requires the `OmniStudio Codemagic iOS` App Store Connect integration, Apple distribution certificate/profile for `com.omnistudio.omnistudioFlutterPrototype`, and protected `MAPBOX_ACCESS_TOKEN`. No successful Codemagic run or IPA artifact has been verified in this work session.
- Codemagic `sara-ios-testflight-release` is a separate manual submission workflow. Do not run it as routine staging validation; TestFlight submission requires explicit release approval.

### Required iOS acceptance

1. Run the signed staging workflow and retain its IPA build log/artifact.
2. Verify the IPA signature, embedded provisioning profile, team identifier, bundle ID and entitlements.
3. Install on a registered physical iPhone and test sign-in, camera permission/face tracking, media picker, audio, file access, location/maps, push token/APNs delivery and Sara staging endpoints.
4. Verify background/foreground and permission-denied behavior.
5. Keep App Store submission disabled until the user explicitly approves a release.

Never commit Apple certificates, provisioning profiles, App Store Connect private keys, APNs keys or signing passwords.


## iOS-specific behavior added

- Local Documents, Music and Downloads share selected sandbox files through the iOS system share sheet. This hands files to compatible installed apps; it does not imply an in-app PDF/Office viewer or cloud sync.
- Music supports device-local playlists. Playlist membership is stored in app preferences and is not cloud-synced or account-portable.
- The native MediaPipe/AVFoundation camera pauses when the app enters the background and resumes only if the camera had been explicitly started and the app returns to the foreground. Explicit stop/dispose cancels automatic resume.
- These additions require an iOS/macOS build and physical-device checks. They do not prove APNs delivery, background URLSession downloads, server-backed chat/social parity, or App Store signing.
