-- Admin: consults and payments pages.

-- Admin views and cancellations of consults in the access log.
ALTER TYPE access_area ADD VALUE IF NOT EXISTS 'consult';
