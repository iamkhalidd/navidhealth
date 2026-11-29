-- Postgres can't drop an enum value; 'settings' and 'announcement' stay in access_area.
DROP TABLE IF EXISTS announcements;
DROP TABLE IF EXISTS platform_settings;
