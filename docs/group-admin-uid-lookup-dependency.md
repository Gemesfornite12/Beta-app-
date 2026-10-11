# Group membership: UID lookup dependency (test branch)

**Status:** no picker or invite writer is implemented. The current Flutter sources do not establish a safe, permission-verified way to look up another authenticated account. This decision is based on the repository at `a773dd4ee6d9cfde566383b2451dc7629c3d78fa`; no live RTDB was read or written, and no Firebase rules were changed or deployed.

## Sources inspected

- `lib/social/social_repository.dart` reads the existing `/social_test/directory` while assembling the Social feed. It traverses `directory/{handle}/{profile}`, accepts records marked `visibility == 'public'`, and obtains a UID from `profile.uid` or falls back to the profile child key. Directory read failures are swallowed so the feed can continue. This is public-feed discovery, not an account lookup contract: this Flutter repo has no directory writer, does not verify the returned UID against an authenticated profile owner, and does not expose a searchable, unique account selector (such as an opted-in handle index).
- The same repository reads `/social_test/profiles/{currentUid}` only for the signed-in account when publishing, and checks that the profile's `uid` equals the current Firebase Auth UID. It does not look up other accounts or establish their ownership.
- `lib/chat/chat_repository.dart` loads `/chats` and the legacy Firestore `chat_channels` collection, filtering legacy membership by email for display. These are not identity directories or safe authorization boundaries. `ChatGroupMember` and `ChatChannel` already preserve explicit UID fields and do not infer UIDs from email; legacy parsing remains tolerant of missing UIDs. `createGroupChannel()` currently serializes any explicitly supplied `ChatGroupMember` list, but does not resolve or verify target accounts; that existing low-level writer is not a safe invitation flow and must not be wired to free-form user input.
- There is no RTDB rules file or rule test in this repository. Existing client `.get()` calls and their error handling do not prove what production rules permit. Rules/read access were not tested against Firebase.

## Required next dependency

Before adding lookup or invitations, the Firebase/Beta owner must provide and separately review an opt-in, exact-match directory contract, for example `/social_test/memberDirectory/{normalizedHandle}` containing a stable `uid` and display-only profile fields. The contract must:

1. Be populated only from an authenticated profile whose owner UID is enforced as `auth.uid` (or by a trusted server); clients must never choose/write the UID value for someone else.
2. Define uniqueness, normalization, and opt-in/removal behavior for the handle, and avoid exposing email or scanning a whole private profile tree.
3. Have explicitly reviewed RTDB rules that permit only the intended authenticated lookup/query and prevent users from claiming, changing, or deleting another UID's entry. Include emulator tests for authorized lookup, unauthorized enumeration, duplicate/forged handles, and profile owner mismatch.
4. Return a directory record that the client can select; the invite writer must derive the target UID only from that returned trusted record and must reject empty/self/duplicate members. No free-form UID or email-to-UID inference is allowed.

Exact blocker: no owner-approved directory path/index plus verified deployed/source rules contract is present in this branch. Once that dependency exists, implement the picker and invite flow against that contract, retain legacy chat reads, and test lookup/invite validation with mocks before any separately approved Firebase integration verification. Do not deploy rules or write live membership as part of this design note.
