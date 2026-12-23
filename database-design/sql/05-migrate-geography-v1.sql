-- ============================================================================
-- Hamoola Central Database — Geography v1 Idempotent Phased Migration
-- Safe Upgrade Sequence (Roadmap Section 8.A):
--   1) geo_import_batches & spatial helper first
--   2) Nullable / default-backed columns added safely
--   3) Backfill & Sana'a coordinate fix + selective Verified promotion
--   4) Programmatic NULL audit before SET NOT NULL + constraints & indexes
--   5) New tables (logistics_hubs, custom_location_suggestions, *_sources)
--   6) Cross-module updates (load_locations, load_publishing_snapshots)
--   7) Catalog version bumps
-- ============================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS postgis;

-- ----------------------------------------------------------------------------
-- Step 1: Helper Functions & Import Batches Registry
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION administration.fn_sync_geo_center_point()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.center_latitude IS NULL OR NEW.center_longitude IS NULL THEN
        NEW.center_point := NULL;
    ELSE
        NEW.center_point := ST_SetSRID(
            ST_MakePoint(NEW.center_longitude::double precision, NEW.center_latitude::double precision),
            4326
        )::geography;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TABLE IF NOT EXISTS administration.geo_import_batches (
    batch_id                uuid        NOT NULL DEFAULT gen_random_uuid(),
    source_name             text        NOT NULL,
    source_version          text        NOT NULL,
    license_code            text        NOT NULL,
    attribution_text        text        NOT NULL,
    scope_notes             text        NULL,
    records_affected_count  integer     NOT NULL DEFAULT 0,
    imported_by_actor_id    uuid        NULL,
    imported_at_utc         timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_geo_import_batches PRIMARY KEY (batch_id),
    CONSTRAINT chk_geo_import_batches_nonempty CHECK (
        btrim(source_name) <> ''
        AND btrim(source_version) <> ''
        AND btrim(license_code) <> ''
        AND btrim(attribution_text) <> ''
    ),
    CONSTRAINT chk_geo_import_batches_count CHECK (records_affected_count >= 0)
);

-- ----------------------------------------------------------------------------
-- Step 2: Add New Columns Safetly (Nullable / Default-Backed First)
-- ----------------------------------------------------------------------------
ALTER TABLE administration.countries
    ADD COLUMN IF NOT EXISTS primary_region_label_ar   text NULL,
    ADD COLUMN IF NOT EXISTS primary_region_label_en   text NULL,
    ADD COLUMN IF NOT EXISTS secondary_region_label_ar text NULL,
    ADD COLUMN IF NOT EXISTS secondary_region_label_en text NULL,
    ADD COLUMN IF NOT EXISTS boundary_geom             geometry(MultiPolygon, 4326) NULL,
    ADD COLUMN IF NOT EXISTS boundary_quality          text NOT NULL DEFAULT 'None',
    ADD COLUMN IF NOT EXISTS boundary_import_batch_id  uuid NULL,
    ADD COLUMN IF NOT EXISTS boundary_updated_at_utc   timestamptz NULL,
    ADD COLUMN IF NOT EXISTS data_source               text NOT NULL DEFAULT 'Manual',
    ADD COLUMN IF NOT EXISTS verification_status       text NOT NULL DEFAULT 'NeedsReview',
    ADD COLUMN IF NOT EXISTS verification_notes        text NULL;

ALTER TABLE administration.regions
    ADD COLUMN IF NOT EXISTS parent_region_id          uuid NULL,
    ADD COLUMN IF NOT EXISTS admin_level               smallint NOT NULL DEFAULT 1,
    ADD COLUMN IF NOT EXISTS parent_admin_level        smallint NULL,
    ADD COLUMN IF NOT EXISTS boundary_geom             geometry(MultiPolygon, 4326) NULL,
    ADD COLUMN IF NOT EXISTS boundary_quality          text NOT NULL DEFAULT 'None',
    ADD COLUMN IF NOT EXISTS boundary_import_batch_id  uuid NULL,
    ADD COLUMN IF NOT EXISTS boundary_updated_at_utc   timestamptz NULL,
    ADD COLUMN IF NOT EXISTS data_source               text NOT NULL DEFAULT 'Manual',
    ADD COLUMN IF NOT EXISTS verification_status       text NOT NULL DEFAULT 'NeedsReview',
    ADD COLUMN IF NOT EXISTS verification_notes        text NULL;

ALTER TABLE administration.cities
    ADD COLUMN IF NOT EXISTS settlement_kind           text NOT NULL DEFAULT 'City',
    ADD COLUMN IF NOT EXISTS center_point              geography(Point, 4326) NULL,
    ADD COLUMN IF NOT EXISTS data_source               text NOT NULL DEFAULT 'Manual',
    ADD COLUMN IF NOT EXISTS verification_status       text NOT NULL DEFAULT 'NeedsReview',
    ADD COLUMN IF NOT EXISTS verification_notes        text NULL;

ALTER TABLE administration.districts
    ADD COLUMN IF NOT EXISTS local_unit_kind           text NOT NULL DEFAULT 'Neighborhood',
    ADD COLUMN IF NOT EXISTS center_point              geography(Point, 4326) NULL,
    ADD COLUMN IF NOT EXISTS data_source               text NOT NULL DEFAULT 'Manual',
    ADD COLUMN IF NOT EXISTS verification_status       text NOT NULL DEFAULT 'NeedsReview',
    ADD COLUMN IF NOT EXISTS verification_notes        text NULL;

-- ----------------------------------------------------------------------------
-- Step 3: Controlled Backfill & Cleanup of Seeded vs Experimental Data
-- ----------------------------------------------------------------------------

-- 3.1 Countries labels & baseline verification
UPDATE administration.countries
SET primary_region_label_ar   = COALESCE(primary_region_label_ar, CASE iso_alpha2 WHEN 'YE' THEN 'المحافظة' WHEN 'SA' THEN 'المنطقة' WHEN 'AE' THEN 'الإمارة' ELSE 'المنطقة الإدارية' END),
    primary_region_label_en   = COALESCE(primary_region_label_en, CASE iso_alpha2 WHEN 'YE' THEN 'Governorate' WHEN 'SA' THEN 'Region' WHEN 'AE' THEN 'Emirate' ELSE 'Administrative Region' END),
    secondary_region_label_ar = CASE WHEN iso_alpha2 IN ('YE', 'SA') AND secondary_region_label_ar IS NULL THEN CASE iso_alpha2 WHEN 'YE' THEN 'المديرية' ELSE 'المحافظة' END ELSE secondary_region_label_ar END,
    secondary_region_label_en = CASE WHEN iso_alpha2 IN ('YE', 'SA') AND secondary_region_label_en IS NULL THEN CASE iso_alpha2 WHEN 'YE' THEN 'District' ELSE 'Governorate' END ELSE secondary_region_label_en END,
    data_source               = 'Manual',
    verification_status       = CASE WHEN iso_alpha2 IN ('YE', 'SA', 'AE') THEN 'Verified' ELSE verification_status END
WHERE primary_region_label_ar IS NULL OR primary_region_label_en IS NULL OR iso_alpha2 IN ('YE', 'SA', 'AE');

-- 3.2 Regions hierarchy & seeded verification
UPDATE administration.regions
SET admin_level         = 1,
    parent_region_id    = NULL,
    parent_admin_level  = NULL,
    data_source         = 'Manual',
    verification_status = CASE
        WHEN region_id IN (
            '20000000-0000-0000-0000-000000000001',
            '20000000-0000-0000-0000-000000000002',
            '20000000-0000-0000-0000-000000000003',
            '20000000-0000-0000-0000-000000000004'
        ) THEN 'Verified'
        ELSE verification_status
    END;

-- 3.3 Restore Sana'a & Aden baseline coordinates & segregate baseline seeds vs experimental test rows
UPDATE administration.cities
SET center_latitude    = 15.369445,
    center_longitude   = 44.191006,
    geofence_radius_km = 20.00
WHERE city_id = '30000000-0000-0000-0000-000000000001';

UPDATE administration.cities
SET center_latitude    = 12.785497,
    center_longitude   = 45.018654,
    geofence_radius_km = 18.00
WHERE city_id = '30000000-0000-0000-0000-000000000002';

UPDATE administration.cities
SET settlement_kind = COALESCE(NULLIF(settlement_kind, ''), 'City'),
    center_point    = ST_SetSRID(ST_MakePoint(center_longitude::double precision, center_latitude::double precision), 4326)::geography,
    data_source     = 'Manual',
    verification_status = CASE
        WHEN city_id IN (
            '30000000-0000-0000-0000-000000000001',
            '30000000-0000-0000-0000-000000000091',
            '30000000-0000-0000-0000-000000000002',
            '30000000-0000-0000-0000-000000000092',
            '30000000-0000-0000-0000-000000000003',
            '30000000-0000-0000-0000-000000000093',
            '30000000-0000-0000-0000-000000000004',
            '30000000-0000-0000-0000-000000000094'
        ) THEN 'Verified'
        ELSE 'NeedsReview'
    END,
    is_active = CASE
        WHEN city_id IN (
            '01a28180-fce7-7605-9a35-ec4633515161',
            '01a28227-9d12-7deb-9cfa-85e73b639bfd',
            '01a283f9-d112-7afa-8e74-29b805a6967b'
        ) THEN false
        ELSE is_active
    END,
    verification_notes = CASE
        WHEN city_id IN (
            '01a28180-fce7-7605-9a35-ec4633515161',
            '01a28227-9d12-7deb-9cfa-85e73b639bfd',
            '01a283f9-d112-7afa-8e74-29b805a6967b'
        ) THEN 'Segregated experimental row during Geography v1 migration.'
        ELSE verification_notes
    END;

-- 3.4 Populate Districts center_point & baseline verification
UPDATE administration.districts
SET local_unit_kind = COALESCE(NULLIF(local_unit_kind, ''), 'Neighborhood'),
    center_point    = CASE
        WHEN center_latitude IS NOT NULL AND center_longitude IS NOT NULL
        THEN ST_SetSRID(ST_MakePoint(center_longitude::double precision, center_latitude::double precision), 4326)::geography
        ELSE NULL
    END,
    data_source     = 'Manual',
    verification_status = CASE
        WHEN district_id IN (
            '40000000-0000-0000-0000-000000000001',
            '40000000-0000-0000-0000-000000000091',
            '40000000-0000-0000-0000-000000000002',
            '40000000-0000-0000-0000-000000000003',
            '40000000-0000-0000-0000-000000000092'
        ) THEN 'Verified'
        ELSE 'NeedsReview'
    END;

-- ----------------------------------------------------------------------------
-- Step 4: Programmatic Verification Gate Before Imposing NOT NULL
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_missing_country_labels integer;
    v_missing_city_points    integer;
BEGIN
    SELECT COUNT(*) INTO v_missing_country_labels
    FROM administration.countries
    WHERE primary_region_label_ar IS NULL OR btrim(primary_region_label_ar) = ''
       OR primary_region_label_en IS NULL OR btrim(primary_region_label_en) = '';

    IF v_missing_country_labels > 0 THEN
        RAISE EXCEPTION 'Backfill failed: % country rows still missing primary_region_label.', v_missing_country_labels;
    END IF;

    SELECT COUNT(*) INTO v_missing_city_points
    FROM administration.cities
    WHERE center_point IS NULL;

    IF v_missing_city_points > 0 THEN
        RAISE EXCEPTION 'Backfill failed: % city rows still have NULL center_point.', v_missing_city_points;
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- Step 5: Enforce NOT NULL, Composite FKs, Checks, Triggers & Indexes
-- ----------------------------------------------------------------------------
ALTER TABLE administration.countries
    ALTER COLUMN primary_region_label_ar SET NOT NULL,
    ALTER COLUMN primary_region_label_en SET NOT NULL;

ALTER TABLE administration.cities
    ALTER COLUMN center_point SET NOT NULL;

DO $$
BEGIN
    -- Countries constraints
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_countries_boundary_batch') THEN
        ALTER TABLE administration.countries
            ADD CONSTRAINT fk_countries_boundary_batch FOREIGN KEY (boundary_import_batch_id)
                REFERENCES administration.geo_import_batches (batch_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_countries_primary_labels_nonempty') THEN
        ALTER TABLE administration.countries
            ADD CONSTRAINT chk_countries_primary_labels_nonempty CHECK (
                btrim(primary_region_label_ar) <> '' AND btrim(primary_region_label_en) <> ''
            );
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_countries_secondary_labels_pair') THEN
        ALTER TABLE administration.countries
            ADD CONSTRAINT chk_countries_secondary_labels_pair CHECK (
                (secondary_region_label_ar IS NULL AND secondary_region_label_en IS NULL)
                OR
                (
                    secondary_region_label_ar IS NOT NULL AND secondary_region_label_en IS NOT NULL
                    AND btrim(secondary_region_label_ar) <> '' AND btrim(secondary_region_label_en) <> ''
                )
            );
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_countries_data_source') THEN
        ALTER TABLE administration.countries
            ADD CONSTRAINT chk_countries_data_source CHECK (data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_countries_verification_status') THEN
        ALTER TABLE administration.countries
            ADD CONSTRAINT chk_countries_verification_status CHECK (verification_status IN ('Draft', 'NeedsReview', 'Verified'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_countries_boundary_quality') THEN
        ALTER TABLE administration.countries
            ADD CONSTRAINT chk_countries_boundary_quality CHECK (boundary_quality IN ('None', 'Approximate', 'Exact'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_countries_boundary_quality_sync') THEN
        ALTER TABLE administration.countries
            ADD CONSTRAINT chk_countries_boundary_quality_sync CHECK (
                (boundary_quality = 'None' AND boundary_geom IS NULL AND boundary_import_batch_id IS NULL)
                OR (boundary_quality IN ('Approximate', 'Exact') AND boundary_geom IS NOT NULL)
            );
    END IF;

    -- Regions unique keys & composite hierarchy FK
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'uq_regions_id_country') THEN
        ALTER TABLE administration.regions
            ADD CONSTRAINT uq_regions_id_country UNIQUE (region_id, country_id);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'uq_regions_id_country_level') THEN
        ALTER TABLE administration.regions
            ADD CONSTRAINT uq_regions_id_country_level UNIQUE (region_id, country_id, admin_level);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_regions_parent_same_country_l1') THEN
        ALTER TABLE administration.regions
            ADD CONSTRAINT fk_regions_parent_same_country_l1 FOREIGN KEY (parent_region_id, country_id, parent_admin_level)
                REFERENCES administration.regions (region_id, country_id, admin_level) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_regions_boundary_batch') THEN
        ALTER TABLE administration.regions
            ADD CONSTRAINT fk_regions_boundary_batch FOREIGN KEY (boundary_import_batch_id)
                REFERENCES administration.geo_import_batches (batch_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_regions_level_hierarchy') THEN
        ALTER TABLE administration.regions
            ADD CONSTRAINT chk_regions_level_hierarchy CHECK (
                (admin_level = 1 AND parent_region_id IS NULL AND parent_admin_level IS NULL)
                OR (admin_level = 2 AND parent_region_id IS NOT NULL AND parent_admin_level = 1 AND parent_region_id <> region_id)
            );
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_regions_data_source') THEN
        ALTER TABLE administration.regions
            ADD CONSTRAINT chk_regions_data_source CHECK (data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_regions_verification_status') THEN
        ALTER TABLE administration.regions
            ADD CONSTRAINT chk_regions_verification_status CHECK (verification_status IN ('Draft', 'NeedsReview', 'Verified'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_regions_boundary_quality') THEN
        ALTER TABLE administration.regions
            ADD CONSTRAINT chk_regions_boundary_quality CHECK (boundary_quality IN ('None', 'Approximate', 'Exact'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_regions_boundary_quality_sync') THEN
        ALTER TABLE administration.regions
            ADD CONSTRAINT chk_regions_boundary_quality_sync CHECK (
                (boundary_quality = 'None' AND boundary_geom IS NULL AND boundary_import_batch_id IS NULL)
                OR (boundary_quality IN ('Approximate', 'Exact') AND boundary_geom IS NOT NULL)
            );
    END IF;

    -- Cities constraints
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'uq_cities_id_region') THEN
        ALTER TABLE administration.cities
            ADD CONSTRAINT uq_cities_id_region UNIQUE (city_id, region_id);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_cities_settlement_kind') THEN
        ALTER TABLE administration.cities
            ADD CONSTRAINT chk_cities_settlement_kind CHECK (settlement_kind IN ('City', 'TownOrVillage'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_cities_data_source') THEN
        ALTER TABLE administration.cities
            ADD CONSTRAINT chk_cities_data_source CHECK (data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_cities_verification_status') THEN
        ALTER TABLE administration.cities
            ADD CONSTRAINT chk_cities_verification_status CHECK (verification_status IN ('Draft', 'NeedsReview', 'Verified'));
    END IF;

    -- Districts constraints
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'uq_districts_id_city') THEN
        ALTER TABLE administration.districts
            ADD CONSTRAINT uq_districts_id_city UNIQUE (district_id, city_id);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_districts_local_unit_kind') THEN
        ALTER TABLE administration.districts
            ADD CONSTRAINT chk_districts_local_unit_kind CHECK (local_unit_kind IN ('Neighborhood', 'UzlahOrSector'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_districts_data_source') THEN
        ALTER TABLE administration.districts
            ADD CONSTRAINT chk_districts_data_source CHECK (data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_districts_verification_status') THEN
        ALTER TABLE administration.districts
            ADD CONSTRAINT chk_districts_verification_status CHECK (verification_status IN ('Draft', 'NeedsReview', 'Verified'));
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS ix_countries_boundary_geom
    ON administration.countries USING GIST (boundary_geom) WHERE boundary_geom IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_regions_hierarchy
    ON administration.regions (country_id, admin_level, parent_region_id, is_active, sort_order);
CREATE INDEX IF NOT EXISTS ix_regions_boundary_geom
    ON administration.regions USING GIST (boundary_geom) WHERE boundary_geom IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_cities_center_point
    ON administration.cities USING GIST (center_point);
CREATE INDEX IF NOT EXISTS ix_districts_center_point
    ON administration.districts USING GIST (center_point) WHERE center_point IS NOT NULL;

DROP TRIGGER IF EXISTS trg_cities_sync_point ON administration.cities;
CREATE TRIGGER trg_cities_sync_point
    BEFORE INSERT OR UPDATE OF center_latitude, center_longitude ON administration.cities
    FOR EACH ROW EXECUTE FUNCTION administration.fn_sync_geo_center_point();

DROP TRIGGER IF EXISTS trg_districts_sync_point ON administration.districts;
CREATE TRIGGER trg_districts_sync_point
    BEFORE INSERT OR UPDATE OF center_latitude, center_longitude ON administration.districts
    FOR EACH ROW EXECUTE FUNCTION administration.fn_sync_geo_center_point();

-- ----------------------------------------------------------------------------
-- Step 6: New Reference & Suggestion Tables
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION administration.fn_guard_non_other_city_link()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_city_id uuid;
    v_is_other boolean;
BEGIN
    IF TG_TABLE_NAME = 'logistics_hubs' THEN
        v_city_id := NEW.city_id;
    ELSIF TG_TABLE_NAME = 'custom_location_suggestions' THEN
        v_city_id := NEW.parent_city_id;
    END IF;

    IF v_city_id IS NOT NULL THEN
        SELECT c.is_other_option INTO v_is_other
        FROM administration.cities c
        WHERE c.city_id = v_city_id;

        IF v_is_other IS TRUE THEN
            RAISE EXCEPTION 'Cannot link %.% to a fallback Other City row (%).',
                TG_TABLE_SCHEMA, TG_TABLE_NAME, v_city_id;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TABLE IF NOT EXISTS administration.logistics_hubs (
    hub_id                  uuid                    NOT NULL DEFAULT gen_random_uuid(),
    region_id               uuid                    NOT NULL,
    city_id                 uuid                    NULL,
    hub_kind                text                    NOT NULL,
    name_ar                 text                    NOT NULL,
    name_en                 text                    NOT NULL,
    normalized_search_text  text                    NOT NULL,
    center_latitude         numeric(9,6)            NOT NULL,
    center_longitude        numeric(9,6)            NOT NULL,
    center_point            geography(Point, 4326)  NOT NULL,
    geofence_radius_km      numeric(6,2)            NOT NULL DEFAULT 5.00,
    sort_order              integer                 NOT NULL DEFAULT 0,
    is_active               boolean                 NOT NULL DEFAULT true,
    data_source             text                    NOT NULL DEFAULT 'Manual',
    verification_status     text                    NOT NULL DEFAULT 'NeedsReview',
    verification_notes      text                    NULL,
    created_at_utc          timestamptz             NOT NULL DEFAULT now(),
    updated_at_utc          timestamptz             NOT NULL DEFAULT now(),

    CONSTRAINT pk_logistics_hubs PRIMARY KEY (hub_id),
    CONSTRAINT fk_hubs_region FOREIGN KEY (region_id)
        REFERENCES administration.regions (region_id) ON DELETE RESTRICT,
    CONSTRAINT fk_hubs_city_region FOREIGN KEY (city_id, region_id)
        REFERENCES administration.cities (city_id, region_id) ON DELETE RESTRICT,
    CONSTRAINT chk_hubs_kind CHECK (hub_kind IN ('Port', 'BorderCrossing', 'IndustrialZone')),
    CONSTRAINT chk_hubs_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(normalized_search_text) <> ''),
    CONSTRAINT chk_hubs_geo_bounds CHECK (
        center_latitude BETWEEN -90 AND 90 AND center_longitude BETWEEN -180 AND 180 AND geofence_radius_km > 0
    ),
    CONSTRAINT chk_hubs_data_source CHECK (data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion')),
    CONSTRAINT chk_hubs_verification_status CHECK (verification_status IN ('Draft', 'NeedsReview', 'Verified'))
);

DROP TRIGGER IF EXISTS trg_hubs_sync_point ON administration.logistics_hubs;
CREATE TRIGGER trg_hubs_sync_point
    BEFORE INSERT OR UPDATE OF center_latitude, center_longitude ON administration.logistics_hubs
    FOR EACH ROW EXECUTE FUNCTION administration.fn_sync_geo_center_point();

DROP TRIGGER IF EXISTS trg_hubs_guard_non_other_city ON administration.logistics_hubs;
CREATE TRIGGER trg_hubs_guard_non_other_city
    BEFORE INSERT OR UPDATE OF city_id ON administration.logistics_hubs
    FOR EACH ROW EXECUTE FUNCTION administration.fn_guard_non_other_city_link();

CREATE INDEX IF NOT EXISTS ix_hubs_region_active ON administration.logistics_hubs (region_id, is_active, sort_order);
CREATE INDEX IF NOT EXISTS ix_hubs_city_active ON administration.logistics_hubs (city_id, is_active, sort_order) WHERE city_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_hubs_center_point ON administration.logistics_hubs USING GIST (center_point);
CREATE INDEX IF NOT EXISTS ix_hubs_search_trgm ON administration.logistics_hubs USING GIN (normalized_search_text gin_trgm_ops);

CREATE TABLE IF NOT EXISTS administration.custom_location_suggestions (
    suggestion_id                uuid                    NOT NULL DEFAULT gen_random_uuid(),
    country_id                   uuid                    NOT NULL,
    parent_region_id             uuid                    NOT NULL,
    parent_city_id               uuid                    NULL,
    target_level                 text                    NOT NULL,
    entered_name                 text                    NOT NULL,
    normalized_entered_name      text                    NOT NULL,
    coord_bucket                 text                    NOT NULL,
    sample_latitude              numeric(9,6)            NULL,
    sample_longitude             numeric(9,6)            NULL,
    sample_point                 geography(Point, 4326)  NULL,
    occurrence_count             integer                 NOT NULL DEFAULT 1,
    status                       text                    NOT NULL DEFAULT 'Pending',
    resolution_reason            text                    NULL,
    resolved_city_id             uuid                    NULL,
    resolved_district_id         uuid                    NULL,
    resolved_hub_id              uuid                    NULL,
    has_mixed_coord_availability boolean                 NOT NULL DEFAULT false,
    last_seen_at_utc             timestamptz             NOT NULL DEFAULT now(),
    resolved_by_actor_id         uuid                    NULL,
    resolved_at_utc              timestamptz             NULL,
    created_at_utc               timestamptz             NOT NULL DEFAULT now(),
    updated_at_utc               timestamptz             NOT NULL DEFAULT now(),

    CONSTRAINT pk_custom_location_suggestions PRIMARY KEY (suggestion_id),
    CONSTRAINT fk_cls_country FOREIGN KEY (country_id) REFERENCES administration.countries (country_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_region_country FOREIGN KEY (parent_region_id, country_id) REFERENCES administration.regions (region_id, country_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_city_region FOREIGN KEY (parent_city_id, parent_region_id) REFERENCES administration.cities (city_id, region_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_resolved_city FOREIGN KEY (resolved_city_id) REFERENCES administration.cities (city_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_resolved_district FOREIGN KEY (resolved_district_id) REFERENCES administration.districts (district_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_resolved_hub FOREIGN KEY (resolved_hub_id) REFERENCES administration.logistics_hubs (hub_id) ON DELETE RESTRICT,
    CONSTRAINT chk_cls_target_level CHECK (target_level IN ('City', 'District', 'LogisticsHub')),
    CONSTRAINT chk_cls_parent_by_level CHECK (
        (target_level = 'City' AND parent_city_id IS NULL)
        OR (target_level = 'District' AND parent_city_id IS NOT NULL)
        OR (target_level = 'LogisticsHub')
    ),
    CONSTRAINT chk_cls_names_nonempty CHECK (btrim(entered_name) <> '' AND btrim(normalized_entered_name) <> ''),
    CONSTRAINT chk_cls_coord_bucket CHECK (
        (coord_bucket = 'NONE' AND sample_latitude IS NULL AND sample_longitude IS NULL)
        OR (coord_bucket = 'GEO' AND sample_latitude IS NOT NULL AND sample_longitude IS NOT NULL AND sample_latitude BETWEEN -90 AND 90 AND sample_longitude BETWEEN -180 AND 180)
    ),
    CONSTRAINT chk_cls_occurrence_count CHECK (occurrence_count >= 1),
    CONSTRAINT chk_cls_status CHECK (status IN ('Pending', 'Promoted', 'Merged', 'Archived')),
    CONSTRAINT chk_cls_resolved_exclusive CHECK (
        (status IN ('Pending', 'Archived') AND resolved_city_id IS NULL AND resolved_district_id IS NULL AND resolved_hub_id IS NULL AND resolved_at_utc IS NULL)
        OR (status IN ('Promoted', 'Merged') AND resolved_at_utc IS NOT NULL AND num_nonnulls(resolved_city_id, resolved_district_id, resolved_hub_id) = 1)
    )
);

CREATE OR REPLACE FUNCTION administration.fn_sync_cls_sample_point()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.sample_latitude IS NULL OR NEW.sample_longitude IS NULL THEN
        NEW.sample_point := NULL;
    ELSE
        NEW.sample_point := ST_SetSRID(
            ST_MakePoint(NEW.sample_longitude::double precision, NEW.sample_latitude::double precision),
            4326
        )::geography;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_cls_sync_point ON administration.custom_location_suggestions;
CREATE TRIGGER trg_cls_sync_point
    BEFORE INSERT OR UPDATE OF sample_latitude, sample_longitude ON administration.custom_location_suggestions
    FOR EACH ROW EXECUTE FUNCTION administration.fn_sync_cls_sample_point();

DROP TRIGGER IF EXISTS trg_cls_guard_non_other_city ON administration.custom_location_suggestions;
CREATE TRIGGER trg_cls_guard_non_other_city
    BEFORE INSERT OR UPDATE OF parent_city_id ON administration.custom_location_suggestions
    FOR EACH ROW EXECUTE FUNCTION administration.fn_guard_non_other_city_link();

CREATE UNIQUE INDEX IF NOT EXISTS uq_cls_none_dedup
    ON administration.custom_location_suggestions (
        country_id, parent_region_id, parent_city_id, target_level, normalized_entered_name
    ) NULLS NOT DISTINCT
    WHERE status = 'Pending' AND coord_bucket = 'NONE';

CREATE INDEX IF NOT EXISTS ix_cls_pending_queue
    ON administration.custom_location_suggestions (status, occurrence_count DESC, last_seen_at_utc DESC);
CREATE INDEX IF NOT EXISTS ix_cls_geo_match
    ON administration.custom_location_suggestions USING GIST (sample_point)
    WHERE status = 'Pending' AND coord_bucket = 'GEO' AND sample_point IS NOT NULL;

CREATE TABLE IF NOT EXISTS administration.custom_location_suggestion_sources (
    source_load_location_id uuid        NOT NULL,
    target_level            text        NOT NULL,
    suggestion_id           uuid        NOT NULL,
    recorded_at_utc         timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_cls_sources PRIMARY KEY (source_load_location_id, target_level),
    CONSTRAINT fk_cls_sources_suggestion FOREIGN KEY (suggestion_id)
        REFERENCES administration.custom_location_suggestions (suggestion_id) ON DELETE CASCADE,
    CONSTRAINT chk_cls_sources_level CHECK (target_level IN ('City', 'District', 'LogisticsHub'))
);

CREATE INDEX IF NOT EXISTS ix_cls_sources_suggestion
    ON administration.custom_location_suggestion_sources (suggestion_id);

-- ----------------------------------------------------------------------------
-- Step 7: Cross-Module Updates (transport_requests & marketplace)
-- ----------------------------------------------------------------------------
ALTER TABLE transport_requests.load_locations
    ADD COLUMN IF NOT EXISTS logistics_hub_id uuid NULL;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_load_locations_logistics_hub') THEN
        ALTER TABLE transport_requests.load_locations
            ADD CONSTRAINT fk_load_locations_logistics_hub FOREIGN KEY (logistics_hub_id)
                REFERENCES administration.logistics_hubs (hub_id) ON DELETE RESTRICT;
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS ix_load_locations_hub_type
    ON transport_requests.load_locations (logistics_hub_id, location_type, load_id)
    WHERE logistics_hub_id IS NOT NULL;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'marketplace' AND table_name = 'load_publishing_snapshots'
    ) THEN
        ALTER TABLE marketplace.load_publishing_snapshots
            ALTER COLUMN origin_city_id DROP NOT NULL,
            ALTER COLUMN destination_city_id DROP NOT NULL,
            ADD COLUMN IF NOT EXISTS origin_logistics_hub_id uuid NULL,
            ADD COLUMN IF NOT EXISTS destination_logistics_hub_id uuid NULL;

        IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_lps_origin_hub') THEN
            ALTER TABLE marketplace.load_publishing_snapshots
                ADD CONSTRAINT fk_lps_origin_hub FOREIGN KEY (origin_logistics_hub_id)
                    REFERENCES administration.logistics_hubs (hub_id) ON DELETE RESTRICT;
        END IF;
        IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_lps_dest_hub') THEN
            ALTER TABLE marketplace.load_publishing_snapshots
                ADD CONSTRAINT fk_lps_dest_hub FOREIGN KEY (destination_logistics_hub_id)
                    REFERENCES administration.logistics_hubs (hub_id) ON DELETE RESTRICT;
        END IF;
        IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_lps_origin_location_ref') THEN
            ALTER TABLE marketplace.load_publishing_snapshots
                ADD CONSTRAINT chk_lps_origin_location_ref CHECK (
                    origin_city_id IS NOT NULL OR origin_logistics_hub_id IS NOT NULL
                );
        END IF;
        IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_lps_dest_location_ref') THEN
            ALTER TABLE marketplace.load_publishing_snapshots
                ADD CONSTRAINT chk_lps_dest_location_ref CHECK (
                    destination_city_id IS NOT NULL OR destination_logistics_hub_id IS NOT NULL
                );
        END IF;

        DROP INDEX IF EXISTS marketplace.ix_lps_market_filter;
        CREATE INDEX IF NOT EXISTS ix_lps_market_filter
            ON marketplace.load_publishing_snapshots (
                origin_city_id, destination_city_id, load_currency, truck_type_id, pickup_window_start_utc
            ) WHERE origin_city_id IS NOT NULL AND destination_city_id IS NOT NULL;

        CREATE INDEX IF NOT EXISTS ix_lps_hub_market_filter
            ON marketplace.load_publishing_snapshots (
                origin_logistics_hub_id, destination_logistics_hub_id, load_currency, truck_type_id, pickup_window_start_utc
            ) WHERE origin_logistics_hub_id IS NOT NULL OR destination_logistics_hub_id IS NOT NULL;

        CREATE INDEX IF NOT EXISTS ix_lps_region_market_filter
            ON marketplace.load_publishing_snapshots (
                origin_region_id, destination_region_id, load_currency, truck_type_id, pickup_window_start_utc
            );
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- Step 8: Register LOGISTICS_HUBS & Bump Geography Catalog Versions
-- ----------------------------------------------------------------------------
INSERT INTO administration.catalog_versions (catalog_key, current_version)
VALUES ('LOGISTICS_HUBS', 1)
ON CONFLICT (catalog_key) DO NOTHING;

UPDATE administration.catalog_versions
SET current_version = current_version + 1,
    updated_at_utc  = now()
WHERE catalog_key IN ('COUNTRIES', 'REGIONS', 'CITIES', 'DISTRICTS');

COMMIT;
