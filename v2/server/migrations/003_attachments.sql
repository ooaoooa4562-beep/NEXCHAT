BEGIN;
SET LOCAL lock_timeout = '5s';
CREATE TABLE IF NOT EXISTS message_attachments (
    message_id uuid PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE,
    ciphertext bytea NOT NULL CHECK (octet_length(ciphertext) BETWEEN 29 AND 8388636)
);
COMMIT;
