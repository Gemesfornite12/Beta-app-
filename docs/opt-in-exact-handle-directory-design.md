# Proposed opt-in exact-handle directory for group invitations

**Status: review design only — not implemented.** This proposal is based on the checked-in `Gemesfornite12/Beta-app-/Beta-app-/database.rules.json` source inspected for this review, plus the Flutter UID-prep notes. It does not describe verified deployed rules: the live RTDB rules and data were not queried. No UI/code, rules, or data were changed, and nothing was deployed.

## Current boundary and risks

- The checked-in rules allow any authenticated user to read `/social_test/directory`. Under that path, writes are nested at `directory/{handle}/{uid}` and require `auth.uid == $uid`; validation requires the record UID and `usernameLower` to match the UID and handle path. This does **not** establish that a handle is globally unique, that the handle is tied to a verified profile owner, or that the record is an explicit invitation-directory opt-in.
- Flutter has no writer for that directory. Its existing use is not a trusted invitation lookup. Existing profiles are self-readable (and public profiles readable by authenticated users); that does not authorize scanning profiles or deriving identity from email.
- Checked-in `/chats/$chatId/.write` is `auth != null`, so any signed-in user can currently write a chat; broad ancestor read access also exists. Existing group member records identify people by email, not UID. A directory result must not be treated as authorization, and this proposal does not fix the chat rules.

## Proposed contract

Use a **new sibling path**, not the legacy `/social_test/directory`:

```text
/social_test/memberDirectory/
  byHandle/{normalizedHandle} = { uid, handle }
  byUid/{uid} = { normalizedHandle, optedIn: true }
```

- Normalize input by trimming surrounding whitespace and lowercasing ASCII. Accept only a documented ASCII handle grammar (proposed: `[a-z0-9_]{3,20}`); reject other characters rather than silently transliterating. Store and look up the normalized value only. A case or partial/prefix search is not supported.
- The user must explicitly turn on “Allow people to find me by handle” and confirm the specific handle. Directory opt-in is distinct from public Social profile visibility. A private profile may opt in, but only the opted-in handle and Firebase UID are exposed; no display name, email, phone, profile fields, or profile URL is returned.
- Require a signed-in Firebase Auth account and a profile at `/social_test/profiles/{auth.uid}` whose key/`uid` both identify that same UID. The user may reserve only their own handle. This establishes ownership by Firebase UID, **not** real-world identity or email verification.
- The client submits an authenticated opt-in/reserve/change/revoke request without a UID argument. A trusted callable/server operation derives the UID from the verified Auth token, validates the profile and handle, and performs the write. Client writes to the two index paths are denied. The server must never accept a caller-supplied target UID as the owner.
- Enforce one active handle per UID and one UID per normalized handle. Use a single serialized RTDB transaction over the directory state (the `memberDirectory` subtree) to update `byHandle` and `byUid` together: create only if unclaimed; treat same-owner retries idempotently; reject a handle claimed by another UID; and atomically remove the old mapping before assigning a replacement. This avoids a check-then-write race and orphaned half-indexes. If directory scale makes a transaction over that subtree unsuitable, use a separately reviewed reservation service with an equivalent atomic uniqueness guarantee; do not fall back to client-side availability checks.
- Rules must have **no `.read` at `/social_test/memberDirectory` or `/byHandle`**. Permit authenticated point reads only at one `byHandle/{normalizedHandle}` record; do not grant a parent read, list/query, or wildcard scan. The private reverse index is readable only by its UID owner. All client writes to the index are denied; only the trusted server operation can mutate it. The existing legacy directory rules remain explicitly separate until independently reviewed/migrated.

## Lookup, invitation, and membership boundary

1. Normalize and validate the entered handle locally, then perform one exact authenticated read at `byHandle/{normalizedHandle}`. A missing, hidden, invalid, or revoked handle returns no selectable result; do not search profiles, legacy directory entries, email, or phone.
2. Show the exact handle and require the inviter to confirm the selected account before creating an invitation. Use only the UID from this trusted result; reject empty/self/duplicate targets. The directory is discovery, not consent to join and not a membership grant.
3. New group membership records must be keyed by Firebase UID (for example, `membersByUid/{uid}`) and authorize by UID. Existing email fields may remain display-only metadata; never translate email to UID or use it for authorization. Invite creation/acceptance must be separately protected by reviewed rules that verify inviter/admin rights and appropriate target acceptance. The checked-in broad chat write rule must first be addressed in that separate authorization work; adding a directory cannot make a nonmember write test pass under the current rule.
4. **Legacy boundary:** keep legacy email-only chats display-compatible, but do not enable UID-based invitations/admin actions for them and do not silently backfill UIDs. Any migration requires a separate owner-approved, verified UID mapping and explicit review; no email matching, guessed identity, or production data backfill is part of this design.

## Opt-out, deletion, and privacy

- Revocation is explicit and authenticated. In one transaction, remove the public handle mapping and private UID reverse mapping/opt-in state. A subsequent exact lookup returns no record. A failed/incomplete cleanup must retain the claim or be retried; never release a handle while a stale public mapping may remain.
- Account deletion must trigger the same trusted cleanup. If cleanup cannot complete, keep the handle unavailable until retry succeeds rather than risk exposing a stale UID or assigning it to another account.
- Revocation blocks future discovery/invitations; it does not remove the person from already accepted groups. Pending directory-based invitations must be invalidated or rechecked against current opt-in at acceptance. Leaving existing groups is a separate action.
- An authenticated exact read still exposes that an opted-in handle exists and returns its UID; predictable handles can be probed one by one. Explain this in the opt-in confirmation, do not expose a list or contact details, and add server-side rate limiting/abuse monitoring if lookup volume warrants it. Do not imply that “no listing” eliminates enumeration risk.

## Required Firebase Emulator release tests (before any implementation/deployment)

Run against the proposed rules and callable/server operation with multiple authenticated test UIDs; do not use production data. Keep directory tests distinct from the still-pending chat authorization rules.

| Case | Expected result |
|---|---|
| Unauthenticated exact read; authenticated read of parent `/memberDirectory` or `/byHandle`; list/query | Denied. |
| Signed-in user reads one opted-in normalized handle exactly | Allowed; response contains only `uid` and canonical `handle`. Different casing/trim normalizes client input to the same exact key; partial/prefix lookup is not supported. |
| User A tries client write at another user's `byUid`, `byHandle`, or submits B's UID to callable | Denied; callable ignores/rejects supplied UID and derives A from verified auth. |
| Missing profile, profile key/`uid` mismatch, or opt-in false | Reservation rejected; no readable mapping created. |
| Two UIDs concurrently reserve the same normalized handle, including case-variant requests | Exactly one succeeds; one canonical claim exists and both indexes agree. |
| One UID concurrently reserves two handles / changes handle | At most one active mapping; transaction leaves old or new consistent mapping, never both or neither due to a partial update. |
| Non-opted-in/hidden user queried by exact handle | No record; no profile, email, phone, or distinction revealing hidden profile details. |
| Revoked user queried after revoke; then another UID claims released handle | Old lookup returns no record; release succeeds only after both indexes are clean; old UID is never returned. Test account-deletion cleanup retry too. |
| Directory result used for group membership by an unauthorized nonmember | **Denied under the separately reviewed UID-membership chat rules.** The test must be recorded as currently blocked/failing against checked-in `chats/$chatId/.write = auth != null`; do not claim the existing rules pass it. |
| Authorized inviter/admin invites resolved UID; target accepts; unrelated nonmember writes/invites or spoofs member UID | Only permitted UID-authorized transitions succeed; nonmember/forged UID is denied. Directory lookup alone never grants membership. |
| Legacy email-only chat invitation or email-to-UID inference | Rejected/unsupported until a separate verified migration; no implicit membership is added. |

**Review gate:** approve the data contract, opt-in wording, server transaction/scale strategy, and separate UID membership-rule plan before implementation. Any rule changes, live reads/writes, migration, deployment, or CI are outside this design note.