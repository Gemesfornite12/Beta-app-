#!/usr/bin/env bash
# Upload Codemagic console and Xcode logs to GitLab Generic Package Registry.
# Configure GITLAB_LOG_UPLOAD_USER and GITLAB_LOG_UPLOAD_TOKEN as Secret
# environment variables in Codemagic. Use a deploy token with write_package_registry.
set +e
build_id="${CM_BUILD_ID:-unknown-build}"
archive="$CM_BUILD_DIR/codemagic-logs-${build_id}.tar.gz"
log_file="$CM_BUILD_DIR/codemagic-full-build.log"
mkdir -p "$CM_BUILD_DIR"
touch "$log_file"

# Redact secret environment values before archiving or uploading logs.
python3 - "$log_file" <<'PY'
import os, re, sys
from pathlib import Path
p = Path(sys.argv[1])
text = p.read_text(errors="replace")
secrets = []
for key, value in os.environ.items():
    if re.search(r"(TOKEN|SECRET|PASSWORD|PRIVATE_KEY|API_KEY)", key, re.I) and value and len(value) >= 6:
        secrets.append(value)
for value in sorted(set(secrets), key=len, reverse=True):
    text = text.replace(value, "[REDACTED]")
p.write_text(text)
PY

mkdir -p "$CM_BUILD_DIR/codemagic-log-bundle"
cp "$log_file" "$CM_BUILD_DIR/codemagic-log-bundle/" 2>/dev/null || true
if [ -d /tmp/xcodebuild_logs ]; then
  cp -R /tmp/xcodebuild_logs "$CM_BUILD_DIR/codemagic-log-bundle/" 2>/dev/null || true
fi
tar -czf "$archive" -C "$CM_BUILD_DIR" codemagic-log-bundle 2>/dev/null
if [ ! -s "$archive" ]; then
  echo "Could not create Codemagic log archive."
  exit 0
fi

if [ -z "${GITLAB_LOG_UPLOAD_USER:-}" ] || [ -z "${GITLAB_LOG_UPLOAD_TOKEN:-}" ]; then
  echo "GitLab log upload is not configured. Add secret Codemagic variables GITLAB_LOG_UPLOAD_USER and GITLAB_LOG_UPLOAD_TOKEN (deploy token with write_package_registry)."
  echo "Codemagic log archive remains available as a build artifact."
  exit 0
fi

filename="codemagic-logs-${build_id}.tar.gz"
url="https://gitlab.com/api/v4/projects/88716526/packages/generic/codemagic-logs/${build_id}/${filename}"
curl --fail --silent --show-error --retry 2 --user "$GITLAB_LOG_UPLOAD_USER:$GITLAB_LOG_UPLOAD_TOKEN" --upload-file "$archive" "$url"
status=$?
if [ "$status" -eq 0 ]; then
  echo "Codemagic logs uploaded to GitLab Generic Package Registry: codemagic-logs/${build_id}/${filename}"
else
  echo "GitLab log upload failed (curl exit $status); Codemagic artifacts are retained."
fi
exit 0
