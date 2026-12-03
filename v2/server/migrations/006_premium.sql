ALTER TABLE users ADD COLUMN IF NOT EXISTS premium_until timestamptz;
ALTER TABLE messages DROP CONSTRAINT IF EXISTS messages_body_check;
ALTER TABLE messages ADD CONSTRAINT messages_body_check CHECK(char_length(body) BETWEEN 1 AND 96000);
CREATE TABLE IF NOT EXISTS premium_auto_reply (user_id uuid REFERENCES users(id) ON DELETE CASCADE, chat_id uuid REFERENCES chats(id) ON DELETE CASCADE, last_reply_at timestamptz NOT NULL, PRIMARY KEY(user_id,chat_id));
