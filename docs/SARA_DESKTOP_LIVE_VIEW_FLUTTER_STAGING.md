# Sara Desktop Live View — Flutter Staging

This branch adds the supervised desktop-session entry point to the Flutter app.

## Client API contract

All requests use the authenticated Firebase ID token and the existing `session_id`.

- `POST /v1/browser/e2b/session/desktop-stream` returns `{ ok: true, session_id, stream_url, view_only: false }`. The URL must be HTTPS and scoped to the same existing E2B sandbox. `view_only: false` means the signed Live View permits user input; the app opens it externally and does not persist the stream credential. While the user controls the browser, agent screenshots, DOM/text inspection, and actions must be paused server-side.
- `POST /v1/browser/e2b/session/resume` returns `{ ok: true, session_id, resumed: true, same_sandbox: true, same_page: true, captcha_clear: true }` only after the Worker has inspected the same page and confirmed that no CAPTCHA or human verification remains. Otherwise it must return `captcha_clear: false` and keep the agent paused.

The app never creates a replacement browser or sandbox. CAPTCHA, Gmail credentials, and identity/2FA challenges remain human-only. Never send typed credentials or verification codes to the model, logs, or telemetry. These endpoints must be implemented and tested in the Worker before this UI can be considered end-to-end complete.

## Staging boundary

The client rejects non-Staging Worker origins. No Production endpoint or deployment is changed by this commit.
