# AI Agent Ultimate integration

## Flutter client

The Sara IA screen calls the authenticated Cloudflare Worker endpoint through
`AiAgentRepository`. The Firebase ID token is fetched just before each request
and sent as an Authorization Bearer token. The token is not persisted and the
client does not send a UID or a caller-selected database path.

The endpoint can be overridden per build without editing source:

```bash
flutter build apk --dart-define=AI_AGENT_ENDPOINT=https://YOUR-WORKER.workers.dev/v1/chat
```

The default endpoint remains the currently configured AI Agent Ultimate Worker.

## Response contract

The client accepts the following server fields:

- `answer`: assistant response shown in the chat.
- `execution`: server-reported state such as `model_only`,
  `tool_executed`, or `not_executed`.
- `provider`: model provider label.
- `tools_executed`: tool names reported by the server.
- `tool_result`: structured server result retained in the response model;
  it is not printed as raw JSON in the chat.
- HTTP 202 with `status: approval_required`: displayed as a request that was
  stopped for explicit authorization. The app does not claim the action ran.

The UI only displays a tool-completion note when the server explicitly reports
`execution: tool_executed` and supplies tool names. It never infers execution
from the user's prompt.

## Read-only data tools from AI Agent Ultimate PR #4

The referenced backend pull request proposes these Firebase read-only tools:

- `firebase_get_my_profile`
- `firebase_list_my_posts`
- `firebase_get_my_preferences`

The backend must verify the Firebase ID token, derive the UID from that verified
identity, enforce the corresponding read permission, forward the Firebase token
to Realtime Database Security Rules, and project an allowlist of fields before
returning data. The Flutter app must not pass a UID or arbitrary Firebase path.

The PR is a draft and is not deployed. Adding client response handling here does
not activate these tools on the Worker. They become available only after the
backend implementation is reviewed, merged/deployed, and its Firebase paths and
rules are verified against the actual application schema.

The PR description also mentions a Supabase device read, but the inspected
registry in that PR does not currently register a Supabase device tool. This
Flutter integration therefore does not claim that Supabase device queries work.

## Security boundary

- Firebase Authentication remains the source of application identity.
- No Supabase service-role key, Cloudflare token, or other server secret belongs
  in Flutter source, app assets, or build-time Dart defines.
- The Worker is responsible for authorization and tool execution.
- The current client only sends chat prompts; it does not expose write tools.
- Sensitive operations must be stopped server-side and require an explicit
  approval flow before any future execution support is added.
- A successful Flutter build or test does not prove that the Worker is deployed
  or that Firebase/Supabase connectivity is configured.


## Sara credential API planner (review-only)

The chat now recognizes a conservative set of explicit phrases such as
"consulta mis datos", "utiliza mi API", and "entra a mi cuenta". For these
requests, the app loads only the signed-in user's credential metadata
(credential ID, label, and HTTPS origin), lets the user select a saved
credential, and asks for the exact endpoint, HTTP method, authentication
scheme, and optional JSON body.

The planner then displays a request summary. It does **not** send the request
to the API, decrypt credentials, or pass any secret to the model. Other chat
messages continue through the normal AI Agent Ultimate chat endpoint.

### Why execution is disabled in Sara chat

Credential API execution must remain disabled in this chat flow until the
Worker has a production-grade egress control that prevents DNS rebinding and
private/reserved IP destinations, and that control has been tested. A
short-lived approval token protects against request substitution and replay,
but does not by itself make arbitrary outbound destinations safe.

The separate manual executor screen is not replaced by this review-only
planner. No autonomous API execution, website browser automation, deployment,
or APK/device validation is claimed.
