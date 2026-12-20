"""Raise Mapbox's Android library compileSdk for current AndroidX dependencies."""
from pathlib import Path
import os
import re

COMPILE_SDK = 36


def configure_mapbox_compile_sdk(pub_cache: Path) -> list[Path]:
    candidates = sorted((pub_cache / "hosted" / "pub.dev").glob("mapbox_maps_flutter-*/android/build.gradle"))
    if not candidates:
        raise FileNotFoundError("Could not find mapbox_maps_flutter Android Gradle file in PUB_CACHE")

    changed: list[Path] = []
    exact = re.compile(r"(?m)^(\s*)compileSdk(?:Version)?\s+33\s*$")
    already_configured = re.compile(rf"(?m)^\s*compileSdk(?:Version)?\s+{COMPILE_SDK}\s*$")
    for gradle_file in candidates:
        source = gradle_file.read_text(encoding="utf-8")
        updated, count = exact.subn(rf"\g<1>compileSdk {COMPILE_SDK}", source)
        if count:
            gradle_file.write_text(updated, encoding="utf-8")
            changed.append(gradle_file)
        elif not already_configured.search(source):
            raise RuntimeError(f"Unexpected Mapbox compileSdk declaration in {gradle_file}")
    return changed


if __name__ == "__main__":
    updated = configure_mapbox_compile_sdk(Path(os.environ.get("PUB_CACHE", ".pub-cache")))
    print(f"Mapbox compileSdk configured to {COMPILE_SDK} ({len(updated)} file(s) updated).")
