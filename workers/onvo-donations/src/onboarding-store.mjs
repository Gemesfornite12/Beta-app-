/** D1 adapter for the per-host ONVO onboarding reservation and checkout mapping. */
export function createOnvoOnboardingRepository(db, now = () => Date.now()) {
  if (!db || typeof db.prepare !== 'function') throw new Error('onvo_d1_required');
  return {
    async reserve(hostUid) {
      const timestamp = Math.floor(now());
      const row = await db.prepare(`
        INSERT INTO onvo_host_onboarding_attempts (host_uid, status, environment, created_at, updated_at)
        VALUES (?, 'creating', 'test', ?, ?)
        ON CONFLICT(host_uid) DO NOTHING
        RETURNING host_uid
      `).bind(hostUid, timestamp, timestamp).first();
      return { created: Boolean(row) };
    },
    async save({ hostUid, connectedAccountId, environment, status }) {
      if (environment !== 'test' || !['pending_onboarding', 'awaiting_approval', 'active'].includes(status)) throw new Error('invalid_onvo_account_state');
      const timestamp = Math.floor(now());
      if (typeof db.batch !== 'function') throw new Error('onvo_d1_batch_required');
      const mappingStatus = status === 'active' ? 'active' : 'pending';
      const results = await db.batch([
        db.prepare(`
          UPDATE onvo_host_onboarding_attempts
          SET status = 'created', connected_account_id = ?, updated_at = ?
          WHERE host_uid = ? AND status = 'creating' AND environment = 'test'
        `).bind(connectedAccountId, timestamp, hostUid),
        db.prepare(`
          INSERT INTO onvo_host_connected_accounts (host_uid, connected_account_id, environment, status, updated_at)
          SELECT ?, ?, 'test', ?, ?
          WHERE EXISTS (
            SELECT 1 FROM onvo_host_onboarding_attempts
            WHERE host_uid = ? AND status = 'created' AND connected_account_id = ? AND environment = 'test'
          )
          ON CONFLICT(host_uid) DO UPDATE SET
            connected_account_id = excluded.connected_account_id,
            environment = excluded.environment,
            status = excluded.status,
            updated_at = excluded.updated_at
        `).bind(hostUid, connectedAccountId, mappingStatus, timestamp, hostUid, connectedAccountId),
      ]);
      if (results?.[0]?.meta?.changes !== 1 || results?.[1]?.meta?.changes !== 1) throw new Error('onvo_onboarding_reservation_lost');
    },
    async markNeedsReconciliation(hostUid) {
      await db.prepare(`UPDATE onvo_host_onboarding_attempts SET status = 'needs_reconciliation', updated_at = ? WHERE host_uid = ? AND status = 'creating'`).bind(Math.floor(now()), hostUid).run();
    },
  };
}

export async function refreshOnvoHostMapping(db, { hostUid, connectedAccountId, accountStatus, now = Date.now() }) {
  if (!db || typeof db.prepare !== 'function' || typeof hostUid !== 'string' || typeof connectedAccountId !== 'string') throw new Error('invalid_onvo_mapping');
  const mappingStatus = accountStatus === 'active' ? 'active' : ['pending_onboarding', 'awaiting_approval'].includes(accountStatus) ? 'pending' : 'disabled';
  await db.prepare(`UPDATE onvo_host_connected_accounts SET status = ?, updated_at = ? WHERE host_uid = ? AND connected_account_id = ? AND environment = 'test'`).bind(mappingStatus, Math.floor(now), hostUid, connectedAccountId).run();
  return mappingStatus;
}