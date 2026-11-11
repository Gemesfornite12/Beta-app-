#!/usr/bin/env bash
# Safely verify the Android upload keystore stored in GitLab CI variables.
# Prints only validation status and certificate aliases; never prints secret values.
set -euo pipefail
set +x
umask 077

: "${PRODUCTION_KEYSTORE_B64:?Missing protected variable PRODUCTION_KEYSTORE_B64}"
: "${PRODUCTION_KEYSTORE_PASSWORD:?Missing protected variable PRODUCTION_KEYSTORE_PASSWORD}"

WORK_DIR="${CI_PROJECT_DIR:-$(pwd)}"
KEYSTORE_PATH="$WORK_DIR/.ci-keystore-verify-$$.jks"
OUTPUT_PATH="$WORK_DIR/.ci-keystore-verify-$$.txt"
trap 'rm -f "$KEYSTORE_PATH" "$OUTPUT_PATH"' EXIT

if ! printf '%s' "$PRODUCTION_KEYSTORE_B64" | base64 --decode > "$KEYSTORE_PATH" 2>/dev/null; then
  echo "FAIL: PRODUCTION_KEYSTORE_B64 is not valid Base64."
  exit 1
fi

if [ ! -s "$KEYSTORE_PATH" ]; then
  echo "FAIL: decoded keystore is empty."
  exit 1
fi

if ! keytool -list -keystore "$KEYSTORE_PATH" \
  -storepass:env PRODUCTION_KEYSTORE_PASSWORD \
  > "$OUTPUT_PATH" 2>/dev/null; then
  echo "FAIL: keystore could not be opened. Check the Base64 value, keystore format, and password."
  exit 1
fi

echo "PASS: keystore decoded and opened successfully."
echo "Aliases found:"
sed -n 's/^\([^,]*\),.*$/  - \1/p' "$OUTPUT_PATH"

if [ -n "${PRODUCTION_KEY_ALIAS:-}" ]; then
  if keytool -list -keystore "$KEYSTORE_PATH" \
    -storepass:env PRODUCTION_KEYSTORE_PASSWORD \
    -alias "$PRODUCTION_KEY_ALIAS" >/dev/null 2>&1; then
    echo "PASS: PRODUCTION_KEY_ALIAS exists in this keystore."
  else
    echo "FAIL: PRODUCTION_KEY_ALIAS does not exist in this keystore."
    exit 1
  fi
else
  echo "INFO: PRODUCTION_KEY_ALIAS is not set; inspect the aliases listed above."
fi
