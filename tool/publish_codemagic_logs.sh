#!/usr/bin/env bash
# Upload sanitized Codemagic console and Xcode logs to GitLab Generic Package Registry.
# Configure GITLAB_LOG_UPLOAD_USER and GITLAB_LOG_UPLOAD_TOKEN as Secret
# environment variables in Codemagic. Use a deploy token with write_package_registry.
set +e
build_id="${CM_BUILD_ID:-unknown-build}"
build_dir="${CM_BUILD_DIR:-$PWD}"
archive="$build_dir/codemagic-logs-${build_id}.tar.gz"
log_file="$build_dir/codemagic-full-build.log"
mkdir -p "$build_dir"
touch "$log_file"

# Sanitize both log sources in place before copying or archiving. This also
# protects the standalone Xcode log artifacts Codemagic collects from /tmp.
python3 tool/codemagic_log_sanitizer.py "$log_file" "$build_dir" /tmp/xcodebuild_logs

bundle="$build_dir/codemagic-log-bundle"
rm -rf "$bundle"
mkdir -p "$bundle"
cp "$log_file" "$bundle/" 2>/dev/null || true
if [ -d /tmp/xcodebuild_logs ]; then
  cp -R /tmp/xcodebuild_logs "$bundle/" 2>/dev/null || true
fi
tar -czf "$archive" -C "$build_dir" codemagic-log-bundle 2>/dev/null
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
