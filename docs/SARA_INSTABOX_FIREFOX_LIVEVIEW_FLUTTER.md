# Sara Flutter — InstaBox Firefox Live View

The dedicated `SaraInstaBoxDesktopScreen` is a Staging-only manual desktop entry point. It opens the official InstaBox desktop viewer; the actual browser must be verified as Firefox on the configured machine before calling this a Firefox integration. It authenticates with Firebase and calls the Worker route `POST /v1/browser/instabox/desktop`. The Worker returns an official, short-lived InstaBox VNC link; Flutter opens it in the external browser using `url_launcher`.

The signed URL remains in memory only. The UI can renew it, switch from view-only AI mode to interactive human mode, switch back to view-only mode, and close the session (which revokes all outstanding links).

This screen is an isolated integration probe. It is not yet wired into the Sara chat session lifecycle. The existing Playwright/Freestyle chat automation must not be represented as InstaBox/Firefox until its session creation, screenshot inspection, safe actions and manual handoff are migrated to the same machine. Do not remove E2B routes used by unrelated features.

No secrets or machine IDs are stored in Flutter. No deployment or production change is made.
