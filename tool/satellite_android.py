"""Install the optional Android satellite-network bridge into generated Flutter scaffolds."""
from pathlib import Path
import re


PERMISSIONS = (
    '    <uses-permission android:name="android.permission.INTERNET" />',
    '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />',
    '    <uses-permission android:name="android.permission.CHANGE_NETWORK_STATE" />',
)


def configure_satellite_android(scaffold_android: Path, repository_root: Path) -> None:
    """Preserve network permissions and install the maintained MainActivity template."""
    manifest_path = scaffold_android / "app/src/main/AndroidManifest.xml"
    manifest = manifest_path.read_text(encoding="utf-8")
    for permission in PERMISSIONS:
        if permission not in manifest:
            manifest = manifest.replace("<application", permission + "\\n    <application", 1)
    if any(permission not in manifest for permission in PERMISSIONS):
        raise RuntimeError("Generated Android manifest is missing satellite network permissions")
    manifest_path.write_text(manifest, encoding="utf-8")

    activities = list((scaffold_android / "app/src/main").rglob("MainActivity.kt"))
    if len(activities) != 1:
        raise RuntimeError(f"Expected exactly one generated MainActivity.kt, found {len(activities)}")
    template_path = repository_root / "android/MainActivity.kt"
    template = template_path.read_text(encoding="utf-8")
    package_match = re.search(r"(?m)^package\\s+[^\\s]+", activities[0].read_text(encoding="utf-8"))
    if not package_match:
        raise RuntimeError("Generated MainActivity.kt has no package declaration")
    template = re.sub(r"(?m)^package\\s+[^\\s]+", package_match.group(0), template, count=1)
    activities[0].write_text(template, encoding="utf-8")
