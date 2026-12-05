# Sara Live View — InstaBox Firefox (Flutter Staging)

This branch displays and controls the exact owner-bound InstaBox Firefox session created by Sara. It does not create a second browser or mint a shareable desktop/VNC URL.

## Video and control

1. Flutter authenticates with Firebase and requests `status` for the existing `session_id`.
2. Flutter requests `manual_start`; the Worker changes the Firebase-owner-bound session state and the adapter prevents Sara from navigating or issuing commands on that page.
3. Flutter polls the authenticated Worker `screenshot` action for PNG frames from that same Playwright Firefox page. The Worker validates the owner-bound registry entry, checks the remote session ID, and returns the session ID in `X-Sara-Session-Id`.
4. The app accepts a frame only when its HTTPS API response, PNG signature, status, and session ID all match the active session. Touch/mouse input is translated to coordinates on the 1440×900 Firefox page. Keyboard and audio stay on their existing authenticated endpoints.
5. On **Devolver control a Sara**, the Worker resumes the same Playwright page; polling stops and the app clears the last frame.

The app creates no public/private desktop link, does not expose a VNC port, does not start an additional desktop, and does not use a third-party video relay.

## Audio

The Android audio button requests the authenticated Worker audio stream. The Worker forwards the adapter's MPEG output only while the session is in human-control mode. Audio is optional and independent of the authenticated screenshot frames; it stops when the user returns control to Sara.

## Security boundaries

- Firebase ID token is required for every Worker operation.
- The Worker resolves the session through the Firebase-owner-bound Durable Object; the client cannot choose a machine ID or remote session ID.
- The screenshot response is accepted only with the same owner session ID and a valid PNG signature. No adapter token or VNC link is returned to Flutter.
- The Worker API key, machine ID, private-port token, HMAC secret, and adapter token remain server-side.
- The Firefox adapter runs on the same InstaBox machine that Sara's session uses. It intentionally does not fall back to the legacy Northflank browser for this flow.
- Manual resume does not revoke other users' machine-wide desktop links; this flow never creates one.

## Staging acceptance gates

- Verify a chat-started session reports provider InstaBox / browser Firefox and its exact `session_id` is reused by Live View.
- Verify authenticated PNG frames display the page from that session; no desktop/VNC link endpoint is called.
- Verify touch, mouse, keyboard, and scrolling on a real Android device.
- Verify audio playback and stop behavior on a real Android device.
- Verify human mode blocks Sara's inspect and command routes while allowing the human's authenticated screenshot poll and inputs.
- Verify manual resume returns control to the same browser page.
- Verify a different Firebase UID cannot read, stream, control, resume, or close the session.
- Run Flutter tests and the Worker version validation before any production deployment.

No production Worker, production branch, or release artifact is deployed by this change.
