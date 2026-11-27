# Sara Freestyle Live View and manual control — Flutter Staging

This branch introduces an in-app controller for the existing Freestyle Playwright session. It does not create another browser.

## Session screen

`lib/sara/sara_freestyle_session_screen.dart` provides:

- Firebase ID-token authentication on every Worker request and a local UID/current-user match.
- A session-status refresh when reopening the screen, so the UI reflects the server-owned AI/human state.
- Manual takeover and release using the same Worker session ID.
- In-app PNG screenshot refresh while manual mode is active.
- Pointer/tap coordinates mapped to the fixed 1440×900 Playwright viewport, explicit right-click toggle, and vertical scrolling.
- Keyboard text, Enter, Tab, Escape, and Backspace input.
- No manual screenshot polling while AI mode is active.
- No model/chat request is made with manual screenshot bytes or typed input.

The screenshot is polled every two seconds while human mode is active. It is not a WebSocket/video stream.

## Worker API

All calls use authenticated `POST /v1/browser/playwright/session`:

- `status`
- `manual_start`
- `screenshot` (returns image/png bytes)
- `manual_input`
- `manual_resume`

The backend verifies the Firebase ID token, binds the session to the authenticated UID in the Durable Object registry, and synchronizes the remote Playwright lock before changing the registry state.

## Chat integration

When the authenticated Staging chat API returns `provider: "freestyle"` and a `session_id`, the message's desktop action opens `SaraFreestyleSessionScreen`. Legacy E2B messages continue to open the previous E2B screen.

## Security and limitations

- Password, email/username, one-time-code, verification, and payment fields are not eligible for AI field filling; visible credential or verification fields trigger human handoff.
- The browser server masks sensitive fields in screenshots. The Worker refuses screenshots and input unless the registry state is human.
- Form-submit controls are rejected by the browser service; no final form submission is performed by this implementation.
- A manual release changes the session back to AI mode. The next explicit chat continuation inspects the same page and can run only guarded click/fill/navigation commands. A general autonomous multi-step task loop still requires separate acceptance testing.
- This source branch is not yet deployed to the Freestyle VM or Cloudflare Worker. It must pass Flutter CI and authenticated end-to-end tests before use with real accounts.
