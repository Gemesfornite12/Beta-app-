#!/usr/bin/env bash
set -euo pipefail
set +x

# Staging APK reuses the existing Production keystore variables.
# This signs the Staging build with the Production certificate; it does not
# change the Staging API endpoint or deploy anything to Production.
: "${PRODUCTION_KEYSTORE_B64:?Missing protected variable PRODUCTION_KEYSTORE_B64}"
: "${PRODUCTION_KEYSTORE_PASSWORD:?Missing protected variable PRODUCTION_KEYSTORE_PASSWORD}"

KEYSTORE_PATH="${CI_PROJECT_DIR}/.ci-staging-upload.keystore"
export STAGING_KEYSTORE_PATH="$KEYSTORE_PATH"
trap 'rm -f "$KEYSTORE_PATH"' EXIT

printf '%s' "$PRODUCTION_KEYSTORE_B64" | base64 --decode > "$KEYSTORE_PATH"
chmod 600 "$KEYSTORE_PATH"
test -s "$KEYSTORE_PATH"

if [ -z "${PRODUCTION_KEY_ALIAS:-}" ]; then
  export PRODUCTION_KEY_ALIAS="$(
    keytool -list -v -keystore "$KEYSTORE_PATH" \
      -storepass:env PRODUCTION_KEYSTORE_PASSWORD 2>/dev/null |
      sed -n 's/^Alias name: //p' | head -n 1
  )"
fi
: "${PRODUCTION_KEY_ALIAS:?Could not determine keystore alias; set PRODUCTION_KEY_ALIAS in GitLab CI/CD Variables}"

export STAGING_KEYSTORE_PASSWORD="$PRODUCTION_KEYSTORE_PASSWORD"
export STAGING_KEY_ALIAS="$PRODUCTION_KEY_ALIAS"
export STAGING_KEY_PASSWORD="${PRODUCTION_KEY_PASSWORD:-$PRODUCTION_KEYSTORE_PASSWORD}"

python3 - <<'PY'
from pathlib import Path
import re

candidates = [Path("android/app/build.gradle.kts"), Path("android/app/build.gradle")]
gradle = next((p for p in candidates if p.exists()), None)
if gradle is None:
    raise SystemExit("Generated Android app Gradle file was not found")

text = gradle.read_text(encoding="utf-8")
kotlin = gradle.suffix == ".kts"

if kotlin:
    signing = """    signingConfigs {
        create("release") {
            storeFile = file(System.getenv("STAGING_KEYSTORE_PATH"))
            storePassword = System.getenv("STAGING_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("STAGING_KEY_ALIAS")
            keyPassword = System.getenv("STAGING_KEY_PASSWORD")
        }
    }

"""
    release_line = '            signingConfig = signingConfigs.getByName("release")\\n'
else:
    signing = """    signingConfigs {
        release {
            storeFile file(System.getenv("STAGING_KEYSTORE_PATH"))
            storePassword System.getenv("STAGING_KEYSTORE_PASSWORD")
            keyAlias System.getenv("STAGING_KEY_ALIAS")
            keyPassword System.getenv("STAGING_KEY_PASSWORD")
        }
    }

"""
    release_line = "            signingConfig signingConfigs.release\\n"

if "signingConfigs" in text and "STAGING_KEYSTORE_PATH" in text:
    raise SystemExit("Staging signing configuration is already present; refusing duplicate insertion")

match = re.search(r"(?m)^([ \\t]*)buildTypes\\s*\\{", text)
if not match:
    raise SystemExit("Could not locate Android buildTypes block")
text = text[:match.start()] + signing + text[match.start():]

build_types = re.search(r"(?m)^([ \\t]*)buildTypes\\s*\\{", text)
if not build_types:
    raise SystemExit("Could not locate Android buildTypes block after signing setup")
match = re.search(r"(?m)^([ \\t]*)release\\s*\\{", text[build_types.end():])
if not match:
    raise SystemExit("Could not locate release build type")
release_start = build_types.end() + match.start()
brace = text.find("{", release_start)
depth = 0
end = None
for index in range(brace, len(text)):
    if text[index] == "{":
        depth += 1
    elif text[index] == "}":
        depth -= 1
        if depth == 0:
            end = index
            break
if end is None:
    raise SystemExit("Could not parse release build type block")

block = text[brace + 1:end]
if "signingConfig" not in block:
    text = text[:brace + 1] + "\\n" + release_line + text[brace + 1:]

gradle.write_text(text, encoding="utf-8")
print("Android Staging signing configured using existing protected variables (secret values were not printed).")
PY

keytool -list -keystore "$KEYSTORE_PATH" -storepass:env STAGING_KEYSTORE_PASSWORD >/dev/null 2>&1
