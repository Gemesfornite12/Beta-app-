# Sara Live View — InstaBox VNC (Flutter Staging)

This branch embeds the official InstaBox desktop viewer at 1920×1080 inside Sara's Flutter screen. The user watches and controls the same Firefox page that the authenticated Worker created for the existing `session_id`.

## Video and control

1. Flutter authenticates with Firebase and requests `status`.
2. If Sara owns the page, Flutter requests `manual_start`; the Worker atomically changes the per-user registry and the adapter locks AI navigation on that same page.
3. Flutter requests `desktop_stream`. The Worker starts the official InstaBox desktop and mints a 15-minute `viewOnly:false` desktop URL for the same machine.
4. Flutter validates the session ID, HTTPS scheme, control permission and expiry, then loads the URL in an embedded WebView. The signed URL is held in memory only.
5. When the user chooses **Devolver control a Sara**, the Worker revokes all desktop URLs before unlocking the same Playwright page for AI. Flutter clears the WebView URL and reports `same_session:true`.

The app does not create another browser, expose a VNC port, stream MJPEG frames, or use TURN/Metered for video.

## Audio

The Android audio button requests the authenticated Worker audio stream. The Worker forwards the adapter's MPEG output only while the session is in human-control mode. Audio is optional and independent of the official VNC video. It is stopped when the user returns control to Sara.

## Security boundaries

- Firebase ID token is required for every Worker operation.
- The Worker resolves the session through the Firebase-owner-bound Durable Object; the client cannot choose a machine ID or remote session ID.
- The signed VNC URL must belong to the returned session, use HTTPS, allow control, and expire within 16 minutes.
- WebView navigation is restricted to the exact HTTPS host returned by the authenticated Worker.
- VNC URLs are not persisted, logged, or sent to the model.
- The Worker API key, machine ID, private-port token and adapter token remain server-side.
- The Firefox adapter and official VNC desktop must run on the same InstaBox machine. The Worker must use `INSTABOX_PLAYWRIGHT_BROWSER_URL` and `INSTABOX_PLAYWRIGHT_ACCESS_TOKEN`; it intentionally does not fall back to the legacy Northflank browser.
- The original Northflank port 3100 and other existing services are untouched.

## Staging acceptance gates

- Configure the dedicated InstaBox machine, Firefox adapter, private adapter port, and Worker secrets. Do not put tokens in this repository.
- Verify the official VNC page shows the Playwright Firefox window (not a different desktop/browser).
- Verify touch, mouse, keyboard, and scrolling on a real Android device.
- Verify audio playback and stop/revoke behavior on a real Android device.
- Verify human mode blocks Sara's inspect, screenshot and command routes.
- Verify manual resume revokes the VNC link and returns control to the same browser page.
- Verify a different Firebase UID cannot read, stream, control, resume, or close the session.
- Run Flutter tests and the Worker pipeline before any deployment.

No machine was started, no port was published, no secrets were changed, and no Worker or Flutter app was deployed by this branch work.
