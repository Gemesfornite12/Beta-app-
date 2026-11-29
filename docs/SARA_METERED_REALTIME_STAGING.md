# Sara Live View — Metered Realtime Staging integration

## Status

The Flutter package `metered_realtime: ^0.2.2` is present. The Flutter Live View peer now uses the Metered publishable-key authentication path (`MeteredPeerOptions(apiKey: ...)`) in the Staging branch.

The key is read at build/run time from `String.fromEnvironment('METERED_API_KEY')`; it is not committed to this repository. The app rejects a missing or non-`pk_live_` value before connecting.

Example local run:

```bash
flutter run -d chrome --dart-define=METERED_API_KEY=pk_live_YOUR_KEY
```

Do not paste the real key into Git, issue comments, logs, or chat. Anyone who extracts a publishable key can use its fixed dashboard scope. Keep the key's allowed channels and permissions as narrow as the dashboard permits.

## Authentication and permissions

The selected Staging path is Path 1 — publishable `pk_live_` key; no JWT minting is used by the Flutter Metered peer.

The Metered dashboard key must have:
- Subscribe
- Publish
- Presence
- Send (required for MeteredPeer WebRTC SDP/ICE signalling)
- Auto-inject TURN enabled

Do not embed or distribute an `sk_live_` secret. The publishable key is not a per-user identity or per-session authorization mechanism; every app copy shares its fixed dashboard scope.

## Channel and browser publisher

The Flutter client still calls the authenticated Staging Worker `metered_start` action to obtain the channel for the already-authorized browser session. That Worker response is used for channel selection, not as a Metered JWT.

The Chromium publisher must separately load the official JavaScript SDK `@metered-ca/realtime`, instantiate its peer with the same publishable `pk_live_` key, and join the exact same channel. It must publish the captured browser audio/video tracks. The browser publisher is not implemented or verified by this Flutter change; Flutter alone cannot make Chromium publish media.

The Flutter app uses the official Dart SDK `MeteredPeer` and re-binds its renderer for every `onStreamAdded` event. Existing WebM/Opus and MJPEG/WebRTC fallback paths remain in the code until the Metered end-to-end path is tested.

## Acceptance tests before enabling the new transport

1. Run/build Staging with `METERED_API_KEY` supplied outside source control.
2. Confirm Flutter joins the channel returned for the same owner-authorized browser session.
3. Confirm the Chromium publisher uses the same key and channel and publishes browser audio/video.
4. Confirm Android/Chrome receives the browser stream and audio/video are synchronized as expected.
5. Test disconnect/reconnect and renderer re-binding.
6. Verify TURN auto-injection and a relay ICE candidate pair on a restrictive network.
7. Confirm a missing/invalid key fails closed with a clear configuration error.
8. Keep Production secrets, deployments, and services untouched.
