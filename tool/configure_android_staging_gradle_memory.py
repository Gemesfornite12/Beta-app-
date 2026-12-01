#!/usr/bin/env python3
"""Constrain generated Gradle settings for the 512 MiB staging runner."""
from pathlib import Path

path = Path("android/gradle.properties")
if not path.is_file():
    raise SystemExit(f"Generated Gradle properties file not found: {path}")

lines = path.read_text(encoding="utf-8").splitlines()
settings = {
    "org.gradle.jvmargs": "-Xmx192m -XX:MaxMetaspaceSize=96m -XX:ReservedCodeCacheSize=32m -Dfile.encoding=UTF-8",
    "org.gradle.workers.max": "1",
    "org.gradle.parallel": "false",
    "org.gradle.daemon": "false",
    "kotlin.compiler.execution.strategy": "in-process",
}
seen = set()
updated = []
for line in lines:
    key = line.split("=", 1)[0].strip() if "=" in line and not line.lstrip().startswith("#") else None
    if key in settings:
        if key not in seen:
            updated.append(f"{key}={settings[key]}")
            seen.add(key)
    else:
        updated.append(line)
for key, value in settings.items():
    if key not in seen:
        updated.append(f"{key}={value}")
path.write_text("\n".join(updated) + "\n", encoding="utf-8")
print("Gradle memory and single-worker limits configured.")
