ALTER TABLE users ALTER COLUMN email DROP NOT NULL;
ALTER TABLE users ADD COLUMN IF NOT EXISTS phone text;
ALTER TABLE users ADD COLUMN IF NOT EXISTS phone_verified boolean NOT NULL DEFAULT false;
CREATE UNIQUE INDEX IF NOT EXISTS users_phone_unique ON users(phone) WHERE phone IS NOT NULL;
CREATE TABLE IF NOT EXISTS sms_registration (
 phone text PRIMARY KEY,
 ticket_hash text NOT NULL UNIQUE,
 username text NOT NULL,
 password_hash text NOT NULL,
 provider_sid text NOT NULL,
 expires_at timestamptz NOT NULL,
 attempts integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS sms_send_budget (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 phone_hash text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS sms_send_budget_time ON sms_send_budget(created_at);
