ALTER TABLE users ADD COLUMN IF NOT EXISTS birthday_md text CHECK(birthday_md ~ '^[0-9]{2}-[0-9]{2}$');
ALTER TABLE users ADD COLUMN IF NOT EXISTS birthday_shared boolean NOT NULL DEFAULT false;
ALTER TABLE stories ADD COLUMN IF NOT EXISTS archived boolean NOT NULL DEFAULT false;
ALTER TABLE stories ADD COLUMN IF NOT EXISTS featured boolean NOT NULL DEFAULT false;
CREATE TABLE IF NOT EXISTS story_questions (
 story_id uuid PRIMARY KEY REFERENCES stories(id) ON DELETE CASCADE,
 prompt text NOT NULL CHECK(char_length(prompt) BETWEEN 1 AND 120)
);
CREATE TABLE IF NOT EXISTS story_answers (
 story_id uuid REFERENCES story_questions(story_id) ON DELETE CASCADE,
 author_id uuid REFERENCES users(id) ON DELETE CASCADE,
 answer text NOT NULL CHECK(char_length(answer) BETWEEN 1 AND 300),
 PRIMARY KEY(story_id,author_id)
);
CREATE TABLE IF NOT EXISTS account_login_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 device_name text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS account_login_events_idx ON account_login_events(user_id,created_at DESC);
