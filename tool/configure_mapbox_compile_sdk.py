"""Raise outdated Android compileSdk declarations in Flutter plugin modules."""
from pathlib import Path
import os
import re

COMPILE_SDK = 36


def configure_plugin_compile_sdks(pub_cache: Path) -> list[Path]:
    """Update Flutter plugin Android Gradle files to API 36, idempotently."""
    candidates = sorted(
        path
        for pattern in ("*/android/build.gradle", "*/android/build.gradle.kts")
        for path in (pub_cache / "hosted" / "pub.dev").glob(pattern)
    )
    if not candidates:
        raise FileNotFoundError("Could not find Flutter plugin Android Gradle files in PUB_CACHE")

    changed: list[Path] = []
    declaration = re.compile(r"(?m)^(\s*)compileSdk(Version)?(\s*=\s*|\s+)([^\n#]+?)\s*$")
    for gradle_file in candidates:
        source = gradle_file.read_text(encoding="utf-8")
        matches = list(declaration.finditer(source))
        outdated_spans: list[tuple[int, int, str]] = []
        for match in matches:
            value = match.group(4).strip()
            if value == str(COMPILE_SDK):
                continue
            if value.isdigit() and int(value) > COMPILE_SDK:
                continue
            if value.isdigit() and int(value) < COMPILE_SDK:
                replacement = str(COMPILE_SDK)
            elif value in {"flutterCompileSdkVersion", "flutter.compileSdkVersion"}:
                replacement = str(COMPILE_SDK)
            else:
                raise RuntimeError(f"Unexpected compileSdk declaration in {gradle_file}: {value}")
            outdated_spans.append((match.start(4), match.end(4), replacement))

        if outdated_spans:
            updated = source
            for start, end, replacement in reversed(outdated_spans):
                updated = updated[:start] + replacement + updated[end:]
            gradle_file.write_text(updated, encoding="utf-8")
            changed.append(gradle_file)
    return changed


if __name__ == "__main__":
    updated = configure_plugin_compile_sdks(Path(os.environ.get("PUB_CACHE", ".pub-cache")))
    names = ", ".join(path.parent.parent.name for path in updated) or "none"
    print(f"Flutter plugin compileSdk configured to {COMPILE_SDK} ({len(updated)} file(s): {names}).")
