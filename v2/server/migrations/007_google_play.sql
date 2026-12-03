CREATE TABLE IF NOT EXISTS google_play_subscriptions (
 token_hash text PRIMARY KEY CHECK(length(token_hash)=64),
 user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 token_cipher bytea NOT NULL,
 expires_at timestamptz,
 checked_at timestamptz NOT NULL DEFAULT now(),
 active boolean NOT NULL DEFAULT false
);
CREATE INDEX IF NOT EXISTS google_play_user_idx ON google_play_subscriptions(user_id);
CREATE INDEX IF NOT EXISTS google_play_refresh_idx ON google_play_subscriptions(checked_at);
