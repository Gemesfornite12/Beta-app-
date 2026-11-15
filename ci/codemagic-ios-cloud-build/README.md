# Sara iOS Cloud Build

The Codemagic workflows are defined in the repository-root `codemagic.yaml`.

- Staging build workflow: `sara-ios-cloud-build`
- Manual TestFlight workflow: `sara-ios-testflight-release`
- Codemagic App Store Connect integration name used by both workflows: `OmniStudio Codemagic iOS`
- iOS bundle identifier: `com.omnistudio.omnistudioFlutterPrototype`
- Staging API: `https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev`

## Staging signed build

The `sara-ios-cloud-build` workflow is a **signed iOS build**, not an unsigned validation build.

1. Add the GitLab repository `Gemesfornite12/OmniStudio-Flutter-Prototype` to Codemagic.
2. Select branch `ci/codemagic-ios-cloud-build-staging-2026-11-13` and use **Check for configuration file**.
3. Confirm Codemagic detects the root `codemagic.yaml` and the `sara-ios-cloud-build` workflow.
4. Configure the App Store Connect integration with the exact name `OmniStudio Codemagic iOS`.
5. Ensure the Apple Developer account can provide App Store distribution signing for bundle ID `com.omnistudio.omnistudioFlutterPrototype`. The workflow fetches or creates the App Store provisioning profile and installs the signing certificate/profile.
6. Configure `MAPBOX_ACCESS_TOKEN` as a protected Codemagic environment variable. Do not commit its value to the repository.
7. Run `sara-ios-cloud-build`. It runs on pushes to `ci/codemagic-ios-cloud-build-staging-2026-11-13`; pushes to `main` are excluded.
8. Download the generated IPA, iOS Simulator app, and available Xcode logs from the build artifacts.

The workflow uses Flutter 3.24.0 and the latest Xcode configured by Codemagic. It generates the canonical iOS/Android platform projects, downloads and verifies the pinned MediaPipe model, installs Flutter dependencies, runs `flutter analyze` and `flutter test`, configures Apple signing, builds a release IPA, and builds a debug iOS Simulator app.

The staging workflow builds and signs the IPA but does **not** submit it to TestFlight or release it to the public App Store.

## Manual TestFlight workflow

The separate `sara-ios-testflight-release` workflow is intended for a manually started TestFlight submission.

Before running it:

- Confirm the `OmniStudio Codemagic iOS` App Store Connect integration is configured and authorized.
- Ensure App Store distribution signing is available for `com.omnistudio.omnistudioFlutterPrototype`.
- Create the matching app record in App Store Connect.
- Configure `MAPBOX_ACCESS_TOKEN` as a protected Codemagic environment variable.
- Review the staging API target in `SARA_API_BASE_URL`.

This workflow builds a signed IPA and submits it to TestFlight. It has no automatic branch trigger and is configured not to submit to the public App Store.

## Staging and security notes

- Both workflows target the Sara Staging Worker through `SARA_API_BASE_URL`.
- The staging API URL is supplied by the Codemagic workflow; this does not change the app's production API defaults.
- Do not commit Worker access tokens, Supabase service-role keys, signing certificates, private keys, or the Mapbox token.
- Firebase files in `config/firebase` are public client configuration; do not place server credentials there.
- A successful GitLab Android/Flutter pipeline does not prove that the Codemagic iOS build succeeded. Confirm the actual result in Codemagic build history and inspect its artifacts/logs.
