-- The 'staff' access_area value stays: Postgres can't drop an enum value.
DROP TABLE IF EXISTS admin_invites;
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_admin_role;
ALTER TABLE users DROP COLUMN IF EXISTS admin_role;
