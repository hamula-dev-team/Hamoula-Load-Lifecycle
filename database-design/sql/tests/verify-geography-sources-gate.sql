-- ============================================================================
-- Non-Destructive Verification Gate for Phase 1 Geographic Sources & Revisions
-- Runs inside BEGIN ... ROLLBACK for constraint invariant checks + read-only counts
-- ============================================================================

-- 1. Live baseline hashes & counts (must match pre-migration values!)
SELECT 'countries' AS tbl, count(*) AS total_rows, count(boundary_geom) AS polygons,
       md5(string_agg(country_id::text || ':' || boundary_quality || ':' || COALESCE(boundary_import_batch_id::text,'') || ':' || md5(ST_AsBinary(boundary_geom)), '|' ORDER BY country_id)) AS state_hash
FROM administration.countries
UNION ALL
SELECT 'regions', count(*), count(boundary_geom),
       md5(string_agg(region_id::text || ':' || boundary_quality || ':' || COALESCE(boundary_import_batch_id::text,'') || ':' || md5(ST_AsBinary(boundary_geom)), '|' ORDER BY region_id))
FROM administration.regions;

SELECT 'geo_sources' AS table_name, count(*) AS cnt FROM administration.geo_sources
UNION ALL SELECT 'geo_source_coverage_rules', count(*) FROM administration.geo_source_coverage_rules
UNION ALL SELECT 'geo_source_entity_mappings', count(*) FROM administration.geo_source_entity_mappings
UNION ALL SELECT 'geo_import_batches', count(*) FROM administration.geo_import_batches
UNION ALL SELECT 'geo_boundary_revisions (Approved v1)', count(*) FROM administration.geo_boundary_revisions WHERE status = 'Approved' AND revision_no = 1 AND boundary_geom IS NULL;

-- 2. Verify all 380 bounded entities have both a mapping AND an Approved v1 revision
SELECT count(*) AS unmapped_bounded_countries
FROM administration.countries c
WHERE c.boundary_geom IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM administration.geo_source_entity_mappings m
      WHERE m.target_scope = 'Country' AND m.target_entity_id = c.country_id
  );

SELECT count(*) AS unmapped_bounded_regions
FROM administration.regions r
WHERE r.boundary_geom IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM administration.geo_source_entity_mappings m
      WHERE m.target_scope = 'Region' AND m.target_entity_id = r.region_id
  );

SELECT count(*) AS missing_v1_country_revisions
FROM administration.countries c
WHERE c.boundary_geom IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM administration.geo_boundary_revisions rev
      WHERE rev.target_level = 'Country' AND rev.target_id = c.country_id AND rev.status = 'Approved'
  );

SELECT count(*) AS missing_v1_region_revisions
FROM administration.regions r
WHERE r.boundary_geom IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM administration.geo_boundary_revisions rev
      WHERE rev.target_level = 'Region' AND rev.target_id = r.region_id AND rev.status = 'Approved'
  );

-- 3. Rolled-back negative invariant tests
BEGIN;

DO $$
DECLARE
    v_ye uuid;
    v_failed boolean := false;
BEGIN
    SELECT country_id INTO v_ye FROM administration.countries WHERE iso_alpha2 = 'YE';

    -- Guard A: Non-commercial GADM must be rejected if preference_role != 'Blocked'
    BEGIN
        INSERT INTO administration.geo_source_coverage_rules (
            source_id, country_id, external_level_code, external_level_rank, target_scope, dataset_ref, preference_role
        ) VALUES (
            '51000000-0000-0000-0000-000000000007', v_ye, 'ADM2', 2, 'Region_L2', 'gadm41_YEM_2', 'Fallback'
        );
    EXCEPTION WHEN OTHERS THEN
        v_failed := true;
    END;
    IF NOT v_failed THEN
        RAISE EXCEPTION 'TEST FAILURE: Non-commercial GADM was allowed as Fallback!';
    END IF;

    -- Guard B: ODbL source cannot be assigned Primary on live boundary scope
    v_failed := false;
    BEGIN
        INSERT INTO administration.geo_source_coverage_rules (
            source_id, country_id, external_level_code, external_level_rank, target_scope, dataset_ref, preference_role
        ) VALUES (
            '51000000-0000-0000-0000-000000000003', v_ye, 'ADM9', 9, 'District', 'osm_district_test', 'SecondaryCompare'
        );
        -- Now test Primary on Country with SA source (ODbL)
        INSERT INTO administration.geo_source_coverage_rules (
            source_id, country_id, external_level_code, external_level_rank, target_scope, dataset_ref, preference_role
        ) VALUES (
            '51000000-0000-0000-0000-000000000003', v_ye, 'ADM0_ODBL', 0, 'Country', 'osm_country_test', 'Primary'
        );
    EXCEPTION WHEN OTHERS THEN
        v_failed := true;
    END;
    IF NOT v_failed THEN
        RAISE EXCEPTION 'TEST FAILURE: ODbL source was allowed as Primary!';
    END IF;

    -- Guard C: Approved revision cannot store duplicate geometry (chk_gbr_geom_by_status)
    v_failed := false;
    BEGIN
        INSERT INTO administration.geo_boundary_revisions (
            batch_id, target_level, target_id, revision_no, status, boundary_quality, boundary_geom
        ) VALUES (
            'dc2e8cbe-9f03-5f50-b4dd-447f166e4c6e', 'Country', v_ye, 99, 'Approved', 'Exact',
            (SELECT boundary_geom FROM administration.countries WHERE country_id = v_ye)
        );
    EXCEPTION WHEN CHECK_VIOLATION THEN
        v_failed := true;
    END;
    IF NOT v_failed THEN
        RAISE EXCEPTION 'TEST FAILURE: Duplicate geometry allowed on Approved revision!';
    END IF;

    RAISE NOTICE 'ALL PHASE 1 NEGATIVE INVARIANT TESTS PASSED CLEANLY!';
END $$;

ROLLBACK;
