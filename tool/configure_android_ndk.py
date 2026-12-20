"""Pin native Flutter plugin NDK requests to the NDK installed by CI."""
from pathlib import Path
import os
import re

NDK_VERSION = "26.1.10909125"


def configure_jni_ndk(pub_cache: Path) -> list[Path]:
    """Pin package:jni's Android library to the project's known NDK version."""
    candidates = sorted((pub_cache / "hosted" / "pub.dev").glob("jni-*/android/build.gradle"))
    if not candidates:
        raise FileNotFoundError("Could not find package:jni Android Gradle file in PUB_CACHE")

    changed: list[Path] = []
    pattern = re.compile(r"(?m)^(\\s*)ndkVersion\\s*=\\s*flutter\\.ndkVersion\\s*$")
    for gradle_file in candidates:
        source = gradle_file.read_text(encoding="utf-8")
        updated, count = pattern.subn(rf'\\1ndkVersion = "{NDK_VERSION}"', source)
        if count:
            gradle_file.write_text(updated, encoding="utf-8")
            changed.append(gradle_file)
        elif f'ndkVersion = "{NDK_VERSION}"' not in source:
            raise RuntimeError(f"Unexpected package:jni NDK declaration in {gradle_file}")
    return changed


if __name__ == "__main__":
    updated = configure_jni_ndk(Path(os.environ.get("PUB_CACHE", ".pub-cache")))
    print(f"package:jni NDK configured to {NDK_VERSION} ({len(updated)} file(s) updated).")
