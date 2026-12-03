-- Bootstrap an empty database with the existing v2 schema. On a database
-- already provisioned for v2, start with 002. Each script is transactional.
BEGIN;
CREATE TABLE users (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    email text UNIQUE NOT NULL CHECK (email = lower(email)),
    username text UNIQUE NOT NULL CHECK (username ~ '^[a-z0-9_]{3,32}$'),
    password_hash text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    email_verified boolean NOT NULL DEFAULT false,
    e2ee_public_key text,
    first_name text NOT NULL DEFAULT '',
    last_name text NOT NULL DEFAULT '',
    bio text NOT NULL DEFAULT '',
    avatar text, cloud_password_hash text,
    avatar_visibility text NOT NULL DEFAULT 'chats' CHECK (avatar_visibility IN ('all','chats','none')),
    bio_visibility text NOT NULL DEFAULT 'chats' CHECK (bio_visibility IN ('all','chats','none')),
    message_permission text NOT NULL DEFAULT 'all' CHECK (message_permission IN ('all','chats','none'))
);
CREATE TABLE email_verifications (
    user_id uuid PRIMARY KEY REFERENCES users ON DELETE CASCADE,
    token_hash text UNIQUE NOT NULL, expires_at timestamptz NOT NULL
);
CREATE TABLE e2ee_devices (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
    encryption_key text NOT NULL, signing_key text NOT NULL, label text NOT NULL,
    state text NOT NULL CHECK (state IN ('pending','active','revoked')),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(user_id,encryption_key), UNIQUE(user_id,signing_key)
);
CREATE INDEX e2ee_devices_user_idx ON e2ee_devices(user_id,state);
CREATE TABLE sessions (
    token_hash text PRIMARY KEY, user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
    expires_at timestamptz NOT NULL, public_id uuid NOT NULL DEFAULT gen_random_uuid(),
    created_at timestamptz NOT NULL DEFAULT now(), device_name text NOT NULL DEFAULT 'NEXCHAT',
    e2ee_device_id uuid REFERENCES e2ee_devices ON DELETE SET NULL
);
CREATE UNIQUE INDEX session_public_id_idx ON sessions(public_id);
CREATE TABLE blocked_users (
    owner_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
    target_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
    PRIMARY KEY(owner_id,target_id), CHECK(owner_id <> target_id)
);
CREATE TABLE chats (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(), title text,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE chat_members (
    chat_id uuid NOT NULL REFERENCES chats ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE, PRIMARY KEY(chat_id,user_id)
);
CREATE TABLE messages (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(), chat_id uuid NOT NULL, sender_id uuid NOT NULL,
    body text NOT NULL CHECK(char_length(body) BETWEEN 1 AND 48000),
    created_at timestamptz NOT NULL DEFAULT now(), e2ee_nonce bytea,
    e2ee_sender_device uuid REFERENCES e2ee_devices, e2ee_message_id uuid,
    FOREIGN KEY(chat_id,sender_id) REFERENCES chat_members(chat_id,user_id)
);
CREATE INDEX messages_chat_time_idx ON messages(chat_id,created_at);
CREATE UNIQUE INDEX messages_e2ee_nonce_unique ON messages(chat_id,e2ee_nonce) WHERE e2ee_nonce IS NOT NULL;
CREATE UNIQUE INDEX e2ee_message_id_unique ON messages(chat_id,e2ee_message_id) WHERE e2ee_message_id IS NOT NULL;
COMMIT;
