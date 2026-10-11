# Stage 3 note: UID-based chat authorization dependency

**Status:** design only. This note is based on Stage 3 head `ee17d423b63b4465d70262e2f3c844d818d38458`; it does not modify the prototype schema or Firebase rules. No emulator/live database was accessed.

The prototype currently consumes the legacy Beta RTDB schema. `ChatChannel` parses `creatorEmail` and list-valued `members`, and `includesEmail()` plus `loadChannels()` filter `/chats` client-side by email. This is not a security boundary. The current Beta `database.rules.json` allows every authenticated user to read `/chats` and write `/chats/{chatId}`. A safe rules draft cannot simply narrow this yet: Beta's Kotlin writer uses parent-level metadata updates and email-oriented member arrays, while Stage 3 has no group-admin writer and several chat message writers omit the UID field present in Kotlin's RTDB messages.

No changes were made to Dart code or rules. Continue parsing old `creatorEmail`/`members`/reaction data for display compatibility, but do not authorize legacy chats by email alone.

## UID contract required before tightening rules

- Newly created groups must serialize stable `creatorUid` and members keyed by Firebase UID, e.g. `membersByUid/{uid}`; retain creator/member emails as non-authoritative display metadata. Direct chats also need explicit UID participants.
- Add `senderId` (the authenticated Firebase UID, matching Beta's current RTDB field) to the typed `ChatMessage` and each text, attachment, and voice-note payload. Rules should require it to match `auth.uid` when a message is created. Keep `senderEmail` only for display.
- Replace the shared comma-separated reaction field for new writes with per-user reaction records so a participant cannot rewrite another participant's reaction. Keep legacy reaction-string parsing for display.
- Replace unscoped `/chats` list loading with a UID-scoped channel index (e.g. `/userChats/{uid}/{chatId}`) plus per-chat reads. RTDB rules do not redact other members' chats from a whole-root read.
- Beta currently updates chat previews at `/chats/{channelId}` after message creation. Flutter mirrors this with `lastMessageText`, `lastMessageTimestamp`, `lastMessageSender`, and `lastUpdated`. Rules and writers need an explicit participant-only, field-limited preview path; no broad parent write should remain.
- Legacy records without UID fields may remain parseable but must not gain rule access from email matching. A separately reviewed migration must map verified Firebase UIDs and membership; do not backfill from client-provided email or write production data as part of this draft.

Before implementation, coordinate the same typed contract with Beta Kotlin's `ChannelInfo`/`GroupMember` serialization and split its whole-channel metadata updates into scoped operations. Add emulator tests for creator/admin versus participant/nonparticipant permissions, message sender spoofing, reaction ownership, and legacy email-only denial. Keep production data untouched; do not deploy rules as part of this design note.
