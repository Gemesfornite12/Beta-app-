#!/usr/bin/env bash
# Safely inspect the restored Android upload keystore without exposing secrets.
set -euo pipefail
set +x
umask 077

: "${PRODUCTION_KEYSTORE_B64:?Missing protected variable PRODUCTION_KEYSTORE_B64}"
: "${PRODUCTION_KEYSTORE_PASSWORD:?Missing protected variable PRODUCTION_KEYSTORE_PASSWORD}"

WORK_DIR="${CI_PROJECT_DIR:-$(pwd)}"
KEYSTORE_PATH="$WORK_DIR/.ci-keystore-verify-$$.bin"
OUTPUT_PATH="$WORK_DIR/.ci-keystore-verify-$$.txt"
ERROR_PATH="$WORK_DIR/.ci-keystore-verify-$$.err"
trap 'rm -f "$KEYSTORE_PATH" "$OUTPUT_PATH" "$ERROR_PATH"' EXIT

if ! printf '%s' "$PRODUCTION_KEYSTORE_B64" | base64 --decode > "$KEYSTORE_PATH" 2>/dev/null; then
  echo "FAIL: PRODUCTION_KEYSTORE_B64 is not valid Base64."
  exit 1
fi
if [ ! -s "$KEYSTORE_PATH" ]; then
  echo "FAIL: decoded keystore is empty."
  exit 1
fi

echo "PASS: Base64 decoded; file is non-empty."
echo "Decoded file size: $(wc -c < "$KEYSTORE_PATH" | tr -d ' ') bytes."
MAGIC="$(od -An -tx1 -N4 "$KEYSTORE_PATH" | tr -d ' \n')"
case "$MAGIC" in
  feedfeed*) echo "File signature: Java JKS." ;;
  3082*|3081*|3000*) echo "File signature: ASN.1/DER container (possibly PKCS12)." ;;
  *) echo "File signature: unrecognized; not a standard JKS header." ;;
esac

STORE_TYPE=""
for candidate in JKS PKCS12; do
  if keytool -list -storetype "$candidate" -keystore "$KEYSTORE_PATH" \
      -storepass:env PRODUCTION_KEYSTORE_PASSWORD > "$OUTPUT_PATH" 2> "$ERROR_PATH"; then
    STORE_TYPE="$candidate"
    break
  fi
done

if [ -z "$STORE_TYPE" ]; then
  echo "FAIL: Java could not open the decoded file as JKS or PKCS12 with the configured password."
  echo "This does not prove the original key is lost. The file may be truncated/wrong, use another keystore format, or the password may differ."
  exit 1
fi

echo "PASS: keystore opened as $STORE_TYPE."
echo "Aliases found:"
sed -n 's/^\([^,]*\),.*$/  - \1/p' "$OUTPUT_PATH"

if [ -n "${PRODUCTION_KEY_ALIAS:-}" ]; then
  if keytool -list -storetype "$STORE_TYPE" -keystore "$KEYSTORE_PATH" \
      -storepass:env PRODUCTION_KEYSTORE_PASSWORD -alias "$PRODUCTION_KEY_ALIAS" >/dev/null 2>&1; then
    echo "PASS: configured alias exists."
    echo "Certificate fingerprints for Firebase (public certificate only):"
    keytool -list -v -storetype "$STORE_TYPE" -keystore "$KEYSTORE_PATH" \
      -storepass:env PRODUCTION_KEYSTORE_PASSWORD -alias "$PRODUCTION_KEY_ALIAS" 2>/dev/null \
      | sed -n '/SHA1:/p; /SHA256:/p'
  else
    echo "FAIL: configured alias is not present; the keystore itself opened successfully."
    exit 1
  fi
else
  echo "INFO: alias variable is not set; use one of the aliases listed above."
fi
