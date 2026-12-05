BEGIN;
SET LOCAL lock_timeout = '3s';
ALTER TABLE chats ADD COLUMN IF NOT EXISTS secret boolean NOT NULL DEFAULT false;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS delivered_at timestamptz;
CREATE INDEX IF NOT EXISTS chat_members_user_chat_idx ON chat_members(user_id,chat_id);
CREATE INDEX IF NOT EXISTS messages_visible_page_idx ON messages(chat_id,created_at DESC,id DESC) WHERE removed_at IS NULL;
COMMIT;
