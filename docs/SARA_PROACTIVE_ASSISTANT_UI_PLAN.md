# Sara Proactive Assistant — Flutter Staging UI plan

Status: Sara Radar screen and navigation entry are committed. Widget tests are committed. The Flutter CI jobs are queued on the `instabox-flutter` runner; the Android build has not yet been verified.

## Existing mobile screens to reuse

The current branch already contains Sara chat/conversation history, task list and task decisions, browser inspection, desktop Live View, image/video analysis, notifications, and credential/provider screens. Preserve these routes and their existing Firebase-authenticated API client patterns.

## New navigation modules

### Sara Radar — implemented
- Added `Sara Radar` to the OmniStudio drawer/navigation.
- Added `SaraRadarScreen` with authenticated API calls, loading/error/empty states, pull-to-refresh and FCM foreground refresh.
- Added mark-read, 24-hour snooze and dismiss actions.
- Added widget tests for authenticated loading, read action and empty state.
- Provider monitoring, task deep links and notification-tap deep links remain future work.

### Sara Routines — implemented in source; CI pending
- Added `SaraRoutinesScreen` and a drawer entry.
- Authenticated Firebase ID-token calls to `GET/POST /v1/routines`, `PATCH /v1/routines/:id`, `DELETE /v1/routines/:id`, and `GET /v1/routines/:id/runs`.
- Supports one-time, daily and weekly schedules; the mobile form uses `America/Costa_Rica` and local time.
- Weekly days use ISO weekday numbers (Monday=1 through Sunday=7), matching the database scheduler.
- Supports approval-required scheduling, pause/resume, delete confirmation, run history, loading/error/empty states and pull-to-refresh.
- Editing an existing routine, previewing the next run, and deep-linking approvals into the task approval screen remain future work.
- Flutter widget tests cover authenticated creation, pause/resume and rejecting an unapproved API host. CI is queued and no Android build is verified yet.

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
