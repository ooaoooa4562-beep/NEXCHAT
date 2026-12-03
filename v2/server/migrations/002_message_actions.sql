BEGIN;
SET LOCAL lock_timeout = '5s';
ALTER TABLE messages ADD COLUMN IF NOT EXISTS removed_at timestamptz;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS pinned boolean NOT NULL DEFAULT false;
CREATE TABLE IF NOT EXISTS message_preferences (
    message_id uuid NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    hidden boolean NOT NULL DEFAULT false,
    saved boolean NOT NULL DEFAULT false,
    PRIMARY KEY (message_id, user_id)
);
COMMIT;
