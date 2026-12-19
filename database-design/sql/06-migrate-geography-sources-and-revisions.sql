-- ============================================================================
-- Hamoola Central Database — Phase 1: Geographic Sources & Boundary Revisions
-- Reference: 07-Geographic-Sources-and-Boundary-Architecture-Refined.md
-- Strictly Additive & Idempotent Migration:
--   * Preserves 100% of existing countries.boundary_geom & regions.boundary_geom
--   * Preserves all PH01-PH09 & ShipperApp contracts
--   * Adds 4 tables + evolves geo_import_batches:
--       1) administration.geo_sources
--       2) administration.geo_source_coverage_rules
--       3) administration.geo_source_entity_mappings
--       4) administration.geo_boundary_revisions (Zero-Duplicate Live-Cache Swap)
--       5) administration.geo_import_batches (workflow status + separate dates + legal flags)
-- ============================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS postgis;

-- ----------------------------------------------------------------------------
-- 1. Arabic/Latin Immutable Normalization Helper (used by matching + search)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION administration.fn_normalize_geo_text(raw_text text)
RETURNS text
LANGUAGE sql
IMMUTABLE
STRICT
AS $$
    SELECT btrim(
        regexp_replace(
            translate(
                regexp_replace(
                    lower(raw_text),
                    '[\u064B-\u065F\u0670\u0640\u0300-\u036F]',
                    '',
                    'g'
                ),
                'أإآٱىة',
                'ااايه'
            ),
            '\s+',
            ' ',
            'g'
        )
    );
$$;

-- ----------------------------------------------------------------------------
-- 2. administration.geo_sources
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS administration.geo_sources (
    source_id              uuid        NOT NULL DEFAULT gen_random_uuid(),
    source_code            text        NOT NULL,
    name_ar                text        NOT NULL,
    name_en                text        NOT NULL,
    producer_name          text        NOT NULL,
    official_url           text        NOT NULL,
    adapter_key            text        NOT NULL DEFAULT 'NONE',
    data_category          text        NOT NULL DEFAULT 'Boundaries',
    default_license_code   text        NOT NULL,
    license_url            text        NULL,
    allows_commercial_use  boolean     NOT NULL,
    has_share_alike        boolean     NOT NULL,
    attribution_template   text        NOT NULL,
    trust_tier             text        NOT NULL DEFAULT 'Institutional',
    is_active              boolean     NOT NULL DEFAULT true,
    created_at_utc         timestamptz NOT NULL DEFAULT now(),
    updated_at_utc         timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_geo_sources PRIMARY KEY (source_id),
    CONSTRAINT uq_geo_sources_code UNIQUE (source_code),
    CONSTRAINT chk_geo_sources_code_fmt CHECK (source_code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_geo_sources_adapter CHECK (adapter_key IN ('OCHA_HDX_CKAN', 'GEOBOUNDARIES_V6', 'OSM_OVERPASS_COMPARE', 'NONE')),
    CONSTRAINT chk_geo_sources_category CHECK (data_category IN ('Boundaries', 'Places', 'Hubs', 'Mixed')),
    CONSTRAINT chk_geo_sources_trust CHECK (trust_tier IN ('Authoritative', 'Institutional', 'Community', 'Restricted')),
    CONSTRAINT chk_geo_sources_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(producer_name) <> ''
        AND btrim(official_url) <> '' AND btrim(default_license_code) <> ''
        AND btrim(attribution_template) <> ''
    )
);

-- ----------------------------------------------------------------------------
-- 3. administration.geo_source_coverage_rules
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS administration.geo_source_coverage_rules (
    rule_id                    uuid        NOT NULL DEFAULT gen_random_uuid(),
    source_id                  uuid        NOT NULL,
    country_id                 uuid        NOT NULL,
    external_level_code        text        NOT NULL,
    external_level_rank        smallint    NOT NULL,
    target_scope               text        NOT NULL,
    dataset_ref                text        NOT NULL,
    preference_role            text        NOT NULL,
    license_code_override      text        NULL,
    allows_commercial_override boolean     NULL,
    has_share_alike_override   boolean     NULL,
    attribution_override       text        NULL,
    notes                      text        NULL,
    is_active                  boolean     NOT NULL DEFAULT true,
    created_at_utc             timestamptz NOT NULL DEFAULT now(),
    updated_at_utc             timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_geo_source_coverage_rules PRIMARY KEY (rule_id),
    CONSTRAINT fk_gscr_source FOREIGN KEY (source_id)
        REFERENCES administration.geo_sources (source_id) ON DELETE RESTRICT,
    CONSTRAINT fk_gscr_country FOREIGN KEY (country_id)
        REFERENCES administration.countries (country_id) ON DELETE RESTRICT,
    CONSTRAINT uq_gscr_source_country_scope_level UNIQUE (source_id, country_id, target_scope, external_level_code),
    CONSTRAINT chk_gscr_rank CHECK (external_level_rank >= 0),
    CONSTRAINT chk_gscr_target_scope CHECK (target_scope IN ('Country', 'Region_L1', 'Region_L2', 'District', 'City', 'LogisticsHub')),
    CONSTRAINT chk_gscr_pref_role CHECK (preference_role IN ('Primary', 'SecondaryCompare', 'Fallback', 'Blocked')),
    CONSTRAINT chk_gscr_nonempty CHECK (btrim(external_level_code) <> '' AND btrim(dataset_ref) <> '')
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_gscr_primary_per_scope
    ON administration.geo_source_coverage_rules (country_id, target_scope)
    WHERE preference_role = 'Primary' AND is_active = true;

-- DB-layer license invariant: never allow non-commercial sources as active, nor ODbL as Primary
CREATE OR REPLACE FUNCTION administration.fn_guard_geo_source_coverage_rule()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_allows_comm boolean;
    v_has_sa boolean;
BEGIN
    SELECT
        COALESCE(NEW.allows_commercial_override, gs.allows_commercial_use),
        COALESCE(NEW.has_share_alike_override, gs.has_share_alike)
    INTO v_allows_comm, v_has_sa
    FROM administration.geo_sources gs
    WHERE gs.source_id = NEW.source_id;

    IF v_allows_comm IS FALSE AND NEW.preference_role <> 'Blocked' THEN
        RAISE EXCEPTION 'Non-commercial geographic source cannot be assigned role % (only Blocked is permitted).', NEW.preference_role;
    END IF;

    IF v_has_sa IS TRUE AND NEW.preference_role = 'Primary' AND NEW.target_scope IN ('Country', 'Region_L1', 'Region_L2') THEN
        RAISE EXCEPTION 'Share-Alike (ODbL) source cannot be marked Primary for live boundary scope %.', NEW.target_scope;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_gscr_guard_license ON administration.geo_source_coverage_rules;
CREATE TRIGGER trg_gscr_guard_license
    BEFORE INSERT OR UPDATE ON administration.geo_source_coverage_rules
    FOR EACH ROW
    EXECUTE FUNCTION administration.fn_guard_geo_source_coverage_rule();

-- ----------------------------------------------------------------------------
-- 4. administration.geo_source_entity_mappings (External P-Code / ISO Crosswalk)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS administration.geo_source_entity_mappings (
    mapping_id           uuid          NOT NULL DEFAULT gen_random_uuid(),
    source_id            uuid          NOT NULL,
    country_id           uuid          NOT NULL,
    target_scope         text          NOT NULL,
    target_entity_id     uuid          NOT NULL,
    external_code        text          NOT NULL,
    external_parent_code text          NULL,
    external_name        text          NULL,
    match_confidence     numeric(4,3)  NOT NULL DEFAULT 1.000,
    is_verified          boolean       NOT NULL DEFAULT false,
    created_at_utc       timestamptz   NOT NULL DEFAULT now(),
    updated_at_utc       timestamptz   NOT NULL DEFAULT now(),

    CONSTRAINT pk_geo_source_entity_mappings PRIMARY KEY (mapping_id),
    CONSTRAINT fk_gsem_source FOREIGN KEY (source_id)
        REFERENCES administration.geo_sources (source_id) ON DELETE RESTRICT,
    CONSTRAINT fk_gsem_country FOREIGN KEY (country_id)
        REFERENCES administration.countries (country_id) ON DELETE RESTRICT,
    CONSTRAINT chk_gsem_scope CHECK (target_scope IN ('Country', 'Region', 'City', 'LogisticsHub')),
    CONSTRAINT chk_gsem_conf CHECK (match_confidence >= 0 AND match_confidence <= 1),
    CONSTRAINT chk_gsem_code_nonempty CHECK (btrim(external_code) <> ''),
    CONSTRAINT uq_gsem_source_scope_code UNIQUE (source_id, country_id, target_scope, external_code),
    CONSTRAINT uq_gsem_source_entity UNIQUE (source_id, target_scope, target_entity_id)
);

CREATE INDEX IF NOT EXISTS ix_gsem_target_entity
    ON administration.geo_source_entity_mappings (target_scope, target_entity_id);

-- ----------------------------------------------------------------------------
-- 5. Evolve administration.geo_import_batches (Replaces FetchRuns + DraftBatches)
-- ----------------------------------------------------------------------------
ALTER TABLE administration.geo_import_batches
    ADD COLUMN IF NOT EXISTS source_id                uuid        NULL,
    ADD COLUMN IF NOT EXISTS coverage_rule_id         uuid        NULL,
    ADD COLUMN IF NOT EXISTS country_id               uuid        NULL,
    ADD COLUMN IF NOT EXISTS target_scope             text        NULL,
    ADD COLUMN IF NOT EXISTS status                   text        NOT NULL DEFAULT 'Approved',
    ADD COLUMN IF NOT EXISTS package_modified_at_utc  timestamptz NULL,
    ADD COLUMN IF NOT EXISTS geometry_as_of_date      date        NULL,
    ADD COLUMN IF NOT EXISTS legal_review_required    boolean     NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS legal_review_notes       text        NULL,
    ADD COLUMN IF NOT EXISTS approved_by_actor_id     uuid        NULL,
    ADD COLUMN IF NOT EXISTS approved_at_utc          timestamptz NULL,
    ADD COLUMN IF NOT EXISTS rejection_reason         text        NULL,
    ADD COLUMN IF NOT EXISTS payload_sha256           text        NULL;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_gib_source') THEN
        ALTER TABLE administration.geo_import_batches
            ADD CONSTRAINT fk_gib_source FOREIGN KEY (source_id)
                REFERENCES administration.geo_sources (source_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_gib_coverage_rule') THEN
        ALTER TABLE administration.geo_import_batches
            ADD CONSTRAINT fk_gib_coverage_rule FOREIGN KEY (coverage_rule_id)
                REFERENCES administration.geo_source_coverage_rules (rule_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_gib_country') THEN
        ALTER TABLE administration.geo_import_batches
            ADD CONSTRAINT fk_gib_country FOREIGN KEY (country_id)
                REFERENCES administration.countries (country_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_gib_target_scope') THEN
        ALTER TABLE administration.geo_import_batches
            ADD CONSTRAINT chk_gib_target_scope CHECK (
                target_scope IS NULL OR target_scope IN ('Country', 'Region_L1', 'Region_L2', 'Mixed')
            );
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_gib_status') THEN
        ALTER TABLE administration.geo_import_batches
            ADD CONSTRAINT chk_gib_status CHECK (
                status IN ('Fetching', 'ValidationFailed', 'ReadyForReview', 'Approved', 'PartiallyApproved', 'Rejected')
            );
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 6. administration.geo_boundary_revisions (Zero-Duplicate Live-Cache Swap)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS administration.geo_boundary_revisions (
    revision_id                uuid          NOT NULL DEFAULT gen_random_uuid(),
    batch_id                   uuid          NOT NULL,
    target_level               text          NOT NULL,
    target_id                  uuid          NOT NULL,
    revision_no                integer       NOT NULL,
    status                     text          NOT NULL,
    boundary_quality           text          NOT NULL,
    boundary_geom              geometry(MultiPolygon, 4326) NULL,
    is_geometry_pruned         boolean       NOT NULL DEFAULT false,
    geometry_pruned_at_utc     timestamptz   NULL,
    external_code              text          NULL,
    external_name              text          NULL,
    match_method               text          NULL,
    match_confidence           numeric(4,3)  NULL,
    iou_score                  numeric(6,5)  NULL,
    sym_diff_area_km2          numeric(12,4) NULL,
    hausdorff_distance_m       numeric(12,2) NULL,
    impacted_children_count    integer       NOT NULL DEFAULT 0,
    is_valid_geom              boolean       NOT NULL DEFAULT true,
    validation_summary         text          NULL,
    restored_from_revision_id  uuid          NULL,
    reviewed_by_actor_id       uuid          NULL,
    reviewed_at_utc            timestamptz   NULL,
    review_note                text          NULL,
    created_at_utc             timestamptz   NOT NULL DEFAULT now(),

    CONSTRAINT pk_geo_boundary_revisions PRIMARY KEY (revision_id),
    CONSTRAINT fk_gbr_batch FOREIGN KEY (batch_id)
        REFERENCES administration.geo_import_batches (batch_id) ON DELETE RESTRICT,
    CONSTRAINT fk_gbr_restored_from FOREIGN KEY (restored_from_revision_id)
        REFERENCES administration.geo_boundary_revisions (revision_id) ON DELETE RESTRICT,
    CONSTRAINT chk_gbr_target_level CHECK (target_level IN ('Country', 'Region')),
    CONSTRAINT chk_gbr_rev_no CHECK (revision_no >= 1),
    CONSTRAINT chk_gbr_status CHECK (status IN ('Draft', 'Rejected', 'Approved', 'Superseded')),
    CONSTRAINT chk_gbr_quality CHECK (boundary_quality IN ('Approximate', 'Exact')),
    CONSTRAINT chk_gbr_match_method CHECK (
        match_method IS NULL OR match_method IN ('ExactCode', 'NormalizedName', 'SpatialOverlap', 'ManualBaseline', 'RollbackRestore')
    ),
    CONSTRAINT chk_gbr_geom_by_status CHECK (
        (status IN ('Draft', 'Superseded') AND boundary_geom IS NOT NULL AND is_geometry_pruned = false)
        OR (status = 'Approved' AND boundary_geom IS NULL AND is_geometry_pruned = false)
        OR (status = 'Rejected' AND (
            (is_geometry_pruned = false AND boundary_geom IS NOT NULL)
            OR (is_geometry_pruned = true AND boundary_geom IS NULL AND geometry_pruned_at_utc IS NOT NULL)
        ))
    ),
    CONSTRAINT uq_gbr_entity_rev_no UNIQUE (target_level, target_id, revision_no)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_gbr_one_approved
    ON administration.geo_boundary_revisions (target_level, target_id)
    WHERE status = 'Approved';

CREATE INDEX IF NOT EXISTS ix_gbr_geom
    ON administration.geo_boundary_revisions USING GIST (boundary_geom)
    WHERE boundary_geom IS NOT NULL;

CREATE INDEX IF NOT EXISTS ix_gbr_batch
    ON administration.geo_boundary_revisions (batch_id);

-- ----------------------------------------------------------------------------
-- 7. Seed Verified Sources & Country/Level Coverage Rules
-- ----------------------------------------------------------------------------
INSERT INTO administration.geo_sources (
    source_id, source_code, name_ar, name_en, producer_name, official_url,
    adapter_key, data_category, default_license_code, license_url,
    allows_commercial_use, has_share_alike, attribution_template, trust_tier, is_active
) VALUES
(
    '51000000-0000-0000-0000-000000000001',
    'OCHA_HDX_COD',
    'بيانات الأمم المتحدة للحدود (OCHA / HDX)',
    'UN OCHA / HDX COD-AB',
    'UN OCHA FISS / Central Statistical Organization (CSO Yemen)',
    'https://data.humdata.org/dataset/cod-ab-yem',
    'OCHA_HDX_CKAN',
    'Boundaries',
    'CC BY 3.0 IGO',
    'https://creativecommons.org/licenses/by/3.0/igo/',
    true, false,
    'OCHA / HDX Yemen Subnational Administrative Boundaries (CSO Yemen) — CC BY 3.0 IGO',
    'Authoritative', true
),
(
    '51000000-0000-0000-0000-000000000002',
    'GEOBOUNDARIES_V6',
    'قاعدة الحدود المفتوحة (geoBoundaries)',
    'geoBoundaries Open Database v6',
    'William & Mary geoLab',
    'https://www.geoboundaries.org/',
    'GEOBOUNDARIES_V6',
    'Boundaries',
    'CC BY 4.0',
    'https://www.geoboundaries.org/index.html#usage',
    true, false,
    'Boundaries from geoBoundaries (Runfola et al., 2020) — www.geoboundaries.org',
    'Institutional', true
),
(
    '51000000-0000-0000-0000-000000000003',
    'OSM_READONLY',
    'خريطة الشارع المفتوحة (مقارنة واستكشاف فقط)',
    'OpenStreetMap / HOTOSM (Comparison & Discovery)',
    'OpenStreetMap Contributors / HOTOSM',
    'https://download.geofabrik.de/asia/yemen.html',
    'OSM_OVERPASS_COMPARE',
    'Mixed',
    'ODbL 1.0',
    'https://opendatacommons.org/licenses/odbl/',
    true, true,
    '© OpenStreetMap contributors (ODbL 1.0 — Comparison & Verification Only)',
    'Community', true
),
(
    '51000000-0000-0000-0000-000000000004',
    'NATURAL_EARTH',
    'البيانات الطبيعية العالمية (Natural Earth)',
    'Natural Earth Vector (1:10m)',
    'NACIS / Natural Earth',
    'https://www.naturalearthdata.com/',
    'NONE',
    'Boundaries',
    'Public Domain',
    'https://www.naturalearthdata.com/about/terms-of-use/',
    true, false,
    'Made with Natural Earth (Public Domain)',
    'Institutional', true
),
(
    '51000000-0000-0000-0000-000000000005',
    'GEONAMES',
    'دليل الأماكن الجغرافي (GeoNames)',
    'GeoNames Geographical Database',
    'GeoNames',
    'https://download.geonames.org/export/dump/',
    'NONE',
    'Places',
    'CC BY 4.0',
    'https://creativecommons.org/licenses/by/4.0/',
    true, false,
    'GeoNames Geographical Database (CC BY 4.0)',
    'Institutional', true
),
(
    '51000000-0000-0000-0000-000000000006',
    'OVERTURE_PLACES',
    'أماكن خرائط أوفرتشر (Overture Places)',
    'Overture Maps Foundation — Places',
    'Overture Maps Foundation',
    'https://stac.overturemaps.org/catalog.json',
    'NONE',
    'Places',
    'CDLA-Permissive-2.0',
    'https://cdla.dev/permissive-2-0/',
    true, false,
    'Overture Maps Foundation Places Theme (CDLA-Permissive-2.0)',
    'Institutional', true
),
(
    '51000000-0000-0000-0000-000000000007',
    'GADM_BLOCKED',
    'قاعدة GADM (محظورة تجارياً)',
    'GADM (Non-Commercial Prohibited)',
    'GADM',
    'https://gadm.org/license.html',
    'NONE',
    'Boundaries',
    'Non-Commercial Only',
    'https://gadm.org/license.html',
    false, false,
    'GADM — Redistribution and commercial use prohibited without written permission.',
    'Restricted', false
)
ON CONFLICT (source_code) DO UPDATE SET
    name_ar = EXCLUDED.name_ar,
    name_en = EXCLUDED.name_en,
    producer_name = EXCLUDED.producer_name,
    official_url = EXCLUDED.official_url,
    adapter_key = EXCLUDED.adapter_key,
    data_category = EXCLUDED.data_category,
    default_license_code = EXCLUDED.default_license_code,
    license_url = EXCLUDED.license_url,
    allows_commercial_use = EXCLUDED.allows_commercial_use,
    has_share_alike = EXCLUDED.has_share_alike,
    attribution_template = EXCLUDED.attribution_template,
    trust_tier = EXCLUDED.trust_tier,
    updated_at_utc = now();

-- Coverage rules per (Country, Scope, Level) — respects ODbL Policy A & mixed geoBoundaries licenses
INSERT INTO administration.geo_source_coverage_rules (
    rule_id, source_id, country_id, external_level_code, external_level_rank,
    target_scope, dataset_ref, preference_role,
    license_code_override, allows_commercial_override, has_share_alike_override,
    attribution_override, notes, is_active
)
SELECT
    v.rule_id, s.source_id, c.country_id, v.ext_code, v.ext_rank,
    v.target_scope, v.dataset_ref, v.pref_role,
    v.lic_ovr, v.comm_ovr, v.sa_ovr, v.attr_ovr, v.notes, true
FROM (
    VALUES
    -- Yemen: OCHA COD-AB Primary (ADM0, ADM1, ADM2)
    ('52000000-0000-0000-0000-000000000001'::uuid, 'OCHA_HDX_COD', 'YE', 'ADM0', 0::smallint, 'Country',   'cod-ab-yem', 'Primary', NULL, NULL::boolean, NULL::boolean, NULL, 'Primary authoritative national boundary for Yemen (CSO/OCHA).'),
    ('52000000-0000-0000-0000-000000000002'::uuid, 'OCHA_HDX_COD', 'YE', 'ADM1', 1::smallint, 'Region_L1', 'cod-ab-yem', 'Primary', NULL, NULL::boolean, NULL::boolean, NULL, 'Primary 22 Yemeni governorates (CSO/OCHA).'),
    ('52000000-0000-0000-0000-000000000003'::uuid, 'OCHA_HDX_COD', 'YE', 'ADM2', 2::smallint, 'Region_L2', 'cod-ab-yem', 'Primary', NULL, NULL::boolean, NULL::boolean, NULL, 'Primary 335 Yemeni districts (CSO/OCHA). ADM3 omitted by source due to incomplete coverage.'),
    -- Yemen: geoBoundaries Secondary Comparison (ADM0 & ADM1 are ODbL 1.0 OSM 2017; ADM2 is CC BY-IGO 2021)
    ('52000000-0000-0000-0000-000000000004'::uuid, 'GEOBOUNDARIES_V6', 'YE', 'ADM0', 0::smallint, 'Country',   'gbOpen/YEM/ADM0', 'SecondaryCompare', 'ODbL 1.0', true, true, 'OpenStreetMap, Wambacher via geoBoundaries (2017)', 'Comparison only — geoBoundaries YEM ADM0 originates from OSM (ODbL 1.0).'),
    ('52000000-0000-0000-0000-000000000005'::uuid, 'GEOBOUNDARIES_V6', 'YE', 'ADM1', 1::smallint, 'Region_L1', 'gbOpen/YEM/ADM1', 'SecondaryCompare', 'ODbL 1.0', true, true, 'OpenStreetMap, Wambacher via geoBoundaries (2017)', 'Comparison only — geoBoundaries YEM ADM1 originates from OSM (ODbL 1.0).'),
    ('52000000-0000-0000-0000-000000000006'::uuid, 'GEOBOUNDARIES_V6', 'YE', 'ADM2', 2::smallint, 'Region_L2', 'gbOpen/YEM/ADM2', 'SecondaryCompare', 'CC BY 3.0 IGO', true, false, 'Central Statistical Organization (CSO), OCHA Yemen via geoBoundaries (2021)', 'Secondary comparison mirror of OCHA/CSO ADM2.'),
    -- Saudi Arabia: Historical geoBoundaries fallback (ODbL 1.0 -> Legal Review Required)
    ('52000000-0000-0000-0000-000000000007'::uuid, 'GEOBOUNDARIES_V6', 'SA', 'ADM0', 0::smallint, 'Country',   'gbOpen/SAU/ADM0', 'Fallback', 'ODbL 1.0', true, true, 'geoBoundaries Open Database — Saudi Arabia ADM0 (ODbL 1.0)', 'Existing 2017 baseline uses ODbL 1.0; legal review required before any future live update.'),
    ('52000000-0000-0000-0000-000000000008'::uuid, 'GEOBOUNDARIES_V6', 'SA', 'ADM1', 1::smallint, 'Region_L1', 'gbOpen/SAU/ADM1', 'Fallback', 'ODbL 1.0', true, true, 'geoBoundaries Open Database — Saudi Arabia ADM1 (ODbL 1.0)', 'Existing 2017 baseline uses ODbL 1.0; legal review required before any future live update.'),
    -- UAE: Historical geoBoundaries fallback (Public Domain / ODbL 1.0 -> Legal Review Required)
    ('52000000-0000-0000-0000-000000000009'::uuid, 'GEOBOUNDARIES_V6', 'AE', 'ADM0', 0::smallint, 'Country',   'gbOpen/ARE/ADM0', 'Fallback', 'Public Domain / ODbL 1.0', true, true, 'geoBoundaries Open Database — UAE ADM0', 'Mixed Public Domain / ODbL provenance; confirm license prior to future updates.'),
    ('52000000-0000-0000-0000-000000000010'::uuid, 'GEOBOUNDARIES_V6', 'AE', 'ADM1', 1::smallint, 'Region_L1', 'gbOpen/ARE/ADM1', 'Fallback', 'Public Domain / ODbL 1.0', true, true, 'geoBoundaries Open Database — UAE ADM1', 'Mixed Public Domain / ODbL provenance; confirm license prior to future updates.'),
    -- GADM explicitly blocked on YE to demonstrate DB license guard
    ('52000000-0000-0000-0000-000000000011'::uuid, 'GADM_BLOCKED', 'YE', 'ADM1', 1::smallint, 'Region_L1', 'gadm41_YEM_1', 'Blocked', NULL, NULL::boolean, NULL::boolean, NULL, 'Blocked: non-commercial license incompatible with Hamoola.')
) AS v(rule_id, source_code, iso2, ext_code, ext_rank, target_scope, dataset_ref, pref_role, lic_ovr, comm_ovr, sa_ovr, attr_ovr, notes)
JOIN administration.geo_sources s ON s.source_code = v.source_code
JOIN administration.countries c ON c.iso_alpha2 = v.iso2
ON CONFLICT (source_id, country_id, target_scope, external_level_code) DO UPDATE SET
    preference_role = EXCLUDED.preference_role,
    license_code_override = EXCLUDED.license_code_override,
    allows_commercial_override = EXCLUDED.allows_commercial_override,
    has_share_alike_override = EXCLUDED.has_share_alike_override,
    attribution_override = EXCLUDED.attribution_override,
    notes = EXCLUDED.notes,
    updated_at_utc = now();

-- ----------------------------------------------------------------------------
-- 8. Enrich Existing 3 Provenance Batches (Metadata Only — ZERO Geometry Edits)
-- ----------------------------------------------------------------------------
UPDATE administration.geo_import_batches gib
SET source_id = '51000000-0000-0000-0000-000000000001',
    country_id = c.country_id,
    target_scope = 'Mixed',
    status = 'Approved',
    package_modified_at_utc = '2026-12-08T03:30:28Z'::timestamptz,
    geometry_as_of_date = '2023-10-09'::date,
    legal_review_required = false,
    legal_review_notes = 'Authoritative OCHA/CSO Yemen COD-AB (CC BY 3.0 IGO). Package modified 2026-12-08; geometry edited by source 2023-10-09.',
    approved_at_utc = COALESCE(gib.approved_at_utc, gib.imported_at_utc)
FROM administration.countries c
WHERE c.iso_alpha2 = 'YE'
  AND gib.batch_id = 'dc2e8cbe-9f03-5f50-b4dd-447f166e4c6e'::uuid;

UPDATE administration.geo_import_batches gib
SET source_id = '51000000-0000-0000-0000-000000000002',
    country_id = c.country_id,
    target_scope = 'Mixed',
    status = 'Approved',
    geometry_as_of_date = '2017-01-01'::date,
    legal_review_required = true,
    legal_review_notes = 'Existing Saudi Arabia baseline (geoBoundaries gbOpen 2017) carries ODbL 1.0 license; legal review required before any live commercial update.',
    approved_at_utc = COALESCE(gib.approved_at_utc, gib.imported_at_utc)
FROM administration.countries c
WHERE c.iso_alpha2 = 'SA'
  AND gib.batch_id = 'd2508761-1a8d-5d68-9ed1-b4e85f37bd0f'::uuid;

UPDATE administration.geo_import_batches gib
SET source_id = '51000000-0000-0000-0000-000000000002',
    country_id = c.country_id,
    target_scope = 'Mixed',
    status = 'Approved',
    geometry_as_of_date = '2017-01-01'::date,
    legal_review_required = true,
    legal_review_notes = 'Existing UAE baseline (geoBoundaries gbOpen 1995/2017) carries mixed Public Domain / ODbL 1.0 provenance; confirm licensing before future updates.',
    approved_at_utc = COALESCE(gib.approved_at_utc, gib.imported_at_utc)
FROM administration.countries c
WHERE c.iso_alpha2 = 'AE'
  AND gib.batch_id = '697ec2e8-7c57-5f80-b52e-de795f931630'::uuid;

COMMIT;
