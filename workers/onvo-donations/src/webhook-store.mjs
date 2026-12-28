const MAX_EVENT_JSON = 16 * 1024;

function safeEventSummary(event) {
  const object = event?.data?.object ?? {};
  return JSON.stringify({
    id: event.id, type: event.type, mode: event.mode, accountId: event.accountId,
    objectType: object.object ?? null, objectId: object.id ?? null,
    status: object.status ?? null, amount: Number.isSafeInteger(object.amount) ? object.amount : null,
    currency: typeof object.currency === 'string' ? object.currency : null,
    paymentIntentId: typeof object.paymentIntentId === 'string' ? object.paymentIntentId : null,
  });
}

/**
 * D1-backed, retry-safe webhook persistence. The event ID, not delivery or
 * attempt ID, is the idempotency key. A failed processing attempt remains
 * retryable; a processed event is acknowledged as a duplicate.
 */
export async function persistOnvoWebhookEvent(db, event, validated, now = Date.now()) {
  if (!db || typeof db.prepare !== 'function' || !validated?.ok ||
      typeof event?.id !== 'string' || typeof event?.type !== 'string') throw new Error('invalid_webhook_store_context');
  const summary = safeEventSummary(event);
  if (summary.length > MAX_EVENT_JSON) throw new Error('webhook_summary_too_large');
  const timestamp = Math.floor(now);
  await db.prepare(`
    INSERT INTO onvo_webhook_inbox (event_id, event_type, mode, payload_json, status, received_at, updated_at)
    VALUES (?, ?, ?, ?, 'received', ?, ?)
    ON CONFLICT(event_id) DO NOTHING
  `).bind(event.id, event.type, event.mode, summary, timestamp, timestamp).run();
  const row = await db.prepare('SELECT status FROM onvo_webhook_inbox WHERE event_id = ? LIMIT 1').bind(event.id).first();
  if (!row) throw new Error('webhook_event_not_persisted');
  if (row.status === 'processed') return { duplicate: true };
  if (row.status === 'processing') throw new Error('webhook_event_processing');
  const claim = await db.prepare(`UPDATE onvo_webhook_inbox SET status = 'processing', updated_at = ? WHERE event_id = ? AND (status IN ('received', 'retry') OR (status = 'processing' AND updated_at < ?))`).bind(timestamp, event.id, timestamp - 60).run();
  if (claim?.meta?.changes !== 1) {
    const latest = await db.prepare('SELECT status FROM onvo_webhook_inbox WHERE event_id = ? LIMIT 1').bind(event.id).first();
    if (latest?.status === 'processed') return { duplicate: true };
    throw new Error('webhook_event_claim_failed');
  }
  try {
    const object = event.data.object;
    if (event.type === 'payment_intent.succeeded') {
      if (object?.status !== 'succeeded' || typeof object.id !== 'string' || !Number.isSafeInteger(object.amount) || !['CRC', 'USD'].includes(object.currency)) throw new Error('invalid_success_event');
      const update = await db.prepare(`
        UPDATE onvo_donations SET status = 'succeeded', updated_at = ?
        WHERE provider_intent_id = ? AND amount_minor = ? AND currency = ? AND status IN ('pending', 'unknown', 'reserved')
      `).bind(timestamp, object.id, object.amount, object.currency).run();
      if (update?.meta?.changes !== 1) {
        const existing = await db.prepare('SELECT status, amount_minor, currency FROM onvo_donations WHERE provider_intent_id = ? LIMIT 1').bind(object.id).first();
        if (existing?.status !== 'succeeded' || existing.amount_minor !== object.amount || existing.currency !== object.currency) throw new Error('donation_success_reconciliation_failed');
      }
    } else if (event.type === 'payment_intent.payment_failed') {
      if (typeof object?.id !== 'string') throw new Error('invalid_failed_event');
      await db.prepare(`UPDATE onvo_donations SET status = 'failed', updated_at = ? WHERE provider_intent_id = ? AND status IN ('pending', 'unknown')`).bind(timestamp, object.id).run();
    }
    // Refunds, disputes, payouts and unknown event types remain in the durable
    // inbox for reconciliation; never infer a payout from a payment success.
    await db.prepare(`UPDATE onvo_webhook_inbox SET status = 'processed', processed_at = ?, updated_at = ? WHERE event_id = ? AND status = 'processing'`).bind(timestamp, timestamp, event.id).run();
    return { duplicate: false };
  } catch (error) {
    await db.prepare(`UPDATE onvo_webhook_inbox SET status = 'retry', updated_at = ? WHERE event_id = ? AND status = 'processing'`).bind(timestamp, event.id).run();
    throw error;
  }
}