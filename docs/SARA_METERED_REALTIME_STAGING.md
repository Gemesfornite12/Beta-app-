# Sara Live View — Metered Realtime Staging integration

## Status

This branch adds the official Flutter SDK dependency only. It does not enable Metered Realtime in Live View yet. The existing WebM/Opus HTTP audio and raw WebRTC video paths remain the active Staging paths.

## Why both SDKs are required

- Android uses `metered_realtime` (`MeteredPeer`).
- The Chromium browser peer must use the compatible JavaScript SDK `@metered-ca/realtime` or implement the same documented wire protocol.
- Both SDKs join the same per-session channel. Installing the Flutter package alone cannot connect Android to the existing Playwright publisher because the current publisher uses a separate custom SDP/ICE endpoint.

## Authentication and isolation

Use the Realtime Messaging secret-key/JWT flow, not a publishable key embedded in the APK.

- Keep `sk_id` and `sk_secret` only in Cloudflare Worker Staging secrets.
- The Worker must verify the Firebase user and owner-bound Live View session before minting a short-lived JWT.
- Mint separate peer identities for the Android client and the Chromium publisher.
- Scope each JWT to exactly one session channel, for example `sara-liveview/<opaque-session-id>`, and only the permissions required for WebRTC: `publish`, `subscribe`, `presence`, and `send`.
- Use a short expiry and mint a fresh JWT whenever the SDK calls its token provider, including reconnects.
- Never put `sk_secret`, TURN passwords, or a long-lived Metered key in Flutter assets, Dart defines, repository files, logs, or APKs.

Do not assume the existing Metered TURN username/password are Realtime Messaging API keys. Confirm Realtime Messaging is enabled and create a dedicated secret-key pair in the Metered dashboard. TURN auto-injection also requires an active TURN service and the key's auto-inject setting.

## Browser-side work still required

The Northflank Playwright service must add the JavaScript SDK peer to the same persistent browser session and publish the browser's captured audio/video tracks. The current HTTP WebM/Opus endpoint remains a fallback until the new publisher is verified.

The Worker must securely provision a distinct browser JWT to the Northflank service without exposing it to the Android client. Do not reuse the Android peer token or peer ID for Chromium.

## Acceptance tests before enabling the new transport

1. Android and Chromium join only the same owner-authorized session channel.
2. A different Firebase user cannot mint or join that channel.
3. Browser audio/video is received in Android from the same Playwright session ID.
4. Disconnect/reconnect refreshes JWTs and restores media without creating a new browser session.
5. Force `iceTransportPolicy: relay` in Staging and verify the selected ICE candidate pair is `relay`; confirm Metered usage increases.
6. Missing credentials, expired tokens, wrong channel, and session mismatch fail closed.
7. The existing WebM/Opus and MJPEG fallbacks remain available.
8. No Production secrets, deployments, or services are modified.
