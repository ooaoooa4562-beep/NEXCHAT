CREATE TABLE IF NOT EXISTS profile_tracks (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 title text NOT NULL CHECK(char_length(title) BETWEEN 1 AND 120), artist text NOT NULL CHECK(char_length(artist)<=120),
 audio bytea NOT NULL CHECK(octet_length(audio) BETWEEN 4 AND 8388608), created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS profile_tracks_owner_idx ON profile_tracks(user_id,created_at);
CREATE TABLE IF NOT EXISTS contact_preferences (
 owner_id uuid REFERENCES users(id) ON DELETE CASCADE, peer_id uuid REFERENCES users(id) ON DELETE CASCADE,
 alias text NOT NULL DEFAULT '' CHECK(char_length(alias)<=80), muted boolean NOT NULL DEFAULT false,
 hide_copy boolean NOT NULL DEFAULT false, PRIMARY KEY(owner_id,peer_id), CHECK(owner_id<>peer_id)
);
CREATE TABLE IF NOT EXISTS contact_reports (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), reporter_id uuid REFERENCES users(id) ON DELETE CASCADE,
 target_id uuid REFERENCES users(id) ON DELETE CASCADE, reason text NOT NULL CHECK(reason IN ('spam','harassment','other')),
 created_at timestamptz NOT NULL DEFAULT now(), CHECK(reporter_id<>target_id)
);
