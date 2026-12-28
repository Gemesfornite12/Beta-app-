""""Install automatic Android constrained-satellite support into generated Flutter scaffolds."""
from pathlib import Path
import re

PERMISSIONS = (
    '    <uses-permission android:name="android.permission.INTERNET" />',
    '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />',
    '    <uses-permission android:name="android.permission.CHANGE_NETWORK_STATE" />',
)
SATELLITE_METADATA_NAME = "android.telephony.PROPERTY_SATELLITE_DATA_OPTIMIZED"


def configure_satellite_android(
    scaffold_android: Path, repository_root: Path, package_name: str
) -> None:
    """Opt the app into constrained satellite networks and install its auto monitor."""
    if not package_name or not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*(?:\\.[A-Za-z][A-Za-z0-9_]*)+", package_name):
        raise RuntimeError("A valid Android application package name is required")

    manifest_path = scaffold_android / "app/src/main/AndroidManifest.xml"
    manifest = manifest_path.read_text(encoding="utf-8")
    for permission in PERMISSIONS:
        if permission not in manifest:
            manifest = manifest.replace("<application", permission + "\\n    <application", 1)
    if any(permission not in manifest for permission in PERMISSIONS):
        raise RuntimeError("Generated Android manifest is missing satellite network permissions")

    metadata = (
        f'        <meta-data android:name="{SATELLITE_METADATA_NAME}" '
        f'android:value="{package_name}" />'
    )
    if SATELLITE_METADATA_NAME not in manifest:
        application_tag = re.search(r"<application\\b[^>]*>", manifest)
        if application_tag is None:
            raise RuntimeError("Generated Android manifest has no application element")
        manifest = (
            manifest[:application_tag.end()]
            + "\\n"
            + metadata
            + manifest[application_tag.end():]
        )
    if f'android:name="{SATELLITE_METADATA_NAME}" android:value="{package_name}"' not in manifest:
        raise RuntimeError("Satellite optimization metadata does not match the Android application ID")
    manifest_path.write_text(manifest, encoding="utf-8")

    activities = list((scaffold_android / "app/src/main").rglob("MainActivity.kt"))
    if len(activities) != 1:
        raise RuntimeError(f"Expected exactly one generated MainActivity.kt, found {len(activities)}")
    # Keep the template outside android/: CI regenerates and replaces that directory
    # before running tests, so a template stored there disappears during the job.
    template_path = repository_root / "tool/templates/android/MainActivity.kt"
    template = template_path.read_text(encoding="utf-8")
    package_match = re.search(r"(?m)^package\\s+[^\\s]+", activities[0].read_text(encoding="utf-8"))
    if not package_match:
        raise RuntimeError("Generated MainActivity.kt has no package declaration")
    template = re.sub(r"(?m)^package\\s+[^\\s]+", package_match.group(0), template, count=1)
    activities[0].write_text(template, encoding="utf-8")
