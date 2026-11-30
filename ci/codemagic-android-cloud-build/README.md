# OmniStudio Android Staging Cloud Build

The repository-root `codemagic.yaml` now includes the workflow:

- Workflow ID: `omnistudio-android-staging-signed`
- Build machine: `mac_mini_m2`
- Flutter: `3.29.3`
- Output: signed staging APK at `build/app/outputs/flutter-apk/app-release.apk`
- Staging API: `https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev`
- Trigger branch: `ci/codemagic-android-staging-build-2026-11-30`

## Required Codemagic setup

Create a Codemagic environment variable group named exactly `android-signing`. Add these variables to that group and mark every secret value as secure:

- `PRODUCTION_KEYSTORE_B64`
- `PRODUCTION_KEYSTORE_PASSWORD`
- `PRODUCTION_KEY_ALIAS` (optional if the alias can be detected)
- `PRODUCTION_KEY_PASSWORD` (optional; defaults to the keystore password)
- `MAPBOX_ACCESS_TOKEN`

Use the same Android signing keystore currently used by the protected GitLab staging build. The signing script writes the decoded keystore to a temporary file, removes it on exit, and does not print secret values.

## Run

1. Add or confirm the GitLab repository `Gemesfornite12/OmniStudio-Flutter-Prototype` in Codemagic.
2. Confirm Codemagic can read the branch `ci/codemagic-android-staging-build-2026-11-30`.
3. Create the secure `android-signing` variable group above.
4. Select workflow `omnistudio-android-staging-signed` and start a build, or push a commit to the trigger branch.
5. Download the APK from build artifacts only after Codemagic reports success.

## Cost and limits

Codemagic's individual Free plan currently includes 500 Mac mini M2 build minutes per month, one concurrent build, and a 120-minute build duration limit. Confirm the current account allowance in Codemagic before starting a build. This workflow does not use Northflank compute or its paid persistent volume.

This commit only adds the workflow and its instructions. It does not deploy the app, upload an APK, or change the existing iOS workflows.
