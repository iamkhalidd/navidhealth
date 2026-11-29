-- Admin staff: each admin has a role that limits which pages they can use,
-- and new admins join through a one-time invite link.

ALTER TABLE users ADD COLUMN admin_role text
  CHECK (admin_role IN ('super', 'support', 'finance', 'medical'));
UPDATE users SET admin_role = 'super' WHERE role = 'admin';
ALTER TABLE users ADD CONSTRAINT users_admin_role
  CHECK ((role = 'admin') = (admin_role IS NOT NULL));

CREATE TABLE admin_invites (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid        NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash  text        NOT NULL UNIQUE,
  invited_by  uuid        NOT NULL REFERENCES users(id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL,
  used_at     timestamptz
);
CREATE INDEX admin_invites_user ON admin_invites (user_id);

ALTER TYPE access_area ADD VALUE IF NOT EXISTS 'staff';
