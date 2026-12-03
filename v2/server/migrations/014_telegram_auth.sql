ALTER TABLE users ADD COLUMN IF NOT EXISTS telegram_id bigint;
CREATE UNIQUE INDEX IF NOT EXISTS users_telegram_identity ON users(telegram_id) WHERE telegram_id IS NOT NULL;
CREATE TABLE IF NOT EXISTS telegram_login_challenges (
    start_id text PRIMARY KEY,
    ticket_hash text NOT NULL UNIQUE,
    telegram_id bigint,
    expires_at timestamptz NOT NULL,
    attempts integer NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 5),
    deliveries integer NOT NULL DEFAULT 0 CHECK (deliveries BETWEEN 0 AND 3)
);
CREATE INDEX IF NOT EXISTS telegram_challenges_expiry ON telegram_login_challenges(expires_at);
