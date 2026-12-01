#!/usr/bin/env python3
"""Add the ProGuard rules file to the generated Android release build type."""
from pathlib import Path
import re

candidates = [
    Path("android/app/build.gradle.kts"),
    Path("android/app/build.gradle"),
]
gradle = next((path for path in candidates if path.exists()), None)
if gradle is None:
    raise SystemExit("Generated Android app Gradle file was not found")

content = gradle.read_text(encoding="utf-8")
if "proguard-rules.pro" not in content:
    build_types = re.search(r"(?m)^([ \\t]*)buildTypes\\s*\\{", content)
    if not build_types:
        raise SystemExit("Could not find Android buildTypes block")

    release = re.search(
        r"(?m)^([ \\t]*)release\\s*\\{",
        content[build_types.end():],
    )
    if not release:
        raise SystemExit("Could not find Android release build type")

    brace = build_types.end() + release.end() - 1
    if gradle.suffix == ".kts":
        line = (
            '\\n            proguardFiles(getDefaultProguardFile('
            '"proguard-android-optimize.txt"), "proguard-rules.pro")'
        )
    else:
        line = (
            '\\n            proguardFiles getDefaultProguardFile('
            '"proguard-android-optimize.txt"), "proguard-rules.pro"'
        )

    content = content[:brace + 1] + line + content[brace + 1:]
    gradle.write_text(content, encoding="utf-8")

print(f"ProGuard rules configured in {gradle}.")
