# Sara Proactive Assistant — Flutter Staging UI plan

Status: UI design baseline only. No Radar or Routines UI is claimed implemented by this document.

## Existing mobile screens to reuse

The current branch already contains Sara chat/conversation history, task list and task decisions, browser inspection, desktop Live View, image/video analysis, notifications, and credential/provider screens. Preserve these routes and their existing Firebase-authenticated API client patterns.

## New navigation modules

### Sara Radar
- Inbox grouped by Today, Earlier, and Snoozed.
- Each item shows source, short summary, timestamp, and safe severity/status.
- Actions: open related task, mark read, snooze, dismiss.
- Empty state explains that Radar only monitors sources the user connected and authorized.
- Push notification tap deep-links to the matching Radar item or task.

### Sara Routines
- List of routines with enabled/paused state and next scheduled run.
- Create/edit flow: name, schedule, IANA time zone, allowed action, notification preference.
- Preview the next run before saving.
- Pause/resume and delete controls.
- Run history with queued/running/waiting approval/completed/failed states.
- Approval-required executions route to the existing task approval UI.

## Client/API rules

- Use the signed-in Firebase user's ID token; never accept a UID supplied by a form as authority.
- Reuse the existing staging API base URL and injected HTTP client/token provider patterns.
- Do not place provider tokens, service-role keys, or scheduler credentials in Flutter.
- Do not simulate scheduled execution locally; the backend owns dispatch and authoritative state.
- Show loading, empty, offline, retry, and permission-denied states.
- Deep links and push payloads carry opaque item/task IDs only; fetch details from owner-scoped APIs.

## Implementation order

1. Add navigation entries and typed API models only after backend contracts are agreed.
2. Implement Radar list/detail/actions against staging endpoints.
3. Implement Routines list/create/edit/pause and run history.
4. Add push deep links and refresh behavior.
5. Add widget/unit tests for owner session, loading/error states, and approval routing.

## Acceptance criteria

- Existing chat, tasks, browser, and Live View flows remain unchanged.
- A user cannot see another user's Radar items or routines.
- Disabled routines display as paused and cannot be triggered by the client.
- All schedule changes are confirmed by the backend.
- Approval actions reuse the existing task approval screen and server policy.
