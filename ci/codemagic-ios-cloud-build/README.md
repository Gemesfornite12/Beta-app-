# Sara iOS Cloud Build

Codemagic configuration lives at the repository root in `codemagic.yaml`. The Staging workflow ID is `sara-ios-cloud-build`.

## Staging validation workflow

1. Add the GitLab repository `Gemesfornite12/OmniStudio-Flutter-Prototype` to Codemagic.
2. Select branch `ci/codemagic-ios-cloud-build-staging-2026-11-13` and use **Check for configuration file**.
3. Confirm Codemagic detects `codemagic.yaml` and the `sara-ios-cloud-build` workflow.
4. Run the workflow. It generates the same canonical iOS scaffold as GitLab CI, validates the pinned MediaPipe model, runs `flutter analyze` and `flutter test`, then builds unsigned iOS device and simulator apps against Sara Staging.
5. Download the `.app` artifacts and Xcode logs from the build.

This validation workflow intentionally does not sign or publish an IPA. An unsigned `.app` is a build-validation artifact, not an installable TestFlight package.

## Optional TestFlight workflow

The manual `sara-ios-testflight-release` workflow builds and submits a signed IPA to TestFlight. Before running it:

- Configure a Codemagic App Store Connect integration named exactly `Codemagic`.
- Ensure the Apple Developer team has an active App Store distribution certificate and provisioning profile for bundle ID `com.omnistudio.omnistudioF`; the workflow asks Codemagic to fetch/create the App Store profile.
- Create the app record in App Store Connect for that bundle ID.
- Confirm the App Store Connect API key has App Manager permission.
- Review the Staging API target in `SARA_API_BASE_URL` before any distribution.

The TestFlight workflow has no automatic branch trigger. It must be started manually after the Apple integration and signing setup are complete. It submits to TestFlight only and does not release to the public App Store.

## Security and environment

- Both workflows target the Sara Staging Worker: `https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev`.
- No service-role keys, Worker access tokens, signing certificates, or private keys are committed to this repository.
- Firebase files in `config/firebase` are public client configuration; do not put server credentials there.
- Production API defaults in the app are unchanged; the Staging URL is passed only to these cloud build commands.
