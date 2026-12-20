"""Replace the removed JCenter Gradle DSL call in the pinned video_thumbnail plugin."""
from pathlib import Path
import os
import re

PACKAGE_VERSION = "0.5.6"


def configure_video_thumbnail(pub_cache: Path) -> Path | None:
    """Use Maven Central for video_thumbnail 0.5.6's Android plugin repository."""
    gradle_file = (
        pub_cache
        / "hosted"
        / "pub.dev"
        / f"video_thumbnail-{PACKAGE_VERSION}"
        / "android"
        / "build.gradle"
    )
    if not gradle_file.is_file():
        raise FileNotFoundError(
            f"Could not find video_thumbnail {PACKAGE_VERSION} Android Gradle file in PUB_CACHE"
        )

    source = gradle_file.read_text(encoding="utf-8")
    jcenter_line = re.compile(r"(?m)^([ \\t]*)jcenter\\(\\)[ \\t]*$")
    updated, count = jcenter_line.subn(r"\\1mavenCentral()", source)
    if count:
        gradle_file.write_text(updated, encoding="utf-8")
        return gradle_file
    if re.search(r"(?m)^[ \\t]*mavenCentral\\(\\)[ \\t]*$", source):
        return None
    raise RuntimeError(
        f"Unexpected video_thumbnail repository configuration in {gradle_file}"
    )


if __name__ == "__main__":
    updated = configure_video_thumbnail(Path(os.environ.get("PUB_CACHE", ".pub-cache")))
    if updated:
        print(f"video_thumbnail {PACKAGE_VERSION}: replaced jcenter() with mavenCentral().")
    else:
        print(f"video_thumbnail {PACKAGE_VERSION}: mavenCentral() already configured.")
