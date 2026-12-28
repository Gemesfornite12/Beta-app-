import { handleOnvoWebhookRequest } from "./webhooks.mjs";
import { persistOnvoWebhookEvent } from "./webhook-store.mjs";

/** Adapter that connects the signed webhook boundary to the dedicated D1 inbox. */
export function handleOnvoWebhookRoute(request, env, options = {}) {
  return handleOnvoWebhookRequest(request, env, {
    ...options,
    persistEvent: (event, validated) => persistOnvoWebhookEvent(env.DONATIONS_DB, event, validated, options.now?.() ?? Date.now()),
  });
}