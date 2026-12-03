ALTER TABLE chats ADD COLUMN IF NOT EXISTS auto_delete_seconds integer NOT NULL DEFAULT 0 CHECK(auto_delete_seconds IN (0,86400,604800,2592000));
ALTER TABLE messages ADD COLUMN IF NOT EXISTS expires_at timestamptz;
CREATE INDEX IF NOT EXISTS messages_expiry_idx ON messages(expires_at) WHERE removed_at IS NULL AND expires_at IS NOT NULL;
