ALTER TABLE users ADD COLUMN IF NOT EXISTS emoji_status text NOT NULL DEFAULT '' CHECK(char_length(emoji_status)<=16);
CREATE TABLE IF NOT EXISTS story_close_friends (
 owner_id uuid REFERENCES users(id) ON DELETE CASCADE,
 friend_id uuid REFERENCES users(id) ON DELETE CASCADE,
 PRIMARY KEY(owner_id,friend_id), CHECK(owner_id<>friend_id)
);
ALTER TABLE stories DROP CONSTRAINT IF EXISTS stories_audience_check;
ALTER TABLE stories ADD CONSTRAINT stories_audience_check CHECK(audience IN ('chats','self','close'));
CREATE TABLE IF NOT EXISTS story_polls (
 story_id uuid PRIMARY KEY REFERENCES stories(id) ON DELETE CASCADE,
 question text NOT NULL CHECK(char_length(question) BETWEEN 1 AND 120),
 options text[] NOT NULL CHECK(cardinality(options) BETWEEN 2 AND 4)
);
CREATE TABLE IF NOT EXISTS story_votes (
 story_id uuid REFERENCES story_polls(story_id) ON DELETE CASCADE,
 voter_id uuid REFERENCES users(id) ON DELETE CASCADE,
 choice integer NOT NULL CHECK(choice BETWEEN 0 AND 3),
 PRIMARY KEY(story_id,voter_id)
);
