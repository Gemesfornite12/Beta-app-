# Sara Live View — Metered Realtime Staging

## Implemented client and server flow

The Flutter Staging client now prefers Metered Realtime for the video transport when Live View is opened:

1. Flutter authenticates with its Firebase ID token and calls the existing Worker route with `action: metered_start` and the existing `session_id`.
2. The Worker verifies that the caller owns the existing Playwright Live View session and that human control is active.
3. The Worker mints a Chromium-only JWT and sends it over the authenticated server-to-server browser API. Chromium joins the session channel and publishes the masked Live View canvas.
4. Flutter's `MeteredPeer` obtains its own Android-only JWT through `action: metered_token`, then joins the same session channel and renders the Chromium peer's stream.
5. The Dart SDK requests a fresh Android token from the Worker when it reconnects. It does not store Metered signing credentials in the app.

The channel is deterministic and scoped to one Firebase owner plus one opaque browser session: `staging/<firebase_uid>/sara-liveview-<session_id>`. Android and Chromium receive distinct peer IDs. The Android and Chromium peers have different JWT subjects and server-signed role metadata. Both tokens are restricted to that one channel and the required `publish`, `subscribe`, `presence`, and `send` permissions.

## Credentials and isolation

- `METERED_SK_ID` and `METERED_SK_SECRET` belong only in the existing `metered-api-staging` Cloudflare Worker secrets. The main Sara Worker uses its existing `METERED_API` Service Binding; do not duplicate signing secrets there.
- Never add a Metered secret key, TURN password, or long-lived credential to Flutter assets, Dart defines, GitLab variables exposed to build logs, or the APK.
- The Worker must validate Firebase identity, owner-bound session ID, and human-control state before minting a token.
- The Northflank browser API receives only its short-lived Chromium JWT through the authenticated Worker-to-browser request. It never receives the Firebase ID token.
- Do not use the older `METERED_TURN_USERNAME` / `METERED_TURN_PASSWORD` pair as Realtime Messaging signing credentials.

## Transport and fallback

Metered Realtime is the preferred video path. If its token, signalling, or media negotiation fails, Flutter asks the Worker to stop the Chromium Metered publisher before falling back to the existing raw WebRTC/TURN negotiation. If that also fails, MJPEG remains available.

The Metered Chromium publisher now publishes both the masked canvas video track and a WebRTC audio track. Chromium captures its session-specific PulseAudio sink, converts it to PCM, and feeds the PCM frames into the publisher's Web Audio destination. Flutter binds the received native MediaStream, enables its audio tracks, and controls playback volume through the RTC renderer. The authenticated WebM/Opus route remains a fallback only when the Metered stream arrives without an audio track; it is not the primary audio transport.

## Verification still required before calling this end-to-end complete

- Merge and deploy the companion Worker and Northflank Staging changes; their open merge requests passing CI do not mean they are deployed.
- Verify on a physical Android device that the Android peer joins the same channel and receives both audio and video from the Chromium peer for the same Playwright session; confirm audible playback, not just track presence.
- Test reconnect and verify the Worker issues a fresh Android JWT.
- Verify Metered TURN auto-injection is enabled for the dedicated Realtime Messaging Staging key.
- CI verifies that Chromium starts with one audio and one video track, that Metered still exposes both tracks, and that PCM frames reach the publisher without audio errors. This proves publisher-side delivery only, not Android playback.
- Run a relay-only test and inspect the selected ICE candidate pair to confirm it is `relay`; check Metered usage after the test.
- Verify a second Firebase user cannot obtain a token for the first user's session.
- Verify manual resume closes the Metered browser peer and returns control to Sara in the same Chromium session.
- Confirm that the WebM/Opus and MJPEG fallbacks still work.

No Production secret, deployment, service, or endpoint is part of this Staging change.
