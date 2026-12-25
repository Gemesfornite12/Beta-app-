# Stream Activity Feeds — Flutter Staging

## Client
- Uses the official `stream_feeds` Flutter SDK and Sara's existing Firebase-authenticated `/v1/stream/token` route. Never ship Stream API secrets in Flutter.
- User and timeline feeds use Stream built-ins. A private user-owned feed mirrors the user's posts and the timeline receives the same posts; timeline currently reads from Stream only.
- Notifications feed is created on first entry so Stream can create notification activities for follows, comments and reactions.
- The UI includes posts, unique likes, threaded comment retrieval/creation, follows/unfollows, bookmarks and two-option polls/voting.

## Required Stream dashboard work (not done by this client commit)
1. Configure a Feed Group for communities (e.g. stable server-owned `community` or `group` IDs), its visibility, membership roles, and activity selectors. Do not allow clients to create arbitrary community feeds or post as server.
2. Configure the Activity Feeds FCM push provider with an exact name and event/push templates for comment, reaction and follow notifications. Then pass that provider name as `STREAM_FEEDS_FCM_PROVIDER_NAME` in Staging build only; absent/invalid name intentionally disables Stream push registration.
3. Verify Firebase FCM and APNs settings in the Stream dashboard for Android/iOS. Device permission remains OS-controlled; this code does not prompt on its own.
4. Ensure Sara's token endpoint upserts the authenticated UID and limits rate. API secret stays in Worker secret.

## Verification boundary
- CI unit/widget checks and Flutter analyze do not prove the Stream dashboard config, live API permissions, push delivery, or community membership behavior. Verify on a test account and a test community before enabling wider use.
- No production Worker, Firebase rules, user data, or Stream dashboard settings are changed by the Flutter branch commit.


## Media in Activity (Staging)
- New images/videos are selected in Flutter and uploaded by Stream's official Feed SDK to its CDN, then attached to the activity; no Firebase Storage dependency is added.
- Client rejects empty files and files over the documented 100 MB Stream limit. A 97.44 MB file is under that threshold, but actual upload remains subject to Stream app configuration, network, account quota and SDK/API response.
- Existing Social classic posts still point to legacy Firebase object paths in Realtime Database. They are not copied to Stream automatically; the source bytes may be unavailable, and no old records are rewritten by this feature. The classic feed label directs users to Activity for new Stream uploads.
- Stream signed media links are refreshed when feed activities are retrieved; use SDK-returned attachment URLs rather than persisting a long-lived URL ourselves.


## Livestreaming design (Flutter Staging)
- Use `stream_video_flutter` with the short-lived Firebase-authenticated Stream token already returned by Sara's staging `/v1/stream/token`; never save the API secret or token in source.
- Host creates a unique `livestream` call, gets host role, joins backstage with camera/mic, then goes live with HLS. Call's RTMP ingress is exposed for OBS ingest; that is not camera-to-RTMP from the phone. HLS playback uses the SDK `LivestreamPlayer`.
- Before an end-to-end test, confirm in Stream Video DEV dashboard that `livestream` call type permits host create/join backstage, HLS broadcasting is enabled, and role has `start-broadcast-call` / `stop-broadcast-call`. Actual device must grant camera/mic permission.
