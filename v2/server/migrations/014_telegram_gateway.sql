BEGIN;
SET LOCAL lock_timeout = '5s';
CREATE TABLE IF NOT EXISTS telegram_auth_challenges (
    phone text PRIMARY KEY,
    ticket_hash text NOT NULL UNIQUE,
    code_mac text NOT NULL,
    username text,
    password_hash text,
    user_id uuid REFERENCES users(id) ON DELETE CASCADE,
    expires_at timestamptz NOT NULL,
    attempts integer NOT NULL DEFAULT 0,
    delivered boolean NOT NULL DEFAULT false
);
CREATE TABLE IF NOT EXISTS telegram_auth_budget (
    phone_hash text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS telegram_auth_budget_time ON telegram_auth_budget(created_at);
COMMIT;
