-- Migration 09: Add optional IANA time-zone metadata to public pickup locations.
-- Existing catalog rows remain NULL until reviewed and assigned in AdminWeb.

BEGIN;

ALTER TABLE administration.cities
    ADD COLUMN IF NOT EXISTS time_zone_id text NULL;

ALTER TABLE administration.cities
    DROP CONSTRAINT IF EXISTS chk_cities_time_zone_id;
ALTER TABLE administration.cities
    ADD CONSTRAINT chk_cities_time_zone_id CHECK (
        time_zone_id IS NULL
        OR (btrim(time_zone_id) <> '' AND length(btrim(time_zone_id)) <= 100)
    );

ALTER TABLE administration.logistics_hubs
    ADD COLUMN IF NOT EXISTS time_zone_id text NULL;

ALTER TABLE administration.logistics_hubs
    DROP CONSTRAINT IF EXISTS chk_hubs_time_zone_id;
ALTER TABLE administration.logistics_hubs
    ADD CONSTRAINT chk_hubs_time_zone_id CHECK (
        time_zone_id IS NULL
        OR (btrim(time_zone_id) <> '' AND length(btrim(time_zone_id)) <= 100)
    );

COMMIT;
