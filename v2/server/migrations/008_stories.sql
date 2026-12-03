CREATE TABLE IF NOT EXISTS stories (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 kind text NOT NULL CHECK(kind IN ('text','photo','video')),
 caption text NOT NULL DEFAULT '' CHECK(char_length(caption)<=500),
 audience text NOT NULL CHECK(audience IN ('chats','self')),
 media bytea CHECK(octet_length(media)<=8388608),
 created_at timestamptz NOT NULL DEFAULT now(),
 expires_at timestamptz NOT NULL DEFAULT (now()+interval '24 hours'),
 CHECK((kind='text' AND media IS NULL) OR (kind<>'text' AND media IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS stories_owner_expiry_idx ON stories(user_id,expires_at);
CREATE INDEX IF NOT EXISTS stories_expiry_idx ON stories(expires_at);
CREATE TABLE IF NOT EXISTS story_views (
 story_id uuid REFERENCES stories(id) ON DELETE CASCADE,
 viewer_id uuid REFERENCES users(id) ON DELETE CASCADE,
 viewed_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(story_id,viewer_id)
);
CREATE TABLE IF NOT EXISTS story_reactions (
 story_id uuid REFERENCES stories(id) ON DELETE CASCADE,
 viewer_id uuid REFERENCES users(id) ON DELETE CASCADE,
 reaction text NOT NULL CHECK(reaction IN ('❤️','🔥','👍','😂','😍')),
 PRIMARY KEY(story_id,viewer_id)
);
CREATE TABLE IF NOT EXISTS story_reports (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 story_id uuid NOT NULL,
 reporter_id uuid REFERENCES users(id) ON DELETE CASCADE,
 owner_id uuid REFERENCES users(id) ON DELETE CASCADE,
 reason text NOT NULL CHECK(reason IN ('spam','harassment','other')),
 created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(story_id,reporter_id)
);
