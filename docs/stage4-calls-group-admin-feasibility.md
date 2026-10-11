# Stage 4 feasibility gate: calls and group administration

Base: `ee17d423b63b4465d70262e2f3c844d818d38458` on `stage3/chat-voice-calls-groups`.
This branch intentionally contains no client-side feature writes: the two requested areas cannot currently be implemented to the stated safety bar without changing the constraints.

## 1:1 call flow inspected (read-only)

The existing Beta Android client uses `calls/{callId}` in RTDB. The outgoing call is restricted to a `direct…` channel, verifies that Firebase Auth's current UID equals `callerUid`, then writes/observes the caller-side WebRTC signaling. The answering flow similarly checks `peerUid`. Offer and answer SDP live under `rtc/offer` and `rtc/answer`; ICE candidates are separated by participant role at `rtc/candidates/{caller|callee}`. The RTDB rules index and query the call collection by `callerUid` or `peerUid`, restrict individual call reads/writes/removal to those two UIDs, and validate the direct-channel and required call fields.

The Flutter prototype currently has no WebRTC dependency or 1:1 call/signaling implementation in `pubspec.yaml`/`lib`. This environment has neither the Flutter nor Dart toolchain, so a `flutter_webrtc` integration cannot be compiled, platform-checked, or tested here. The requested condition was to port only a compatible implementation that can be integrated and tested. No WebRTC dependency, permissions, signaling, or call UI was added rather than presenting an unverified placeholder as a working call feature.

## Group administration blocker

The verified Beta group model is `chats/{channelId}` with `isGroup`, `creatorEmail`, and a `members` list. Member entries use the existing fields `email`, `name`, `role`, `canSendMessages`, `canSendMedia`, `canInviteMembers`, and `avatarUrl`; the existing Beta code uses these for group name/description edits, adding/removing members, and member permissions.

The checked-in RTDB rules at the Beta reference allow any authenticated account to read and write `chats/{chatId}` (`.write: auth != null`). They do not enforce `creatorEmail` ownership. An owner check in Flutter alone is not a safe authorization boundary: a modified client can bypass it, and adding the requested group-admin operations would expose writes the server rules authorize for non-owners. No existing trusted server-side group-admin operation was found. Because rules/console changes and unauthorized writes are explicitly out of scope, no group-admin write path or misleading owner-only UI was added.

To unblock safely, provide an already-deployed server-side owner authorization mechanism for group admin writes, or separately authorize a narrowly scoped RTDB rules change that verifies the authenticated owner against the existing group record. Do not broaden the model or add new database fields as a workaround.

## Validation and scope

- No Firebase live writes, RTDB rule/console changes, credentials, secrets, or production changes were made.
- No GitHub Actions workflow was triggered; the reported remaining Actions budget was not spent.
- No Flutter tests or builds were run because `flutter` and `dart` are unavailable in this environment. No artifact was produced.
- Group administration and 1:1 calls remain pending. Sara/Maps and the remaining Social work were not handled in this slice; they are separate pending work.
