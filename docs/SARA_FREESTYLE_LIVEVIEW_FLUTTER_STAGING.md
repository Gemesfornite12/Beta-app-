# Sara Northflank Live View and manual control — Flutter Staging

This branch introduces an in-app controller for the existing Northflank Playwright session. It does not create another browser.

## Session screen

`lib/sara/sara_freestyle_session_screen.dart` provides:

- Firebase ID-token authentication on every Worker request and a local UID/current-user match.
- A session-status refresh when reopening the screen, so the UI reflects the server-owned AI/human state.
- Manual takeover and release using the same Worker session ID.
- In-app masked PNG screenshot refresh in both AI and manual modes, always using the same Chromium session.
- Pointer/tap coordinates mapped to the fixed 1440×900 Playwright viewport, explicit right-click toggle, and vertical scrolling.
- Keyboard text, Enter, Tab, Escape, and Backspace input.
- Tap, scroll, right-click, and keyboard events are enabled only in manual mode; screenshots are shown to the user and are never forwarded to the model.
- No model/chat request is made with manual screenshot bytes or typed input.

The masked screenshot is polled every two seconds in both modes so the user can watch Sara's same browser session. The authenticated Worker permits masked screenshots in both AI and human control states; screenshot bytes are returned only to the app and are never supplied to the AI model. It is not a WebSocket/video stream.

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
- A manual release changes the session back to AI mode. The app sends an explicit continuation to the same conversation automatically; Sara resumes the same page and can run only guarded click/fill/navigation commands. A general autonomous multi-step task loop still requires separate acceptance testing.
- This source branch is not yet deployed to the Northflank service or Cloudflare Worker. It must pass Flutter CI and authenticated end-to-end tests before use with real accounts.
