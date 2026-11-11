# Sara Repository Approval System

## Status

Design specification for OmniStudio Flutter. This document does not claim that provider integrations or repository creation are implemented. GitLab is the first implementation target. Other providers must be added and tested independently.

## User flow

Sara must guide the user through one question at a time:

1. Ask: **"¿En qué plataforma quieres crear el repositorio?"** Show only providers that are connected and currently available.
2. Ask: **"¿Qué nombre tendrá el repositorio?"**
3. Ask: **"¿Será público o privado?"**
4. Ask: **"¿Quieres crear este mismo repositorio en todas las plataformas conectadas a la vez?"**
   - **Sí:** prepare one creation request per connected provider, and show the complete destination list.
   - **No:** prepare creation only on the platform selected in step 1.
5. Show a review screen with repository name, visibility, description (if supplied), and every destination platform/namespace. Do not execute writes on this screen.
6. Require an explicit **Aprobar** or **Rechazar** decision.
   - Rechazar cancels the entire pending request and creates nothing.
   - Aprobar authorizes only the exact displayed payload and destinations.
7. Execute provider writes and report each result separately. Never claim all succeeded if any provider failed. Do not silently retry an outcome-unknown write.

## Security requirements

- OAuth/API credentials are per-user, encrypted at rest, and never returned to the Flutter client.
- Use least-privilege provider scopes and validate the connected account and namespace before creating.
- The server creates a short-lived, one-time approval record bound to the user, provider destinations, repository name, visibility, and a canonical payload hash.
- The execution endpoint must reject missing, expired, reused, mismatched, or rejected approvals.
- Use idempotency keys for writes. Treat network timeouts after a provider write as an unknown outcome and require reconciliation before retrying.
- Keep an audit record of request, user decision, providers, provider response IDs/URLs, timestamps, and partial failures. Never log access tokens or secrets.
- Public/private visibility must be explicit; default to private if the user has not chosen, but still ask and display the choice.
- Creating across multiple providers is a separate, explicit choice. Never interpret "all platforms" as all providers on the internet; it means only providers connected to this user's account and listed on the review screen.

## Provider architecture

Use a provider adapter contract rather than provider-specific logic in the Flutter screen. Each adapter should expose capabilities and operations such as:
- connection status and authenticated account/namespace discovery;
- repository name and visibility validation;
- prepare/preview repository creation;
- create repository using the server-held credential;
- retrieve creation result and reconcile an unknown outcome.

Initial adapter: GitLab. Future adapters may include GitHub, Bitbucket, Azure DevOps, Gitea, and Forgejo, subject to API support, account authorization, and tests. A provider is not "supported" merely because its name appears in the UI.

## Implementation phases

1. Add GitLab repository creation behind server-side approval and idempotency.
2. Add the Flutter guided flow and approval/rejection UI, consuming the server API.
3. Add automated tests for cancel, approve, expired approval, duplicate request, private/public visibility, and partial multi-provider failures.
4. Add and verify each additional provider adapter separately.
5. Build the Android APK and verify the artifact before announcing availability.

## Explicit non-goals

- No automatic repository creation without a final user approval.
- No automatic public repository creation.
- No automatic push/deploy of application code as a side effect of repository creation.
- No claim of provider compatibility or successful deployment without an executed test and verifiable result.
