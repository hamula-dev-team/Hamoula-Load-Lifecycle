-- ============================================================================
-- Hamoola Central Database Schema — Unified PH01 + Administration Catalogs DDL
-- Target Engine: PostgreSQL 18 + PostGIS + pg_trgm + pgcrypto
-- Total Tables: 34 (27 administration + 7 transport_requests)
-- Alignment: ADR-DB-001 (Cross-Schema FKs allowed only toward static catalogs)
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- 0. Schemas & Required Extensions
-- ----------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS administration;
CREATE SCHEMA IF NOT EXISTS transport_requests;

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS postgis;

-- ============================================================================
-- PART A: ADMINISTRATION SCHEMA (27 TABLES)
-- ============================================================================

-- 1. administration.catalog_versions
CREATE TABLE administration.catalog_versions (
    catalog_key     text        NOT NULL,
    current_version bigint      NOT NULL DEFAULT 1,
    updated_at_utc  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_catalog_versions PRIMARY KEY (catalog_key),
    CONSTRAINT chk_catalog_versions_positive CHECK (current_version >= 1)
);

-- Shared PostGIS Geography Point Helper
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

-- 2. administration.geo_import_batches (Ordered before countries/regions for FK integrity)
CREATE TABLE administration.geo_import_batches (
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

-- 3. administration.countries
CREATE TABLE administration.countries (
    country_id                  uuid                            NOT NULL DEFAULT gen_random_uuid(),
    iso_alpha2                  char(2)                         NOT NULL,
    iso_alpha3                  char(3)                         NOT NULL,
    dial_code                   text                            NOT NULL,
    name_ar                     text                            NOT NULL,
    name_en                     text                            NOT NULL,
    primary_region_label_ar     text                            NOT NULL,
    primary_region_label_en     text                            NOT NULL,
    secondary_region_label_ar   text                            NULL,
    secondary_region_label_en   text                            NULL,
    boundary_geom               geometry(MultiPolygon, 4326)    NULL,
    boundary_quality            text                            NOT NULL DEFAULT 'None',
    boundary_import_batch_id    uuid                            NULL,
    boundary_updated_at_utc     timestamptz                     NULL,
    data_source                 text                            NOT NULL DEFAULT 'Manual',
    verification_status         text                            NOT NULL DEFAULT 'NeedsReview',
    verification_notes          text                            NULL,
    sort_order                  integer                         NOT NULL DEFAULT 0,
    is_active                   boolean                         NOT NULL DEFAULT true,
    created_at_utc              timestamptz                     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz                     NOT NULL DEFAULT now(),

    CONSTRAINT pk_countries PRIMARY KEY (country_id),
    CONSTRAINT uq_countries_iso2 UNIQUE (iso_alpha2),
    CONSTRAINT uq_countries_iso3 UNIQUE (iso_alpha3),
    CONSTRAINT fk_countries_boundary_batch FOREIGN KEY (boundary_import_batch_id)
        REFERENCES administration.geo_import_batches (batch_id) ON DELETE RESTRICT,
    CONSTRAINT chk_countries_iso_format CHECK (iso_alpha2 ~ '^[A-Z]{2}$' AND iso_alpha3 ~ '^[A-Z]{3}$'),
    CONSTRAINT chk_countries_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(dial_code) <> ''),
    CONSTRAINT chk_countries_primary_labels_nonempty CHECK (
        btrim(primary_region_label_ar) <> '' AND btrim(primary_region_label_en) <> ''
    ),
    CONSTRAINT chk_countries_secondary_labels_pair CHECK (
        (secondary_region_label_ar IS NULL AND secondary_region_label_en IS NULL)
        OR
        (
            secondary_region_label_ar IS NOT NULL
            AND secondary_region_label_en IS NOT NULL
            AND btrim(secondary_region_label_ar) <> ''
            AND btrim(secondary_region_label_en) <> ''
        )
    ),
    CONSTRAINT chk_countries_data_source CHECK (
        data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion')
    ),
    CONSTRAINT chk_countries_verification_status CHECK (
        verification_status IN ('Draft', 'NeedsReview', 'Verified')
    ),
    CONSTRAINT chk_countries_boundary_quality CHECK (
        boundary_quality IN ('None', 'Approximate', 'Exact')
    ),
    CONSTRAINT chk_countries_boundary_quality_sync CHECK (
        (boundary_quality = 'None' AND boundary_geom IS NULL AND boundary_import_batch_id IS NULL)
        OR
        (boundary_quality IN ('Approximate', 'Exact') AND boundary_geom IS NOT NULL)
    )
);

CREATE INDEX ix_countries_boundary_geom
    ON administration.countries USING GIST (boundary_geom)
    WHERE boundary_geom IS NOT NULL;

-- 4. administration.regions (Max 2 Admin Levels per Country)
CREATE TABLE administration.regions (
    region_id                   uuid                            NOT NULL DEFAULT gen_random_uuid(),
    country_id                  uuid                            NOT NULL,
    parent_region_id            uuid                            NULL,
    admin_level                 smallint                        NOT NULL DEFAULT 1,
    parent_admin_level          smallint                        NULL,
    name_ar                     text                            NOT NULL,
    name_en                     text                            NOT NULL,
    normalized_search_text      text                            NOT NULL,
    boundary_geom               geometry(MultiPolygon, 4326)    NULL,
    boundary_quality            text                            NOT NULL DEFAULT 'None',
    boundary_import_batch_id    uuid                            NULL,
    boundary_updated_at_utc     timestamptz                     NULL,
    data_source                 text                            NOT NULL DEFAULT 'Manual',
    verification_status         text                            NOT NULL DEFAULT 'NeedsReview',
    verification_notes          text                            NULL,
    sort_order                  integer                         NOT NULL DEFAULT 0,
    is_active                   boolean                         NOT NULL DEFAULT true,
    created_at_utc              timestamptz                     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz                     NOT NULL DEFAULT now(),

    CONSTRAINT pk_regions PRIMARY KEY (region_id),
    CONSTRAINT uq_regions_id_country UNIQUE (region_id, country_id),
    CONSTRAINT uq_regions_id_country_level UNIQUE (region_id, country_id, admin_level),
    CONSTRAINT fk_regions_country FOREIGN KEY (country_id)
        REFERENCES administration.countries (country_id) ON DELETE RESTRICT,
    CONSTRAINT fk_regions_parent_same_country_l1 FOREIGN KEY (parent_region_id, country_id, parent_admin_level)
        REFERENCES administration.regions (region_id, country_id, admin_level) ON DELETE RESTRICT,
    CONSTRAINT fk_regions_boundary_batch FOREIGN KEY (boundary_import_batch_id)
        REFERENCES administration.geo_import_batches (batch_id) ON DELETE RESTRICT,
    CONSTRAINT chk_regions_level_hierarchy CHECK (
        (admin_level = 1 AND parent_region_id IS NULL AND parent_admin_level IS NULL)
        OR
        (admin_level = 2 AND parent_region_id IS NOT NULL AND parent_admin_level = 1 AND parent_region_id <> region_id)
    ),
    CONSTRAINT chk_regions_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(normalized_search_text) <> ''
    ),
    CONSTRAINT chk_regions_data_source CHECK (
        data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion')
    ),
    CONSTRAINT chk_regions_verification_status CHECK (
        verification_status IN ('Draft', 'NeedsReview', 'Verified')
    ),
    CONSTRAINT chk_regions_boundary_quality CHECK (
        boundary_quality IN ('None', 'Approximate', 'Exact')
    ),
    CONSTRAINT chk_regions_boundary_quality_sync CHECK (
        (boundary_quality = 'None' AND boundary_geom IS NULL AND boundary_import_batch_id IS NULL)
        OR
        (boundary_quality IN ('Approximate', 'Exact') AND boundary_geom IS NOT NULL)
    )
);

CREATE INDEX ix_regions_country_active
    ON administration.regions (country_id, is_active, sort_order);

CREATE INDEX ix_regions_hierarchy
    ON administration.regions (country_id, admin_level, parent_region_id, is_active, sort_order);

CREATE INDEX ix_regions_boundary_geom
    ON administration.regions USING GIST (boundary_geom)
    WHERE boundary_geom IS NOT NULL;

-- 5. administration.cities (Populated Settlements — Mandatory Coordinates)
CREATE TABLE administration.cities (
    city_id                 uuid                    NOT NULL DEFAULT gen_random_uuid(),
    region_id               uuid                    NOT NULL,
    settlement_kind         text                    NOT NULL DEFAULT 'City',
    time_zone_id            text                    NULL,
    name_ar                 text                    NOT NULL,
    name_en                 text                    NOT NULL,
    normalized_search_text  text                    NOT NULL,
    center_latitude         numeric(9,6)            NOT NULL,
    center_longitude        numeric(9,6)            NOT NULL,
    center_point            geography(Point, 4326)  NOT NULL,
    geofence_radius_km      numeric(6,2)            NOT NULL,
    is_other_option         boolean                 NOT NULL DEFAULT false,
    data_source             text                    NOT NULL DEFAULT 'Manual',
    verification_status     text                    NOT NULL DEFAULT 'NeedsReview',
    verification_notes      text                    NULL,
    sort_order              integer                 NOT NULL DEFAULT 0,
    is_active               boolean                 NOT NULL DEFAULT true,
    created_at_utc          timestamptz             NOT NULL DEFAULT now(),
    updated_at_utc          timestamptz             NOT NULL DEFAULT now(),

    CONSTRAINT pk_cities PRIMARY KEY (city_id),
    CONSTRAINT uq_cities_id_region UNIQUE (city_id, region_id),
    CONSTRAINT fk_cities_region FOREIGN KEY (region_id)
        REFERENCES administration.regions (region_id) ON DELETE RESTRICT,
    CONSTRAINT chk_cities_settlement_kind CHECK (
        settlement_kind IN ('City', 'TownOrVillage')
    ),
    CONSTRAINT chk_cities_time_zone_id CHECK (
        time_zone_id IS NULL OR (btrim(time_zone_id) <> '' AND length(btrim(time_zone_id)) <= 100)
    ),
    CONSTRAINT chk_cities_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(normalized_search_text) <> ''
    ),
    CONSTRAINT chk_cities_geo_bounds CHECK (
        center_latitude BETWEEN -90 AND 90
        AND center_longitude BETWEEN -180 AND 180
        AND geofence_radius_km > 0
    ),
    CONSTRAINT chk_cities_data_source CHECK (
        data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion')
    ),
    CONSTRAINT chk_cities_verification_status CHECK (
        verification_status IN ('Draft', 'NeedsReview', 'Verified')
    )
);

CREATE TRIGGER trg_cities_sync_point
    BEFORE INSERT OR UPDATE OF center_latitude, center_longitude ON administration.cities
    FOR EACH ROW
    EXECUTE FUNCTION administration.fn_sync_geo_center_point();

CREATE INDEX ix_cities_region_active
    ON administration.cities (region_id, is_active, sort_order);

CREATE UNIQUE INDEX uq_cities_other_per_region
    ON administration.cities (region_id)
    WHERE is_other_option = true;

CREATE INDEX ix_cities_center_point
    ON administration.cities USING GIST (center_point);

CREATE INDEX ix_cities_search_trgm
    ON administration.cities USING GIN (normalized_search_text gin_trgm_ops);

-- 6. administration.districts (Local Units within City — Optional Coordinates)
CREATE TABLE administration.districts (
    district_id             uuid                    NOT NULL DEFAULT gen_random_uuid(),
    city_id                 uuid                    NOT NULL,
    local_unit_kind         text                    NOT NULL DEFAULT 'Neighborhood',
    name_ar                 text                    NOT NULL,
    name_en                 text                    NOT NULL,
    normalized_search_text  text                    NOT NULL,
    center_latitude         numeric(9,6)            NULL,
    center_longitude        numeric(9,6)            NULL,
    center_point            geography(Point, 4326)  NULL,
    geofence_radius_km      numeric(6,2)            NULL,
    is_other_option         boolean                 NOT NULL DEFAULT false,
    data_source             text                    NOT NULL DEFAULT 'Manual',
    verification_status     text                    NOT NULL DEFAULT 'NeedsReview',
    verification_notes      text                    NULL,
    sort_order              integer                 NOT NULL DEFAULT 0,
    is_active               boolean                 NOT NULL DEFAULT true,
    created_at_utc          timestamptz             NOT NULL DEFAULT now(),
    updated_at_utc          timestamptz             NOT NULL DEFAULT now(),

    CONSTRAINT pk_districts PRIMARY KEY (district_id),
    CONSTRAINT uq_districts_id_city UNIQUE (district_id, city_id),
    CONSTRAINT fk_districts_city FOREIGN KEY (city_id)
        REFERENCES administration.cities (city_id) ON DELETE RESTRICT,
    CONSTRAINT chk_districts_local_unit_kind CHECK (
        local_unit_kind IN ('Neighborhood', 'UzlahOrSector')
    ),
    CONSTRAINT chk_districts_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(normalized_search_text) <> ''
    ),
    CONSTRAINT chk_districts_geo_pair CHECK (
        (center_latitude IS NULL AND center_longitude IS NULL)
        OR
        (
            center_latitude IS NOT NULL AND center_longitude IS NOT NULL
            AND center_latitude BETWEEN -90 AND 90
            AND center_longitude BETWEEN -180 AND 180
        )
    ),
    CONSTRAINT chk_districts_radius CHECK (
        geofence_radius_km IS NULL OR geofence_radius_km > 0
    ),
    CONSTRAINT chk_districts_data_source CHECK (
        data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion')
    ),
    CONSTRAINT chk_districts_verification_status CHECK (
        verification_status IN ('Draft', 'NeedsReview', 'Verified')
    )
);

CREATE TRIGGER trg_districts_sync_point
    BEFORE INSERT OR UPDATE OF center_latitude, center_longitude ON administration.districts
    FOR EACH ROW
    EXECUTE FUNCTION administration.fn_sync_geo_center_point();

CREATE INDEX ix_districts_city_active
    ON administration.districts (city_id, is_active, sort_order);

CREATE UNIQUE INDEX uq_districts_other_per_city
    ON administration.districts (city_id)
    WHERE is_other_option = true;

CREATE INDEX ix_districts_center_point
    ON administration.districts USING GIST (center_point)
    WHERE center_point IS NOT NULL;

CREATE INDEX ix_districts_search_trgm
    ON administration.districts USING GIN (normalized_search_text gin_trgm_ops);

-- Shared guard blocking links to fallback 'is_other_option' city rows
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

-- 7. administration.logistics_hubs (Public Logistics Hubs — Mandatory Coordinates)
CREATE TABLE administration.logistics_hubs (
    hub_id                  uuid                    NOT NULL DEFAULT gen_random_uuid(),
    region_id               uuid                    NOT NULL,
    city_id                 uuid                    NULL,
    time_zone_id            text                    NULL,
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
    CONSTRAINT chk_hubs_kind CHECK (
        hub_kind IN ('Port', 'BorderCrossing', 'IndustrialZone')
    ),
    CONSTRAINT chk_hubs_time_zone_id CHECK (
        time_zone_id IS NULL OR (btrim(time_zone_id) <> '' AND length(btrim(time_zone_id)) <= 100)
    ),
    CONSTRAINT chk_hubs_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(normalized_search_text) <> ''
    ),
    CONSTRAINT chk_hubs_geo_bounds CHECK (
        center_latitude BETWEEN -90 AND 90
        AND center_longitude BETWEEN -180 AND 180
        AND geofence_radius_km > 0
    ),
    CONSTRAINT chk_hubs_data_source CHECK (
        data_source IN ('Manual', 'OCHA_HDX', 'GeoBoundaries', 'OSM_Nominatim', 'ShipperSuggestion')
    ),
    CONSTRAINT chk_hubs_verification_status CHECK (
        verification_status IN ('Draft', 'NeedsReview', 'Verified')
    )
);

CREATE TRIGGER trg_hubs_sync_point
    BEFORE INSERT OR UPDATE OF center_latitude, center_longitude ON administration.logistics_hubs
    FOR EACH ROW
    EXECUTE FUNCTION administration.fn_sync_geo_center_point();

CREATE TRIGGER trg_hubs_guard_non_other_city
    BEFORE INSERT OR UPDATE OF city_id ON administration.logistics_hubs
    FOR EACH ROW
    EXECUTE FUNCTION administration.fn_guard_non_other_city_link();

CREATE INDEX ix_hubs_region_active
    ON administration.logistics_hubs (region_id, is_active, sort_order);

CREATE INDEX ix_hubs_city_active
    ON administration.logistics_hubs (city_id, is_active, sort_order)
    WHERE city_id IS NOT NULL;

CREATE INDEX ix_hubs_center_point
    ON administration.logistics_hubs USING GIST (center_point);

CREATE INDEX ix_hubs_search_trgm
    ON administration.logistics_hubs USING GIN (normalized_search_text gin_trgm_ops);

-- 8. administration.custom_location_suggestions (Aggregated Public Suggestions — Optional Coordinates)
CREATE TABLE administration.custom_location_suggestions (
    suggestion_id               uuid                    NOT NULL DEFAULT gen_random_uuid(),
    country_id                  uuid                    NOT NULL,
    parent_region_id            uuid                    NOT NULL,
    parent_city_id              uuid                    NULL,
    target_level                text                    NOT NULL,
    entered_name                text                    NOT NULL,
    normalized_entered_name     text                    NOT NULL,
    coord_bucket                text                    NOT NULL,
    sample_latitude             numeric(9,6)            NULL,
    sample_longitude            numeric(9,6)            NULL,
    sample_point                geography(Point, 4326)  NULL,
    occurrence_count            integer                 NOT NULL DEFAULT 1,
    status                      text                    NOT NULL DEFAULT 'Pending',
    resolution_reason           text                    NULL,
    resolved_city_id            uuid                    NULL,
    resolved_district_id        uuid                    NULL,
    resolved_hub_id             uuid                    NULL,
    has_mixed_coord_availability boolean                NOT NULL DEFAULT false,
    last_seen_at_utc            timestamptz             NOT NULL DEFAULT now(),
    resolved_by_actor_id        uuid                    NULL,
    resolved_at_utc             timestamptz             NULL,
    created_at_utc              timestamptz             NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz             NOT NULL DEFAULT now(),

    CONSTRAINT pk_custom_location_suggestions PRIMARY KEY (suggestion_id),
    CONSTRAINT fk_cls_country FOREIGN KEY (country_id)
        REFERENCES administration.countries (country_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_region_country FOREIGN KEY (parent_region_id, country_id)
        REFERENCES administration.regions (region_id, country_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_city_region FOREIGN KEY (parent_city_id, parent_region_id)
        REFERENCES administration.cities (city_id, region_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_resolved_city FOREIGN KEY (resolved_city_id)
        REFERENCES administration.cities (city_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_resolved_district FOREIGN KEY (resolved_district_id)
        REFERENCES administration.districts (district_id) ON DELETE RESTRICT,
    CONSTRAINT fk_cls_resolved_hub FOREIGN KEY (resolved_hub_id)
        REFERENCES administration.logistics_hubs (hub_id) ON DELETE RESTRICT,
    CONSTRAINT chk_cls_target_level CHECK (
        target_level IN ('City', 'District', 'LogisticsHub')
    ),
    CONSTRAINT chk_cls_parent_by_level CHECK (
        (target_level = 'City' AND parent_city_id IS NULL)
        OR (target_level = 'District' AND parent_city_id IS NOT NULL)
        OR (target_level = 'LogisticsHub')
    ),
    CONSTRAINT chk_cls_names_nonempty CHECK (
        btrim(entered_name) <> '' AND btrim(normalized_entered_name) <> ''
    ),
    CONSTRAINT chk_cls_coord_bucket CHECK (
        (coord_bucket = 'NONE' AND sample_latitude IS NULL AND sample_longitude IS NULL)
        OR
        (
            coord_bucket = 'GEO'
            AND sample_latitude IS NOT NULL AND sample_longitude IS NOT NULL
            AND sample_latitude BETWEEN -90 AND 90
            AND sample_longitude BETWEEN -180 AND 180
        )
    ),
    CONSTRAINT chk_cls_occurrence_count CHECK (occurrence_count >= 1),
    CONSTRAINT chk_cls_status CHECK (status IN ('Pending', 'Promoted', 'Merged', 'Archived')),
    CONSTRAINT chk_cls_resolved_exclusive CHECK (
        (
            status IN ('Pending', 'Archived')
            AND resolved_city_id IS NULL
            AND resolved_district_id IS NULL
            AND resolved_hub_id IS NULL
            AND resolved_at_utc IS NULL
        )
        OR
        (
            status IN ('Promoted', 'Merged')
            AND resolved_at_utc IS NOT NULL
            AND num_nonnulls(resolved_city_id, resolved_district_id, resolved_hub_id) = 1
        )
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

CREATE TRIGGER trg_cls_sync_point
    BEFORE INSERT OR UPDATE OF sample_latitude, sample_longitude ON administration.custom_location_suggestions
    FOR EACH ROW
    EXECUTE FUNCTION administration.fn_sync_cls_sample_point();

CREATE TRIGGER trg_cls_guard_non_other_city
    BEFORE INSERT OR UPDATE OF parent_city_id ON administration.custom_location_suggestions
    FOR EACH ROW
    EXECUTE FUNCTION administration.fn_guard_non_other_city_link();

CREATE UNIQUE INDEX uq_cls_none_dedup
    ON administration.custom_location_suggestions (
        country_id, parent_region_id, parent_city_id, target_level, normalized_entered_name
    ) NULLS NOT DISTINCT
    WHERE status = 'Pending' AND coord_bucket = 'NONE';

CREATE INDEX ix_cls_pending_queue
    ON administration.custom_location_suggestions (status, occurrence_count DESC, last_seen_at_utc DESC);

CREATE INDEX ix_cls_geo_match
    ON administration.custom_location_suggestions USING GIST (sample_point)
    WHERE status = 'Pending' AND coord_bucket = 'GEO' AND sample_point IS NOT NULL;

-- 9. administration.custom_location_suggestion_sources (Idempotency Source Ledger)
CREATE TABLE administration.custom_location_suggestion_sources (
    source_load_location_id uuid        NOT NULL,
    target_level            text        NOT NULL,
    suggestion_id           uuid        NOT NULL,
    recorded_at_utc         timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_cls_sources PRIMARY KEY (source_load_location_id, target_level),
    CONSTRAINT fk_cls_sources_suggestion FOREIGN KEY (suggestion_id)
        REFERENCES administration.custom_location_suggestions (suggestion_id) ON DELETE CASCADE,
    CONSTRAINT chk_cls_sources_level CHECK (target_level IN ('City', 'District', 'LogisticsHub'))
);

CREATE INDEX ix_cls_sources_suggestion
    ON administration.custom_location_suggestion_sources (suggestion_id);

-- 6. administration.cargo_categories
CREATE TABLE administration.cargo_categories (
    cargo_category_id               uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    requires_custom_description     boolean     NOT NULL DEFAULT false,
    is_restricted_or_hazardous      boolean     NOT NULL DEFAULT false,
    is_photo_required               boolean     NOT NULL DEFAULT false,
    icon_key                        text        NOT NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_cargo_categories PRIMARY KEY (cargo_category_id),
    CONSTRAINT uq_cargo_categories_code UNIQUE (code),
    CONSTRAINT chk_cargo_categories_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_cargo_categories_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

CREATE INDEX ix_cargo_categories_active_ui
    ON administration.cargo_categories (is_active, visible_to_individual_shipper, sort_order);

-- 7. administration.measurement_units
CREATE TABLE administration.measurement_units (
    unit_id                         uuid            NOT NULL DEFAULT gen_random_uuid(),
    code                            text            NOT NULL,
    name_ar                         text            NOT NULL,
    name_en                         text            NOT NULL,
    symbol_ar                       text            NOT NULL,
    symbol_en                       text            NOT NULL,
    unit_category                   text            NOT NULL,
    conversion_factor_to_base       numeric(14,6)   NOT NULL,
    visible_to_individual_shipper   boolean         NOT NULL DEFAULT true,
    sort_order                      integer         NOT NULL DEFAULT 0,
    is_active                       boolean         NOT NULL DEFAULT true,
    created_at_utc                  timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_measurement_units PRIMARY KEY (unit_id),
    CONSTRAINT uq_measurement_units_code UNIQUE (code),
    CONSTRAINT chk_measurement_units_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_measurement_units_category CHECK (unit_category IN ('Weight', 'Volume')),
    CONSTRAINT chk_measurement_units_factor_positive CHECK (conversion_factor_to_base > 0),
    CONSTRAINT chk_measurement_units_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(symbol_ar) <> '' AND btrim(symbol_en) <> ''
    )
);

CREATE INDEX ix_measurement_units_active_ui
    ON administration.measurement_units (is_active, unit_category, visible_to_individual_shipper, sort_order);

-- 8. administration.packaging_units
CREATE TABLE administration.packaging_units (
    packaging_unit_id               uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    requires_custom_description     boolean     NOT NULL DEFAULT false,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    icon_key                        text        NOT NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_packaging_units PRIMARY KEY (packaging_unit_id),
    CONSTRAINT uq_packaging_units_code UNIQUE (code),
    CONSTRAINT chk_packaging_units_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_packaging_units_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

CREATE INDEX ix_packaging_units_active_ui
    ON administration.packaging_units (is_active, visible_to_individual_shipper, sort_order);

-- 9. administration.document_types
CREATE TABLE administration.document_types (
    document_type_id                uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    requires_custom_description     boolean     NOT NULL DEFAULT false,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_document_types PRIMARY KEY (document_type_id),
    CONSTRAINT uq_document_types_code UNIQUE (code),
    CONSTRAINT chk_document_types_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_document_types_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> ''
    )
);

CREATE INDEX ix_document_types_active_ui
    ON administration.document_types (is_active, visible_to_individual_shipper, sort_order);

-- 10. administration.truck_types
CREATE TABLE administration.truck_types (
    truck_type_id               uuid            NOT NULL DEFAULT gen_random_uuid(),
    code                        text            NOT NULL,
    name_ar                     text            NOT NULL,
    name_en                     text            NOT NULL,
    structural_category         text            NOT NULL,
    requires_custom_description boolean         NOT NULL DEFAULT false,
    default_min_payload_tons    numeric(8,2)    NOT NULL DEFAULT 0,
    default_max_payload_tons    numeric(8,2)    NOT NULL,
    axle_count                  integer         NULL,
    icon_key                    text            NULL,
    sort_order                  integer         NOT NULL DEFAULT 0,
    is_active                   boolean         NOT NULL DEFAULT true,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_truck_types PRIMARY KEY (truck_type_id),
    CONSTRAINT uq_truck_types_code UNIQUE (code),
    CONSTRAINT chk_truck_types_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_truck_types_structural CHECK (structural_category IN ('Rigid', 'Articulated', 'Custom')),
    CONSTRAINT chk_truck_types_payload_range CHECK (
        default_min_payload_tons >= 0 AND default_max_payload_tons >= default_min_payload_tons
    ),
    CONSTRAINT chk_truck_types_axle_count CHECK (axle_count IS NULL OR axle_count > 0),
    CONSTRAINT chk_truck_types_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> '')
);

CREATE INDEX ix_truck_types_active
    ON administration.truck_types (is_active, sort_order);

-- 11. administration.body_types
CREATE TABLE administration.body_types (
    body_type_id                    uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    requires_temperature_control    boolean     NOT NULL DEFAULT false,
    icon_key                        text        NOT NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_body_types PRIMARY KEY (body_type_id),
    CONSTRAINT uq_body_types_code UNIQUE (code),
    CONSTRAINT chk_body_types_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_body_types_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

-- 12. administration.trailer_types
CREATE TABLE administration.trailer_types (
    trailer_type_id             uuid            NOT NULL DEFAULT gen_random_uuid(),
    code                        text            NOT NULL,
    name_ar                     text            NOT NULL,
    name_en                     text            NOT NULL,
    equivalent_body_type_id     uuid            NULL,
    standard_length_feet        numeric(6,2)    NULL,
    max_payload_tons            numeric(8,2)    NOT NULL,
    icon_key                    text            NOT NULL,
    sort_order                  integer         NOT NULL DEFAULT 0,
    is_active                   boolean         NOT NULL DEFAULT true,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_trailer_types PRIMARY KEY (trailer_type_id),
    CONSTRAINT fk_trailer_types_equiv_body FOREIGN KEY (equivalent_body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE RESTRICT,
    CONSTRAINT uq_trailer_types_code UNIQUE (code),
    CONSTRAINT chk_trailer_types_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_trailer_types_dimensions CHECK (
        max_payload_tons > 0 AND (standard_length_feet IS NULL OR standard_length_feet > 0)
    ),
    CONSTRAINT chk_trailer_types_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

-- 13. administration.vehicle_presets
CREATE TABLE administration.vehicle_presets (
    preset_id                       uuid        NOT NULL DEFAULT gen_random_uuid(),
    display_name_ar                 text        NOT NULL,
    display_name_en                 text        NOT NULL,
    truck_type_id                   uuid        NOT NULL,
    body_type_id                    uuid        NULL,
    trailer_type_id                 uuid        NULL,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_vehicle_presets PRIMARY KEY (preset_id),
    CONSTRAINT fk_vehicle_presets_truck FOREIGN KEY (truck_type_id)
        REFERENCES administration.truck_types (truck_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_vehicle_presets_body FOREIGN KEY (body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_vehicle_presets_trailer FOREIGN KEY (trailer_type_id)
        REFERENCES administration.trailer_types (trailer_type_id) ON DELETE RESTRICT,
    CONSTRAINT chk_vehicle_presets_names_nonempty CHECK (
        btrim(display_name_ar) <> '' AND btrim(display_name_en) <> ''
    )
);

CREATE INDEX ix_vehicle_presets_active_ui
    ON administration.vehicle_presets (is_active, visible_to_individual_shipper, sort_order);

-- 14. administration.handling_requirements
CREATE TABLE administration.handling_requirements (
    requirement_id                  uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    applies_to_all_vehicles         boolean     NOT NULL DEFAULT false,
    requires_custom_description     boolean     NOT NULL DEFAULT false,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    icon_key                        text        NOT NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_handling_requirements PRIMARY KEY (requirement_id),
    CONSTRAINT uq_handling_requirements_code UNIQUE (code),
    CONSTRAINT chk_handling_requirements_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_handling_requirements_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

CREATE INDEX ix_handling_req_active_ui
    ON administration.handling_requirements (is_active, visible_to_individual_shipper, applies_to_all_vehicles, sort_order);

-- 15. administration.handling_requirement_body_types
CREATE TABLE administration.handling_requirement_body_types (
    requirement_id  uuid        NOT NULL,
    body_type_id    uuid        NOT NULL,
    created_at_utc  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_handling_req_body_types PRIMARY KEY (requirement_id, body_type_id),
    CONSTRAINT fk_hrbt_requirement FOREIGN KEY (requirement_id)
        REFERENCES administration.handling_requirements (requirement_id) ON DELETE CASCADE,
    CONSTRAINT fk_hrbt_body_type FOREIGN KEY (body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE CASCADE
);

-- 16. administration.currencies
CREATE TABLE administration.currencies (
    currency_code               char(3)         NOT NULL,
    name_ar                     text            NOT NULL,
    name_en                     text            NOT NULL,
    symbol_ar                   text            NOT NULL,
    symbol_en                   text            NOT NULL,
    decimal_places              smallint        NOT NULL DEFAULT 2,
    min_freight_amount          numeric(14,2)   NOT NULL DEFAULT 1.00,
    min_topup_amount            numeric(14,2)   NOT NULL DEFAULT 1.00,
    is_allowed_for_freight      boolean         NOT NULL DEFAULT true,
    is_allowed_for_cargo_value  boolean         NOT NULL DEFAULT true,
    sort_order                  integer         NOT NULL DEFAULT 0,
    is_active                   boolean         NOT NULL DEFAULT true,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_currencies PRIMARY KEY (currency_code),
    CONSTRAINT chk_currencies_iso_format CHECK (currency_code ~ '^[A-Z]{3}$'),
    CONSTRAINT chk_currencies_decimals CHECK (decimal_places BETWEEN 0 AND 4),
    CONSTRAINT chk_currencies_min_amounts CHECK (min_freight_amount > 0 AND min_topup_amount > 0),
    CONSTRAINT chk_currencies_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(symbol_ar) <> '' AND btrim(symbol_en) <> ''
    )
);

CREATE INDEX ix_currencies_active_flags
    ON administration.currencies (is_active, is_allowed_for_freight, is_allowed_for_cargo_value, sort_order);

-- 17. administration.publishing_audience_policies
CREATE TABLE administration.publishing_audience_policies (
    audience_code                   text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    description_ar                  text        NULL,
    description_en                  text        NULL,

    allowed_for_individual_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_individual_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_commercial_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_commercial_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_outbound_partner    boolean     NOT NULL DEFAULT false,
    is_default_for_outbound_partner boolean     NOT NULL DEFAULT false,

    icon_key                        text        NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_by_admin_user_id        uuid        NULL,

    CONSTRAINT pk_publishing_audience_policies PRIMARY KEY (audience_code),
    CONSTRAINT chk_pap_code CHECK (audience_code IN (
        'AllProviders', 'IndependentDriversOnly', 'TransportPartnersOnly'
    )),
    CONSTRAINT chk_pap_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> ''),
    CONSTRAINT chk_pap_default_requires_allowed CHECK (
        (is_default_for_individual_shipper = false OR allowed_for_individual_shipper = true) AND
        (is_default_for_commercial_shipper = false OR allowed_for_commercial_shipper = true) AND
        (is_default_for_outbound_partner   = false OR allowed_for_outbound_partner   = true)
    ),
    CONSTRAINT chk_pap_outbound_forbids_partners CHECK (
        audience_code <> 'TransportPartnersOnly' OR allowed_for_outbound_partner = false
    )
);

CREATE UNIQUE INDEX uq_pap_default_individual
    ON administration.publishing_audience_policies (is_default_for_individual_shipper)
    WHERE is_default_for_individual_shipper = true;

CREATE UNIQUE INDEX uq_pap_default_commercial
    ON administration.publishing_audience_policies (is_default_for_commercial_shipper)
    WHERE is_default_for_commercial_shipper = true;

CREATE UNIQUE INDEX uq_pap_default_outbound
    ON administration.publishing_audience_policies (is_default_for_outbound_partner)
    WHERE is_default_for_outbound_partner = true;

CREATE INDEX ix_pap_active_sort
    ON administration.publishing_audience_policies (is_active, sort_order);

-- 18. administration.publishing_distribution_policies
CREATE TABLE administration.publishing_distribution_policies (
    distribution_scope_code         text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    description_ar                  text        NULL,
    description_en                  text        NULL,

    allowed_for_individual_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_individual_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_commercial_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_commercial_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_outbound_partner    boolean     NOT NULL DEFAULT false,
    is_default_for_outbound_partner boolean     NOT NULL DEFAULT false,

    icon_key                        text        NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_by_admin_user_id        uuid        NULL,

    CONSTRAINT pk_publishing_distribution_policies PRIMARY KEY (distribution_scope_code),
    CONSTRAINT chk_pdp_code CHECK (distribution_scope_code IN (
        'OpenMarketplaceOnly', 'PrivateNetworkOnly', 'NetworkThenMarketplace'
    )),
    CONSTRAINT chk_pdp_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> ''),
    CONSTRAINT chk_pdp_default_requires_allowed CHECK (
        (is_default_for_individual_shipper = false OR allowed_for_individual_shipper = true) AND
        (is_default_for_commercial_shipper = false OR allowed_for_commercial_shipper = true) AND
        (is_default_for_outbound_partner   = false OR allowed_for_outbound_partner   = true)
    ),
    CONSTRAINT chk_pdp_network_partners_only CHECK (
        distribution_scope_code = 'OpenMarketplaceOnly'
        OR (allowed_for_individual_shipper = false AND allowed_for_commercial_shipper = false)
    )
);

CREATE UNIQUE INDEX uq_pdp_default_individual
    ON administration.publishing_distribution_policies (is_default_for_individual_shipper)
    WHERE is_default_for_individual_shipper = true;

CREATE UNIQUE INDEX uq_pdp_default_commercial
    ON administration.publishing_distribution_policies (is_default_for_commercial_shipper)
    WHERE is_default_for_commercial_shipper = true;

CREATE UNIQUE INDEX uq_pdp_default_outbound
    ON administration.publishing_distribution_policies (is_default_for_outbound_partner)
    WHERE is_default_for_outbound_partner = true;

CREATE INDEX ix_pdp_active_sort
    ON administration.publishing_distribution_policies (is_active, sort_order);

-- 19. administration.pricing_mode_policies
CREATE TABLE administration.pricing_mode_policies (
    pricing_mode_code               text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    description_ar                  text        NULL,
    description_en                  text        NULL,

    allowed_for_individual_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_individual_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_commercial_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_commercial_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_outbound_partner    boolean     NOT NULL DEFAULT false,
    is_default_for_outbound_partner boolean     NOT NULL DEFAULT false,

    icon_key                        text        NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_by_admin_user_id        uuid        NULL,

    CONSTRAINT pk_pricing_mode_policies PRIMARY KEY (pricing_mode_code),
    CONSTRAINT chk_pmp_code CHECK (pricing_mode_code IN ('OpenBidding', 'FixedPriceInstantBook')),
    CONSTRAINT chk_pmp_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> ''),
    CONSTRAINT chk_pmp_default_requires_allowed CHECK (
        (is_default_for_individual_shipper = false OR allowed_for_individual_shipper = true) AND
        (is_default_for_commercial_shipper = false OR allowed_for_commercial_shipper = true) AND
        (is_default_for_outbound_partner   = false OR allowed_for_outbound_partner   = true)
    )
);

CREATE UNIQUE INDEX uq_pmp_default_individual
    ON administration.pricing_mode_policies (is_default_for_individual_shipper)
    WHERE is_default_for_individual_shipper = true;

CREATE UNIQUE INDEX uq_pmp_default_commercial
    ON administration.pricing_mode_policies (is_default_for_commercial_shipper)
    WHERE is_default_for_commercial_shipper = true;

CREATE UNIQUE INDEX uq_pmp_default_outbound
    ON administration.pricing_mode_policies (is_default_for_outbound_partner)
    WHERE is_default_for_outbound_partner = true;

CREATE INDEX ix_pmp_active_sort
    ON administration.pricing_mode_policies (is_active, sort_order);

-- 20. administration.actor_operation_policies
CREATE TABLE administration.actor_operation_policies (
    actor_role_code                 text            NOT NULL,
    name_ar                         text            NOT NULL,
    name_en                         text            NOT NULL,

    owner_commission_rate           numeric(5,4)    NOT NULL DEFAULT 0,
    provider_commission_rate        numeric(5,4)    NOT NULL DEFAULT 0,

    can_create_and_publish_loads    boolean         NOT NULL DEFAULT false,
    can_use_private_network         boolean         NOT NULL DEFAULT false,
    can_place_bids                  boolean         NOT NULL DEFAULT false,
    can_instant_book                boolean         NOT NULL DEFAULT false,
    can_request_reversal            boolean         NOT NULL DEFAULT true,
    can_topup_wallet                boolean         NOT NULL DEFAULT true,
    can_withdraw_payout             boolean         NOT NULL DEFAULT true,

    max_published_loads_override    integer         NULL,
    max_pending_bids_override       integer         NULL,

    is_active                       boolean         NOT NULL DEFAULT true,
    created_at_utc                  timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz     NOT NULL DEFAULT now(),
    updated_by_admin_user_id        uuid            NULL,

    CONSTRAINT pk_actor_operation_policies PRIMARY KEY (actor_role_code),
    CONSTRAINT chk_aop_role_code CHECK (actor_role_code IN (
        'IndividualShipper', 'CommercialShipper', 'TransportPartner', 'IndependentDriver'
    )),
    CONSTRAINT chk_aop_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> ''),
    CONSTRAINT chk_aop_commission_rates CHECK (
        owner_commission_rate BETWEEN 0 AND 1 AND
        provider_commission_rate BETWEEN 0 AND 1
    ),
    CONSTRAINT chk_aop_overrides_positive CHECK (
        (max_published_loads_override IS NULL OR max_published_loads_override >= 1) AND
        (max_pending_bids_override IS NULL OR max_pending_bids_override >= 1)
    ),
    CONSTRAINT chk_aop_role_boundaries CHECK (
        (
            actor_role_code IN ('IndividualShipper', 'CommercialShipper')
            AND can_use_private_network = false
            AND can_place_bids = false
            AND can_instant_book = false
        )
        OR
        (
            actor_role_code = 'IndependentDriver'
            AND can_create_and_publish_loads = false
            AND can_use_private_network = false
        )
        OR
        (
            actor_role_code = 'TransportPartner'
        )
    )
);

-- 21. administration.system_settings (Versioned Governance Snapshot Table)
CREATE TABLE administration.system_settings (
    settings_id                                 uuid            NOT NULL DEFAULT gen_random_uuid(),
    settings_version                            integer         NOT NULL,
    is_current                                  boolean         NOT NULL DEFAULT true,
    effective_from_utc                          timestamptz     NOT NULL DEFAULT now(),

    -- Step 1: Loads & Pickup Scheduling
    min_pickup_lead_minutes                     integer         NOT NULL DEFAULT 30,
    default_individual_pickup_window_minutes    integer         NOT NULL DEFAULT 120,
    max_pickup_advance_days                     integer         NOT NULL DEFAULT 30,
    pre_pickup_cutoff_minutes                   integer         NOT NULL DEFAULT 60,
    no_show_grace_minutes                       integer         NOT NULL DEFAULT 30,
    max_active_drafts_per_owner                 integer         NOT NULL DEFAULT 20,
    max_active_published_loads_per_owner        integer         NOT NULL DEFAULT 15,

    -- Step 2: Stops, Items & Attachments
    max_stops_per_load                          integer         NOT NULL DEFAULT 10,
    allow_multistop_for_individual              boolean         NOT NULL DEFAULT false,
    max_items_per_load                          integer         NOT NULL DEFAULT 30,
    max_cargo_photos_per_load                   integer         NOT NULL DEFAULT 6,
    max_supporting_docs_per_load                integer         NOT NULL DEFAULT 5,
    max_cargo_photo_size_mb                     integer         NOT NULL DEFAULT 10,
    max_supporting_doc_size_mb                  integer         NOT NULL DEFAULT 25,

    -- Step 3: Publishing Cycles, Radar & Anti-Sniping
    min_network_phase_minutes                   integer         NOT NULL DEFAULT 15,
    max_network_phase_minutes                   integer         NOT NULL DEFAULT 1440,
    default_network_phase_minutes               integer         NOT NULL DEFAULT 60,
    min_bidding_window_minutes                  integer         NOT NULL DEFAULT 30,
    max_bidding_window_minutes                  integer         NOT NULL DEFAULT 10080,
    max_publishing_cycles_per_load              integer         NOT NULL DEFAULT 10,
    default_driver_search_radius_km             integer         NOT NULL DEFAULT 50,
    max_driver_search_radius_km                 integer         NOT NULL DEFAULT 300,
    bidding_anti_sniping_threshold_minutes      integer         NOT NULL DEFAULT 0,
    bidding_anti_sniping_extend_minutes         integer         NOT NULL DEFAULT 0,
    bidding_anti_sniping_max_extensions         integer         NOT NULL DEFAULT 0,
    require_pre_hold_on_instant_book_publish    boolean         NOT NULL DEFAULT true,
    allow_open_bidding_with_zero_balance        boolean         NOT NULL DEFAULT true,

    -- Step 4 & 6 + Finance: Bids, Reversals & SLA
    max_bid_revisions_per_bid                   integer         NOT NULL DEFAULT 5,
    bid_withdraw_cutoff_minutes                 integer         NOT NULL DEFAULT 0,
    max_pending_bids_per_independent_driver     integer         NOT NULL DEFAULT 5,
    reversal_response_window_minutes            integer         NOT NULL DEFAULT 60,
    free_reversal_hours_before_pickup           integer         NOT NULL DEFAULT 8,
    late_reversal_compensation_rate             numeric(5,4)    NOT NULL DEFAULT 0,
    topup_receipt_review_sla_minutes            integer         NOT NULL DEFAULT 120,
    payout_review_sla_minutes                   integer         NOT NULL DEFAULT 120,
    settlement_auto_confirm_hours               integer         NOT NULL DEFAULT 48,
    dispute_claim_window_hours                  integer         NOT NULL DEFAULT 72,
    saga_max_auto_retries                       integer         NOT NULL DEFAULT 5,

    -- Audit Metadata
    change_reason                               text            NOT NULL,
    created_by_actor_user_id                    uuid            NOT NULL,
    created_by_role                             text            NOT NULL,
    created_at_utc                              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_system_settings PRIMARY KEY (settings_id),
    CONSTRAINT uq_system_settings_version UNIQUE (settings_version),
    CONSTRAINT chk_ss_version_positive CHECK (settings_version >= 1),
    CONSTRAINT chk_ss_pickup_rules CHECK (
        min_pickup_lead_minutes >= 0 AND
        default_individual_pickup_window_minutes >= 15 AND
        max_pickup_advance_days >= 1 AND
        pre_pickup_cutoff_minutes >= 0 AND
        no_show_grace_minutes >= 0
    ),
    CONSTRAINT chk_ss_load_limits CHECK (
        max_active_drafts_per_owner >= 1 AND
        max_active_published_loads_per_owner >= 1 AND
        max_stops_per_load >= 2 AND
        max_items_per_load >= 1 AND
        max_cargo_photos_per_load >= 1 AND
        max_supporting_docs_per_load >= 0 AND
        max_cargo_photo_size_mb BETWEEN 1 AND 25 AND
        max_supporting_doc_size_mb BETWEEN 1 AND 25
    ),
    CONSTRAINT chk_ss_marketplace_windows CHECK (
        min_network_phase_minutes >= 1 AND
        max_network_phase_minutes >= min_network_phase_minutes AND
        default_network_phase_minutes BETWEEN min_network_phase_minutes AND max_network_phase_minutes AND
        min_bidding_window_minutes >= 5 AND
        max_bidding_window_minutes >= min_bidding_window_minutes AND
        max_publishing_cycles_per_load >= 1 AND
        default_driver_search_radius_km >= 1 AND
        max_driver_search_radius_km >= default_driver_search_radius_km AND
        bidding_anti_sniping_threshold_minutes >= 0 AND
        bidding_anti_sniping_extend_minutes >= 0 AND
        bidding_anti_sniping_max_extensions >= 0
    ),
    CONSTRAINT chk_ss_bids_reversals_finance CHECK (
        max_bid_revisions_per_bid >= 0 AND
        bid_withdraw_cutoff_minutes >= 0 AND
        max_pending_bids_per_independent_driver >= 1 AND
        reversal_response_window_minutes >= 5 AND
        free_reversal_hours_before_pickup >= 0 AND
        late_reversal_compensation_rate BETWEEN 0 AND 1 AND
        topup_receipt_review_sla_minutes >= 5 AND
        payout_review_sla_minutes >= 5 AND
        settlement_auto_confirm_hours >= 1 AND
        dispute_claim_window_hours >= 1 AND
        saga_max_auto_retries >= 1
    ),
    CONSTRAINT chk_ss_actor_role CHECK (created_by_role IN ('SuperAdmin', 'FinanceAdmin', 'Admin', 'SystemSeed')),
    CONSTRAINT chk_ss_reason_nonempty CHECK (btrim(change_reason) <> '')
);

CREATE UNIQUE INDEX uq_system_settings_single_current
    ON administration.system_settings (is_current)
    WHERE is_current = true;

-- 22. administration.system_settings_audit_log (Append-Only)
CREATE TABLE administration.system_settings_audit_log (
    audit_id                    uuid        NOT NULL DEFAULT gen_random_uuid(),
    settings_version            integer     NOT NULL,
    previous_settings_version   integer     NULL,
    changed_fields              text[]      NOT NULL,
    previous_snapshot_json      jsonb       NOT NULL DEFAULT '{}'::jsonb,
    new_snapshot_json           jsonb       NOT NULL,
    change_reason               text        NOT NULL,
    changed_by_actor_user_id    uuid        NOT NULL,
    changed_by_role             text        NOT NULL,
    changed_at_utc              timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_system_settings_audit_log PRIMARY KEY (audit_id),
    CONSTRAINT fk_ssal_settings_version FOREIGN KEY (settings_version)
        REFERENCES administration.system_settings (settings_version) ON DELETE RESTRICT,
    CONSTRAINT chk_ssal_versions CHECK (
        settings_version >= 1 AND (previous_settings_version IS NULL OR previous_settings_version >= 1)
    ),
    CONSTRAINT chk_ssal_changed_fields CHECK (cardinality(changed_fields) >= 1),
    CONSTRAINT chk_ssal_role CHECK (changed_by_role IN ('SuperAdmin', 'FinanceAdmin', 'Admin', 'SystemSeed')),
    CONSTRAINT chk_ssal_reason_nonempty CHECK (btrim(change_reason) <> '')
);

CREATE INDEX ix_ssal_version_time
    ON administration.system_settings_audit_log (settings_version, changed_at_utc DESC);

CREATE OR REPLACE FUNCTION administration.fn_prevent_settings_audit_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Table %.% is append-only; % operations are forbidden.',
        TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP;
END;
$$;

CREATE TRIGGER trg_system_settings_audit_log_append_only
    BEFORE UPDATE OR DELETE ON administration.system_settings_audit_log
    FOR EACH ROW
    EXECUTE FUNCTION administration.fn_prevent_settings_audit_mutation();

-- 23. administration.admin_audit_log (Unified Append-Only Administrative Decision & Moderation Audit)
CREATE TABLE administration.admin_audit_log (
    audit_id                uuid        NOT NULL DEFAULT gen_random_uuid(),
    module_area             text        NOT NULL,
    target_entity_type      text        NOT NULL,
    target_entity_id        uuid        NOT NULL,
    action_code             text        NOT NULL,
    summary                 text        NOT NULL,
    reason                  text        NULL,
    previous_state_json     jsonb       NULL,
    new_state_json          jsonb       NULL,
    actor_user_id           uuid        NOT NULL,
    actor_role              text        NOT NULL,
    correlation_id          text        NULL,
    occurred_at_utc         timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_admin_audit_log PRIMARY KEY (audit_id),
    CONSTRAINT chk_aal_module_area CHECK (module_area IN ('Administration', 'TransportRequests', 'Marketplace', 'Finance')),
    CONSTRAINT chk_aal_actor_role CHECK (actor_role IN ('SuperAdmin', 'Admin', 'FinanceAdmin', 'System')),
    CONSTRAINT chk_aal_nonempty CHECK (
        btrim(target_entity_type) <> '' AND btrim(action_code) <> '' AND btrim(summary) <> ''
    )
);

CREATE INDEX ix_aal_target_time
    ON administration.admin_audit_log (target_entity_type, target_entity_id, occurred_at_utc DESC);

CREATE INDEX ix_aal_actor_time
    ON administration.admin_audit_log (actor_user_id, occurred_at_utc DESC);

CREATE TRIGGER trg_admin_audit_log_append_only
    BEFORE UPDATE OR DELETE ON administration.admin_audit_log
    FOR EACH ROW
    EXECUTE FUNCTION administration.fn_prevent_settings_audit_mutation();


-- ============================================================================
-- PART B: TRANSPORT REQUESTS SCHEMA (7 TABLES)
-- ============================================================================

-- 17. transport_requests.partner_clients
CREATE TABLE transport_requests.partner_clients (
    partner_client_id               uuid        NOT NULL DEFAULT gen_random_uuid(),
    partner_account_id              uuid        NOT NULL,
    client_name                     text        NOT NULL,
    client_code                     text        NULL,
    commercial_registration_number  text        NULL,
    primary_contact_name            text        NULL,
    primary_contact_phone           text        NULL,
    default_city_id                 uuid        NULL,
    notes                           text        NULL,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_partner_clients PRIMARY KEY (partner_client_id),
    CONSTRAINT fk_partner_clients_default_city FOREIGN KEY (default_city_id)
        REFERENCES administration.cities (city_id) ON DELETE RESTRICT,
    CONSTRAINT chk_partner_clients_name_nonempty CHECK (btrim(client_name) <> ''),
    CONSTRAINT chk_partner_clients_code_nonempty CHECK (client_code IS NULL OR btrim(client_code) <> ''),
    CONSTRAINT chk_partner_clients_cr_nonempty CHECK (
        commercial_registration_number IS NULL OR btrim(commercial_registration_number) <> ''
    )
);

CREATE UNIQUE INDEX uq_partner_clients_partner_code
    ON transport_requests.partner_clients (partner_account_id, upper(btrim(client_code)))
    WHERE client_code IS NOT NULL;

CREATE UNIQUE INDEX uq_partner_clients_partner_cr
    ON transport_requests.partner_clients (partner_account_id, upper(btrim(commercial_registration_number)))
    WHERE commercial_registration_number IS NOT NULL;

CREATE INDEX ix_partner_clients_partner_active
    ON transport_requests.partner_clients (partner_account_id, is_active, client_name);

-- 18. transport_requests.loads
CREATE SEQUENCE IF NOT EXISTS transport_requests.seq_public_load_number
    AS BIGINT
    START WITH 1001
    INCREMENT BY 1;

CREATE TABLE transport_requests.loads (
    load_id                         uuid            NOT NULL DEFAULT gen_random_uuid(),
    public_load_number              text            NOT NULL DEFAULT (
                                        'HML-' || to_char(now() AT TIME ZONE 'UTC', 'YY') || '-' ||
                                        lpad(nextval('transport_requests.seq_public_load_number')::text, 6, '0')
                                    ),
    owner_account_id                uuid            NOT NULL,
    load_source                     text            NOT NULL,
    booking_model                   text            NOT NULL DEFAULT 'Spot',
    source_load_id                  uuid            NULL,
    load_status                     text            NOT NULL DEFAULT 'Draft',
    draft_version                   integer         NOT NULL DEFAULT 1,
    idempotency_key                 text            NULL,
    first_published_at_utc          timestamptz     NULL,
    created_at_utc                  timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz     NOT NULL DEFAULT now(),
    is_deleted                      boolean         NOT NULL DEFAULT false,
    deleted_at_utc                  timestamptz     NULL,
    deleted_by_actor_user_id        uuid            NULL,
    deletion_reason                 text            NULL,

    shipper_reference_number        text            NULL,
    external_client_id              uuid            NULL,
    external_client_name            text            NULL,
    external_client_reference       text            NULL,

    primary_cargo_category_id       uuid            NULL,
    custom_cargo_category_name      text            NULL,
    weight_input_mode               text            NULL,
    entered_weight_value            numeric(12,3)   NULL,
    preferred_weight_unit_id        uuid            NULL,
    estimated_total_weight_kg       numeric(12,2)   NULL,
    estimated_total_volume_cbm      numeric(10,3)   NULL,

    pickup_window_start_utc         timestamptz     NULL,
    pickup_window_end_utc           timestamptz     NULL,
    delivery_deadline_utc           timestamptz     NULL,
    estimated_distance_km           numeric(8,2)    NULL,
    estimated_duration_minutes      integer         NULL,
    route_polyline                  text            NULL,
    route_computed_at_utc           timestamptz     NULL,

    truck_type_selection_mode       text            NOT NULL DEFAULT 'Standard',
    selected_preset_id              uuid            NULL,
    truck_type_id                   uuid            NULL,
    custom_truck_specification      text            NULL,
    body_type_id                    uuid            NULL,
    trailer_type_id                 uuid            NULL,
    required_temp_min_c             numeric(5,2)    NULL,
    required_temp_max_c             numeric(5,2)    NULL,
    temp_control_mode               text            NULL,
    requires_special_permit         boolean         NOT NULL DEFAULT false,
    handling_instructions           text            NULL,

    declared_cargo_value            numeric(14,2)   NULL,
    declared_cargo_currency_code    char(3)         NULL,
    is_negotiable                   boolean         NOT NULL DEFAULT false,
    freight_price_amount            numeric(12,2)   NULL,
    load_currency                   char(3)         NULL,

    CONSTRAINT pk_loads PRIMARY KEY (load_id),

    CONSTRAINT fk_loads_external_client FOREIGN KEY (external_client_id)
        REFERENCES transport_requests.partner_clients (partner_client_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_source_load FOREIGN KEY (source_load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE SET NULL,

    CONSTRAINT fk_loads_cargo_category FOREIGN KEY (primary_cargo_category_id)
        REFERENCES administration.cargo_categories (cargo_category_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_weight_unit FOREIGN KEY (preferred_weight_unit_id)
        REFERENCES administration.measurement_units (unit_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_vehicle_preset FOREIGN KEY (selected_preset_id)
        REFERENCES administration.vehicle_presets (preset_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_truck_type FOREIGN KEY (truck_type_id)
        REFERENCES administration.truck_types (truck_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_body_type FOREIGN KEY (body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_trailer_type FOREIGN KEY (trailer_type_id)
        REFERENCES administration.trailer_types (trailer_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_declared_currency FOREIGN KEY (declared_cargo_currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_load_currency FOREIGN KEY (load_currency)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,

    CONSTRAINT chk_loads_source CHECK (load_source IN ('ShipperLoad', 'Outbound')),
    CONSTRAINT chk_loads_booking_model CHECK (booking_model IN ('Spot', 'Contract')),
    CONSTRAINT chk_loads_status CHECK (load_status IN (
        'Draft', 'Published', 'Suspended',
        'EscrowFunded', 'InTransit', 'Completed', 'Cancelled', 'Disputed'
    )),
    CONSTRAINT chk_loads_weight_input_mode CHECK (
        weight_input_mode IS NULL OR weight_input_mode IN ('ItemizedWeightRequired', 'EstimatedTotalWeightAllowed')
    ),
    CONSTRAINT chk_loads_truck_selection_mode CHECK (
        truck_type_selection_mode IN ('Standard', 'CustomCombination')
    ),
    CONSTRAINT chk_loads_temp_control_mode CHECK (
        temp_control_mode IS NULL OR temp_control_mode IN ('Continuous', 'StartStop')
    ),
    CONSTRAINT chk_loads_draft_version CHECK (draft_version >= 1),
    CONSTRAINT chk_loads_soft_delete_consistency CHECK (
        (is_deleted = false AND deleted_at_utc IS NULL AND deleted_by_actor_user_id IS NULL) OR
        (is_deleted = true  AND deleted_at_utc IS NOT NULL AND deleted_by_actor_user_id IS NOT NULL)
    ),
    CONSTRAINT chk_loads_source_field_isolation CHECK (
        (load_source = 'ShipperLoad' AND external_client_id IS NULL AND external_client_name IS NULL AND external_client_reference IS NULL)
        OR
        (load_source = 'Outbound' AND shipper_reference_number IS NULL)
    ),
    CONSTRAINT chk_loads_positive_metrics CHECK (
        (entered_weight_value IS NULL OR entered_weight_value > 0) AND
        (estimated_total_weight_kg IS NULL OR estimated_total_weight_kg > 0) AND
        (estimated_total_volume_cbm IS NULL OR estimated_total_volume_cbm > 0) AND
        (estimated_distance_km IS NULL OR estimated_distance_km >= 0) AND
        (estimated_duration_minutes IS NULL OR estimated_duration_minutes >= 0) AND
        (declared_cargo_value IS NULL OR declared_cargo_value >= 0) AND
        (freight_price_amount IS NULL OR freight_price_amount > 0)
    ),
    CONSTRAINT chk_loads_time_windows CHECK (
        (pickup_window_start_utc IS NULL OR pickup_window_end_utc IS NULL OR pickup_window_end_utc >= pickup_window_start_utc) AND
        (pickup_window_start_utc IS NULL OR delivery_deadline_utc IS NULL OR delivery_deadline_utc >= pickup_window_start_utc)
    ),
    CONSTRAINT chk_loads_temp_consistency CHECK (
        (required_temp_min_c IS NULL AND required_temp_max_c IS NULL AND temp_control_mode IS NULL)
        OR
        (required_temp_min_c IS NOT NULL AND temp_control_mode IS NOT NULL AND (required_temp_max_c IS NULL OR required_temp_max_c >= required_temp_min_c))
    ),
    CONSTRAINT chk_loads_declared_cargo_currency CHECK (
        declared_cargo_value IS NULL OR declared_cargo_currency_code IS NOT NULL
    ),
    CONSTRAINT chk_loads_publish_readiness CHECK (
        load_status = 'Draft'
        OR (load_status = 'Cancelled' AND first_published_at_utc IS NULL)
        OR (
            first_published_at_utc IS NOT NULL
            AND primary_cargo_category_id IS NOT NULL
            AND weight_input_mode IS NOT NULL
            AND estimated_total_weight_kg IS NOT NULL AND estimated_total_weight_kg > 0
            AND pickup_window_start_utc IS NOT NULL
            AND pickup_window_end_utc IS NOT NULL
            AND load_currency IS NOT NULL
            AND (load_source <> 'Outbound' OR (external_client_name IS NOT NULL AND btrim(external_client_name) <> ''))
            AND (
                is_negotiable = true
                OR (
                    freight_price_amount IS NOT NULL AND freight_price_amount > 0
                    AND truck_type_id IS NOT NULL
                    AND (body_type_id IS NOT NULL OR trailer_type_id IS NOT NULL OR custom_truck_specification IS NOT NULL)
                )
            )
        )
    )
);

CREATE UNIQUE INDEX uq_loads_public_load_number
    ON transport_requests.loads (public_load_number);

CREATE UNIQUE INDEX uq_loads_owner_idempotency
    ON transport_requests.loads (owner_account_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

CREATE INDEX ix_loads_owner_status_updated
    ON transport_requests.loads (owner_account_id, load_status, updated_at_utc DESC)
    WHERE is_deleted = false;

CREATE INDEX ix_loads_marketplace_published
    ON transport_requests.loads (load_currency, truck_type_id, pickup_window_start_utc)
    WHERE load_status = 'Published' AND is_deleted = false;

CREATE INDEX ix_loads_shipper_ref
    ON transport_requests.loads (owner_account_id, shipper_reference_number)
    WHERE shipper_reference_number IS NOT NULL AND is_deleted = false;

CREATE INDEX ix_loads_external_client
    ON transport_requests.loads (external_client_id)
    WHERE external_client_id IS NOT NULL AND is_deleted = false;

CREATE INDEX ix_loads_admin_status_updated
    ON transport_requests.loads (load_status, updated_at_utc DESC)
    WHERE is_deleted = false;

CREATE INDEX ix_loads_custom_promotion
    ON transport_requests.loads (updated_at_utc DESC)
    WHERE (custom_cargo_category_name IS NOT NULL OR custom_truck_specification IS NOT NULL)
      AND is_deleted = false;

-- 19. transport_requests.load_status_history (Append-Only)
CREATE TABLE transport_requests.load_status_history (
    history_id                  uuid        NOT NULL DEFAULT gen_random_uuid(),
    load_id                     uuid        NOT NULL,
    from_status                 text        NULL,
    to_status                   text        NOT NULL,
    changed_by_account_id       uuid        NULL,
    changed_by_actor_user_id    uuid        NULL,
    actor_role                  text        NOT NULL,
    reason_code                 text        NULL,
    reason_notes                text        NULL,
    occurred_at_utc             timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_load_status_history PRIMARY KEY (history_id),
    CONSTRAINT fk_load_status_history_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE RESTRICT,
    CONSTRAINT chk_load_status_history_from CHECK (from_status IS NULL OR from_status IN (
        'Draft', 'Published', 'Suspended',
        'EscrowFunded', 'InTransit', 'Completed', 'Cancelled', 'Disputed'
    )),
    CONSTRAINT chk_load_status_history_to CHECK (to_status IN (
        'Draft', 'Published', 'Suspended',
        'EscrowFunded', 'InTransit', 'Completed', 'Cancelled', 'Disputed'
    )),
    CONSTRAINT chk_load_status_history_actor_role CHECK (actor_role IN (
        'ShipperOwner', 'PartnerDispatcher', 'Driver', 'Admin', 'FinanceAdmin', 'SuperAdmin', 'System'
    )),
    CONSTRAINT chk_load_status_history_actor_identity CHECK (
        changed_by_account_id IS NOT NULL
        OR changed_by_actor_user_id IS NOT NULL
        OR actor_role = 'System'
    )
);

CREATE INDEX ix_load_status_history_load_time
    ON transport_requests.load_status_history (load_id, occurred_at_utc DESC);

CREATE OR REPLACE FUNCTION transport_requests.fn_prevent_mutation_append_only()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Table %.% is append-only; % operations are forbidden.',
        TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP;
END;
$$;

CREATE TRIGGER trg_load_status_history_append_only
    BEFORE UPDATE OR DELETE ON transport_requests.load_status_history
    FOR EACH ROW
    EXECUTE FUNCTION transport_requests.fn_prevent_mutation_append_only();

-- 20. transport_requests.load_handling_requirements
CREATE TABLE transport_requests.load_handling_requirements (
    load_id             uuid        NOT NULL,
    requirement_id      uuid        NOT NULL,
    is_mandatory        boolean     NOT NULL DEFAULT true,
    created_at_utc      timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_load_handling_requirements PRIMARY KEY (load_id, requirement_id),
    CONSTRAINT fk_lhr_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE CASCADE,
    CONSTRAINT fk_lhr_requirement FOREIGN KEY (requirement_id)
        REFERENCES administration.handling_requirements (requirement_id) ON DELETE RESTRICT
);

-- 21. transport_requests.load_locations
CREATE TABLE transport_requests.load_locations (
    load_location_id        uuid                    NOT NULL DEFAULT gen_random_uuid(),
    load_id                 uuid                    NOT NULL,
    location_type           text                    NOT NULL,
    sequence_order          integer                 NOT NULL,

    region_id               uuid                    NULL,
    city_id                 uuid                    NULL,
    logistics_hub_id        uuid                    NULL,
    custom_city_name        text                    NULL,
    district_id             uuid                    NULL,
    custom_district_name    text                    NULL,

    latitude                numeric(9,6)            NULL,
    longitude               numeric(9,6)            NULL,
    location_point          geography(Point, 4326)  NULL,
    coordinate_precision    text                    NULL,

    facility_name           text                    NULL,
    address_line            text                    NULL,
    location_landmark_notes text                    NULL,

    window_start_utc        timestamptz             NULL,
    window_end_utc          timestamptz             NULL,

    contact_name            text                    NULL,
    contact_phone           text                    NULL,

    CONSTRAINT pk_load_locations PRIMARY KEY (load_location_id),
    CONSTRAINT fk_load_locations_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE CASCADE,
    CONSTRAINT fk_load_locations_region FOREIGN KEY (region_id)
        REFERENCES administration.regions (region_id) ON DELETE RESTRICT,
    CONSTRAINT fk_load_locations_city FOREIGN KEY (city_id)
        REFERENCES administration.cities (city_id) ON DELETE RESTRICT,
    CONSTRAINT fk_load_locations_logistics_hub FOREIGN KEY (logistics_hub_id)
        REFERENCES administration.logistics_hubs (hub_id) ON DELETE RESTRICT,
    CONSTRAINT fk_load_locations_district FOREIGN KEY (district_id)
        REFERENCES administration.districts (district_id) ON DELETE RESTRICT,

    CONSTRAINT uq_load_locations_load_sequence UNIQUE (load_id, sequence_order),

    CONSTRAINT chk_load_locations_type CHECK (location_type IN ('Pickup', 'Dropoff')),
    CONSTRAINT chk_load_locations_sequence CHECK (sequence_order >= 1),
    CONSTRAINT chk_load_locations_coord_precision CHECK (
        coordinate_precision IS NULL OR coordinate_precision IN ('ExactPin', 'CityCenterApprox')
    ),
    CONSTRAINT chk_load_locations_lat_lon_pair CHECK (
        (latitude IS NULL AND longitude IS NULL AND coordinate_precision IS NULL)
        OR
        (
            latitude IS NOT NULL AND longitude IS NOT NULL AND coordinate_precision IS NOT NULL
            AND latitude BETWEEN -90 AND 90
            AND longitude BETWEEN -180 AND 180
        )
    ),
    CONSTRAINT chk_load_locations_windows CHECK (
        window_start_utc IS NULL OR window_end_utc IS NULL OR window_end_utc >= window_start_utc
    )
);

CREATE OR REPLACE FUNCTION transport_requests.fn_sync_load_location_point()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.latitude IS NULL OR NEW.longitude IS NULL THEN
        NEW.location_point := NULL;
    ELSE
        NEW.location_point := ST_SetSRID(
            ST_MakePoint(NEW.longitude::double precision, NEW.latitude::double precision),
            4326
        )::geography;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_load_locations_sync_point
    BEFORE INSERT OR UPDATE OF latitude, longitude ON transport_requests.load_locations
    FOR EACH ROW
    EXECUTE FUNCTION transport_requests.fn_sync_load_location_point();

CREATE INDEX ix_load_locations_city_type
    ON transport_requests.load_locations (city_id, location_type, load_id)
    WHERE city_id IS NOT NULL;

CREATE INDEX ix_load_locations_hub_type
    ON transport_requests.load_locations (logistics_hub_id, location_type, load_id)
    WHERE logistics_hub_id IS NOT NULL;

CREATE INDEX ix_load_locations_region_type
    ON transport_requests.load_locations (region_id, location_type, load_id)
    WHERE region_id IS NOT NULL;

CREATE INDEX ix_load_locations_geog
    ON transport_requests.load_locations USING GIST (location_point)
    WHERE location_point IS NOT NULL;

CREATE INDEX ix_load_locations_custom_promotion
    ON transport_requests.load_locations (load_id)
    WHERE custom_city_name IS NOT NULL OR custom_district_name IS NOT NULL;

-- 22. transport_requests.load_items
CREATE TABLE transport_requests.load_items (
    load_item_id                uuid            NOT NULL DEFAULT gen_random_uuid(),
    load_id                     uuid            NOT NULL,
    item_order                  integer         NOT NULL,
    pickup_location_id          uuid            NULL,
    dropoff_location_id         uuid            NULL,
    item_description            text            NULL,
    quantity                    numeric(12,2)   NULL,
    packaging_unit_id           uuid            NULL,
    custom_packaging_unit_name  text            NULL,
    unit_weight_kg              numeric(10,3)   NULL,
    total_item_weight_kg        numeric(12,2)   NULL,
    length_cm                   numeric(8,2)    NULL,
    width_cm                    numeric(8,2)    NULL,
    height_cm                   numeric(8,2)    NULL,
    unit_volume_cbm             numeric(10,4)   NULL,
    is_stackable                boolean         NOT NULL DEFAULT true,
    notes                       text            NULL,

    CONSTRAINT pk_load_items PRIMARY KEY (load_item_id),
    CONSTRAINT fk_load_items_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE CASCADE,
    CONSTRAINT fk_load_items_pickup_location FOREIGN KEY (pickup_location_id)
        REFERENCES transport_requests.load_locations (load_location_id) ON DELETE SET NULL,
    CONSTRAINT fk_load_items_dropoff_location FOREIGN KEY (dropoff_location_id)
        REFERENCES transport_requests.load_locations (load_location_id) ON DELETE SET NULL,
    CONSTRAINT fk_load_items_packaging_unit FOREIGN KEY (packaging_unit_id)
        REFERENCES administration.packaging_units (packaging_unit_id) ON DELETE RESTRICT,

    CONSTRAINT uq_load_items_load_order UNIQUE (load_id, item_order),

    CONSTRAINT chk_load_items_order CHECK (item_order >= 1),
    CONSTRAINT chk_load_items_positive_values CHECK (
        (quantity IS NULL OR quantity > 0) AND
        (unit_weight_kg IS NULL OR unit_weight_kg > 0) AND
        (total_item_weight_kg IS NULL OR total_item_weight_kg > 0) AND
        (unit_volume_cbm IS NULL OR unit_volume_cbm > 0)
    ),
    CONSTRAINT chk_load_items_dimensions_all_or_none CHECK (
        (length_cm IS NULL AND width_cm IS NULL AND height_cm IS NULL)
        OR
        (
            length_cm IS NOT NULL AND width_cm IS NOT NULL AND height_cm IS NOT NULL
            AND length_cm > 0 AND width_cm > 0 AND height_cm > 0
        )
    ),
    CONSTRAINT chk_load_items_distinct_locations CHECK (
        pickup_location_id IS NULL OR dropoff_location_id IS NULL OR pickup_location_id <> dropoff_location_id
    )
);

CREATE INDEX ix_load_items_packaging_unit
    ON transport_requests.load_items (packaging_unit_id)
    WHERE packaging_unit_id IS NOT NULL;

CREATE INDEX ix_load_items_pickup_loc
    ON transport_requests.load_items (pickup_location_id)
    WHERE pickup_location_id IS NOT NULL;

CREATE INDEX ix_load_items_dropoff_loc
    ON transport_requests.load_items (dropoff_location_id)
    WHERE dropoff_location_id IS NOT NULL;

CREATE INDEX ix_load_items_custom_packaging
    ON transport_requests.load_items (load_id)
    WHERE custom_packaging_unit_name IS NOT NULL;

-- 23. transport_requests.load_attachments
CREATE TABLE transport_requests.load_attachments (
    attachment_id               uuid        NOT NULL DEFAULT gen_random_uuid(),
    load_id                     uuid        NOT NULL,
    uploaded_by_account_id      uuid        NOT NULL,
    attachment_category         text        NOT NULL,
    document_type_id            uuid        NULL,
    custom_document_type_name   text        NULL,
    display_order               integer     NOT NULL DEFAULT 1,

    original_file_name          text        NOT NULL,
    mime_type                   text        NOT NULL,
    file_extension              text        NOT NULL,
    file_size_bytes             bigint      NOT NULL,
    file_hash_sha256            char(64)    NULL,

    storage_bucket              text        NOT NULL,
    storage_object_key          text        NOT NULL,
    upload_status               text        NOT NULL DEFAULT 'PendingUpload',
    scan_status                 text        NOT NULL DEFAULT 'Pending',
    quarantined_reason          text        NULL,
    moderated_by_admin_user_id  uuid        NULL,
    moderated_at_utc            timestamptz NULL,

    created_at_utc              timestamptz NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz NOT NULL DEFAULT now(),
    is_deleted                  boolean     NOT NULL DEFAULT false,
    deleted_at_utc              timestamptz NULL,

    CONSTRAINT pk_load_attachments PRIMARY KEY (attachment_id),
    CONSTRAINT fk_load_attachments_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE CASCADE,
    CONSTRAINT fk_load_attachments_doc_type FOREIGN KEY (document_type_id)
        REFERENCES administration.document_types (document_type_id) ON DELETE RESTRICT,

    CONSTRAINT chk_load_attachments_category CHECK (
        attachment_category IN ('CargoPhoto', 'SupportingDocument')
    ),
    CONSTRAINT chk_load_attachments_doc_type_rule CHECK (
        (attachment_category = 'CargoPhoto' AND document_type_id IS NULL AND custom_document_type_name IS NULL)
        OR
        (attachment_category = 'SupportingDocument' AND document_type_id IS NOT NULL)
    ),
    CONSTRAINT chk_load_attachments_display_order CHECK (display_order >= 1),
    CONSTRAINT chk_load_attachments_filename_nonempty CHECK (btrim(original_file_name) <> ''),
    CONSTRAINT chk_load_attachments_mime_by_category CHECK (
        (
            attachment_category = 'CargoPhoto'
            AND mime_type IN ('image/jpeg', 'image/png', 'image/webp')
            AND file_extension IN ('jpg', 'jpeg', 'png', 'webp')
        )
        OR
        (
            attachment_category = 'SupportingDocument'
            AND mime_type IN ('application/pdf', 'image/jpeg', 'image/png')
            AND file_extension IN ('pdf', 'jpg', 'jpeg', 'png')
        )
    ),
    CONSTRAINT chk_load_attachments_file_size CHECK (
        file_size_bytes > 0
        AND (
            (attachment_category = 'CargoPhoto' AND file_size_bytes <= 10485760)
            OR
            (attachment_category = 'SupportingDocument' AND file_size_bytes <= 26214400)
        )
    ),
    CONSTRAINT chk_load_attachments_upload_status CHECK (
        upload_status IN ('PendingUpload', 'Uploaded', 'Failed')
    ),
    CONSTRAINT chk_load_attachments_scan_status CHECK (
        scan_status IN ('Pending', 'Clean', 'Quarantined')
    ),
    CONSTRAINT chk_load_attachments_moderation CHECK (
        scan_status <> 'Quarantined' OR btrim(COALESCE(quarantined_reason, '')) <> ''
    ),
    CONSTRAINT chk_load_attachments_soft_delete CHECK (
        (is_deleted = false AND deleted_at_utc IS NULL) OR
        (is_deleted = true  AND deleted_at_utc IS NOT NULL)
    )
);

CREATE UNIQUE INDEX uq_load_attachments_storage_object
    ON transport_requests.load_attachments (storage_bucket, storage_object_key);

CREATE UNIQUE INDEX uq_load_attachments_load_hash
    ON transport_requests.load_attachments (load_id, file_hash_sha256)
    WHERE file_hash_sha256 IS NOT NULL AND is_deleted = false;

CREATE UNIQUE INDEX uq_load_attachments_display_order
    ON transport_requests.load_attachments (load_id, attachment_category, display_order)
    WHERE is_deleted = false;

CREATE INDEX ix_load_attachments_active_read
    ON transport_requests.load_attachments (load_id, attachment_category, upload_status, scan_status, display_order)
    WHERE is_deleted = false;

CREATE INDEX ix_load_attachments_custom_doc_type
    ON transport_requests.load_attachments (load_id)
    WHERE custom_document_type_name IS NOT NULL AND is_deleted = false;

-- 24. transport_requests.outbox_messages (Transactional Outbox owned by TransportRequests)
CREATE TABLE IF NOT EXISTS transport_requests.outbox_messages (
    outbox_message_id     uuid        NOT NULL DEFAULT gen_random_uuid(),
    message_id            uuid        NOT NULL DEFAULT gen_random_uuid(),
    event_type            text        NOT NULL,
    destination           text        NOT NULL DEFAULT 'Administration',
    source_operation_type text        NOT NULL,
    source_operation_id   uuid        NOT NULL,
    payload_json          jsonb       NOT NULL,
    message_status        text        NOT NULL DEFAULT 'Pending',
    attempt_count         integer     NOT NULL DEFAULT 0,
    max_attempts          integer     NOT NULL DEFAULT 5,
    next_retry_at_utc     timestamptz NULL,
    last_attempt_at_utc   timestamptz NULL,
    lease_token           uuid        NULL,
    lease_expires_at_utc  timestamptz NULL,
    worker_id             text        NULL,
    published_at_utc      timestamptz NULL,
    dead_lettered_at_utc  timestamptz NULL,
    last_error_code       text        NULL,
    last_error_message    text        NULL,
    concurrency_version   integer     NOT NULL DEFAULT 1,
    created_at_utc        timestamptz NOT NULL DEFAULT now(),
    updated_at_utc        timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_tr_outbox_messages PRIMARY KEY (outbox_message_id),
    CONSTRAINT uq_tr_outbox_message_id UNIQUE (message_id),
    CONSTRAINT chk_tr_outbox_status CHECK (message_status IN ('Pending', 'Publishing', 'RetryScheduled', 'Published', 'DeadLetter')),
    CONSTRAINT chk_tr_outbox_attempts CHECK (attempt_count >= 0 AND max_attempts >= 1 AND attempt_count <= max_attempts),
    CONSTRAINT chk_tr_outbox_payload CHECK (jsonb_typeof(payload_json) = 'object'),
    CONSTRAINT chk_tr_outbox_retry_ts CHECK (
        (message_status = 'RetryScheduled' AND next_retry_at_utc IS NOT NULL)
        OR
        (message_status <> 'RetryScheduled' AND next_retry_at_utc IS NULL)
    ),
    CONSTRAINT chk_tr_outbox_dead_letter_ts CHECK (
        (message_status = 'DeadLetter' AND dead_lettered_at_utc IS NOT NULL)
        OR
        (message_status <> 'DeadLetter' AND dead_lettered_at_utc IS NULL)
    ),
    CONSTRAINT chk_tr_outbox_version CHECK (concurrency_version >= 1)
);

CREATE INDEX IF NOT EXISTS ix_tr_outbox_pending
    ON transport_requests.outbox_messages (created_at_utc)
    WHERE message_status = 'Pending';

CREATE INDEX IF NOT EXISTS ix_tr_outbox_retry_due
    ON transport_requests.outbox_messages (next_retry_at_utc)
    WHERE message_status = 'RetryScheduled';

CREATE INDEX IF NOT EXISTS ix_tr_outbox_dead_letter
    ON transport_requests.outbox_messages (dead_lettered_at_utc DESC)
    WHERE message_status = 'DeadLetter';

COMMIT;
