# GitLab OAuth per-user connection — implementation contract

## Status

This is the integration contract for the first provider. It is not a deployed OAuth flow. The Worker currently needs the routes and secure token storage described below before the Flutter app can connect an account.

## OAuth application

- Provider: GitLab.com OAuth application (or a separately configured self-managed GitLab instance).
- Application type: confidential server-side OAuth client.
- Redirect URI to register: `https://ai-agent-ultimate.gonzalez24029.workers.dev/v1/oauth/gitlab/callback`
- Requested scope: `api` only for the initial repository-management capability. This is a broad GitLab scope; explain it clearly to the user and do not request it until repository creation is enabled.
- Keep the OAuth client secret only as a Cloudflare Worker secret. Never place it in Flutter, Git, logs, or client-visible responses.

## Required server routes

### 1. Start authorization

`POST /v1/oauth/gitlab/start`

Requirements:
- Require a valid Firebase ID token; derive the user ID from its verified claims, never from a request body.
- Generate cryptographically random state, bind it to the authenticated user, provider, redirect URI, and a short expiry (10 minutes).
- Store state server-side as single-use. Do not accept a caller-supplied callback URL.
- Return only the GitLab authorization URL and expiry.

### 2. OAuth callback

`GET /v1/oauth/gitlab/callback?code=...&state=...`

Requirements:
- Validate and consume state exactly once; reject expired, missing, reused, or mismatched state.
- Exchange the authorization code server-to-server using the client secret.
- Fetch the authenticated GitLab account identity from GitLab; do not trust a user ID or username supplied by the app.
- Encrypt the access token before persistence; store it associated with the Firebase UID, provider, GitLab account ID, granted scopes, and timestamps.
- Never return access or refresh tokens to the browser/app. Redirect to a fixed app deep link containing only a success/failure result and opaque connection reference.
- Do not log query strings, authorization codes, tokens, or secrets.

### 3. Connection status and disconnect

- `GET /v1/providers/gitlab/connection`: authenticated user only; return connected state, account username/display name, granted scopes, and expiry/health metadata only.
- `DELETE /v1/providers/gitlab/connection`: authenticated user only; revoke the token with GitLab where supported, then delete encrypted credentials and associated connection metadata.
- A user must never read, overwrite, or disconnect another user's connection.

## Flutter behavior

- Show “Conectar GitLab” when no connection exists.
- Open the authorization URL in the system browser after the authenticated start request.
- Handle the fixed app deep link, then refresh connection status from the server.
- Show the GitLab account identity and a “Desconectar” action after success.
- Never ask users to paste their GitLab password, personal access token, OAuth client secret, or raw access token into OmniStudio.
- Do not show GitHub/Bitbucket/Azure/Gitea as connectable until their adapters and OAuth flows are implemented and tested.

## Before enabling repository creation

- Implement the approval preview, one-time approval record, exact-payload hash, idempotency key, and audit trail described in `SARA_REPOSITORY_APPROVAL_SPEC.md`.
- Require an explicit final approval for each repository creation request.
- Test invalid/expired/replayed state, callback CSRF, wrong Firebase user, token encryption, disconnect, insufficient scopes, and provider API failures.
- Do not report a connection as active until the server confirms it.
