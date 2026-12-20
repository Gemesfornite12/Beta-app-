"""Raise outdated Android library compileSdk declarations in Flutter plugins."""
from pathlib import Path
import os
import re

COMPILE_SDK = 36


def configure_plugin_compile_sdks(pub_cache: Path) -> list[Path]:
    """Update package Android Gradle files from API 33 to 36, idempotently."""
    candidates = sorted(
        path
        for pattern in ("*/android/build.gradle", "*/android/build.gradle.kts")
        for path in (pub_cache / "hosted" / "pub.dev").glob(pattern)
    )
    if not candidates:
        raise FileNotFoundError("Could not find Flutter plugin Android Gradle files in PUB_CACHE")

    changed: list[Path] = []
    outdated = re.compile(r"(?m)^(\s*)compileSdk(Version)?(\s*=\s*|\s+)33\s*$")
    current = re.compile(rf"(?m)^\s*compileSdk(?:Version)?(?:\s*=\s*|\s+){COMPILE_SDK}\s*$")
    for gradle_file in candidates:
        source = gradle_file.read_text(encoding="utf-8")
        updated, count = outdated.subn(
            lambda match: f"{match.group(1)}compileSdk{match.group(2) or ''}{match.group(3)}{COMPILE_SDK}",
            source,
        )
        if count:
            gradle_file.write_text(updated, encoding="utf-8")
            changed.append(gradle_file)
        elif not current.search(source):
            # Ignore plugins already using a newer SDK, but fail if an actual
            # compileSdk declaration is too old or has an unexpected shape.
            declarations = re.findall(r"(?m)^\s*compileSdk(?:Version)?\b.*$", source)
            if declarations:
                values = []
                for declaration in declarations:
                    match = re.search(r"(\d+)\s*$", declaration)
                    if match:
                        values.append(int(match.group(1)))
                if values and min(values) >= COMPILE_SDK:
                    continue
                raise RuntimeError(f"Unexpected or outdated compileSdk declaration in {gradle_file}: {declarations}")
    return changed


if __name__ == "__main__":
    updated = configure_plugin_compile_sdks(Path(os.environ.get("PUB_CACHE", ".pub-cache")))
    names = ", ".join(path.parent.parent.name for path in updated) or "none"
    print(f"Flutter plugin compileSdk configured to {COMPILE_SDK} ({len(updated)} file(s): {names}).")
