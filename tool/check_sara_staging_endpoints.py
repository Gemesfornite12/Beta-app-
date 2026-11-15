#!/usr/bin/env python3
"""Read-only live contract checks for Sara Staging.

All protected routes are called without credentials and must reject the request
with 401. Authentication runs before route handlers, so no data is created,
changed, or deleted. This verifies live routing/auth gates, not successful
authenticated business operations.
"""
import json
import os
import sys
import urllib.error
import urllib.request

BASE = os.environ.get(
    "SARA_STAGING_API_BASE_URL",
    "https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev",
).rstrip("/")
if not BASE.startswith("https://"):
    raise SystemExit("SARA_STAGING_API_BASE_URL must use HTTPS")

def request(method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        BASE + path,
        data=data,
        method=method,
        headers={"accept": "application/json", **({"content-type": "application/json"} if data else {})},
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as response:
            return response.status, response.read(4096).decode("utf-8", "replace")
    except urllib.error.HTTPError as error:
        return error.code, error.read(4096).decode("utf-8", "replace")

status, body = request("GET", "/v1/health")
if status != 200:
    raise SystemExit(f"FAIL GET /v1/health: expected 200, got {status}: {body}")
try:
    health = json.loads(body)
except json.JSONDecodeError:
    raise SystemExit("FAIL GET /v1/health: response was not JSON")
if health.get("ok") is not True:
    raise SystemExit(f"FAIL GET /v1/health: unexpected payload {health!r}")
print("PASS GET /v1/health -> 200")

checks = [
    ("POST", "/v1/chat", {"prompt": "contract check"}),
    ("GET", "/v1/tasks", None),
    ("POST", "/v1/tasks", {"prompt": "contract check"}),
    ("GET", "/v1/credentials", None),
    ("GET", "/v1/integrations/api-requests", None),
    ("POST", "/v1/integrations/api-requests", {}),
    ("GET", "/v1/integrations/api-providers", None),
    ("POST", "/v1/browser/sessions", {"url": "https://example.com", "mode": "guide"}),
    ("GET", "/v1/browser/sessions/00000000-0000-4000-8000-000000000000", None),
    ("POST", "/v1/browser/sessions/00000000-0000-4000-8000-000000000000/close", {}),
    ("POST", "/v1/devices/register", {"token": "contract-check", "platform": "android"}),
]
failures = []
for method, path, payload in checks:
    status, body = request(method, path, payload)
    if status != 401:
        failures.append(f"{method} {path}: expected 401 without Firebase auth, got {status}: {body}")
        print(f"FAIL {method} {path} -> {status}")
    else:
        print(f"PASS {method} {path} -> 401 (authentication required)")
if failures:
    print("\n".join(failures), file=sys.stderr)
    raise SystemExit(1)
print(f"PASS all {len(checks)} protected route checks; no authenticated or mutating request was sent")
