BEGIN;
SET LOCAL lock_timeout = '3s';
ALTER TABLE chats ADD COLUMN IF NOT EXISTS saved_owner uuid REFERENCES users(id) ON DELETE CASCADE;
CREATE UNIQUE INDEX IF NOT EXISTS chats_saved_owner_unique ON chats(saved_owner);
COMMIT;
