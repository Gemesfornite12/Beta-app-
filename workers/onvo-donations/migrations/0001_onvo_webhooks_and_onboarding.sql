CREATE TABLE IF NOT EXISTS onvo_webhook_inbox (
  event_id TEXT PRIMARY KEY NOT NULL,
  event_type TEXT NOT NULL,
  mode TEXT NOT NULL CHECK (mode = 'test'),
  payload_json TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('received', 'processing', 'retry', 'processed')),
  received_at INTEGER NOT NULL,
  processed_at INTEGER,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_onvo_webhook_inbox_status_received
  ON onvo_webhook_inbox(status, received_at);

CREATE TABLE IF NOT EXISTS onvo_host_onboarding_attempts (
  host_uid TEXT PRIMARY KEY NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('creating', 'created', 'needs_reconciliation')),
  connected_account_id TEXT UNIQUE,
  environment TEXT NOT NULL CHECK (environment = 'test'),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);