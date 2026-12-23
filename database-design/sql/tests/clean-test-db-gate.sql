-- ============================================================================
-- Hamoola Clean Test DB Gate (Mandatory Stage 1 Acceptance Suite)
-- Executed against a freshly created clean database loaded with:
--   01-init-ph01-and-catalogs.sql
--   02-seed-catalogs-baseline.sql
--   03-init-marketplace.sql
--   04-init-finance.sql
-- ============================================================================

DO $$
DECLARE
    v_ye_id          uuid := '10000000-0000-0000-0000-000000000001';
    v_sa_id          uuid := '10000000-0000-0000-0000-000000000002';
    v_aden_r_id      uuid := '20000000-0000-0000-0000-000000000002';
    v_sanaa_r_id     uuid := '20000000-0000-0000-0000-000000000001';
    v_aden_city_id   uuid := '30000000-0000-0000-0000-000000000002';
    v_sanaa_city_id  uuid := '30000000-0000-0000-0000-000000000001';
    v_other_city_id  uuid := '30000000-0000-0000-0000-000000000091';

    v_sa_l1_id       uuid := '90000000-0000-0000-0000-000000000001';
    v_ye_l2_id       uuid := '90000000-0000-0000-0000-000000000002';
    v_bad_l3_id      uuid := '90000000-0000-0000-0000-000000000003';
    v_batch_id       uuid := '91000000-0000-0000-0000-000000000001';
    v_hub_port_id    uuid := '92000000-0000-0000-0000-000000000001';
    v_dist_opt_id    uuid := '93000000-0000-0000-0000-000000000001';
    v_sug_none_id    uuid := '94000000-0000-0000-0000-000000000001';
    v_sug_geo_id     uuid := '94000000-0000-0000-0000-000000000002';
    v_src_loc_id     uuid := '95000000-0000-0000-0000-000000000001';

    v_pt             geography;
    v_occ            integer;
    v_covered        boolean;
    v_dwithin        boolean;
    v_caught         boolean;
    v_poly           geometry(MultiPolygon, 4326);
BEGIN
    -- ========================================================================
    -- 1. TREE HIERARCHY & COMPOSITE FK PROTECTION
    -- ========================================================================
    INSERT INTO administration.regions (region_id, country_id, admin_level, name_ar, name_en, normalized_search_text, data_source, verification_status)
    VALUES (v_sa_l1_id, v_sa_id, 1, 'منطقة الرياض', 'Riyadh Region', 'منطقه الرياض riyadh', 'Manual', 'Verified');

    -- Valid Level-2 district under Sana'a L1
    INSERT INTO administration.regions (region_id, country_id, parent_region_id, admin_level, parent_admin_level, name_ar, name_en, normalized_search_text, data_source, verification_status)
    VALUES (v_ye_l2_id, v_ye_id, v_sanaa_r_id, 2, 1, 'مديرية السبعين', 'Al Sabeen Directorate', 'مديريه السبعين alsabeen', 'Manual', 'Verified');

    -- 1a. Reject L2 linking to L2 parent (Level 3 attempt)
    v_caught := false;
    BEGIN
        INSERT INTO administration.regions (region_id, country_id, parent_region_id, admin_level, parent_admin_level, name_ar, name_en, normalized_search_text)
        VALUES (v_bad_l3_id, v_ye_id, v_ye_l2_id, 2, 1, 'مستوى ثالث', 'Third Level', 'مستوى ثالث');
    EXCEPTION WHEN foreign_key_violation OR check_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 1a: L3 parent accepted'; END IF;

    -- 1b. Reject L2 linking to L1 parent from DIFFERENT country (cross-country tree)
    v_caught := false;
    BEGIN
        INSERT INTO administration.regions (region_id, country_id, parent_region_id, admin_level, parent_admin_level, name_ar, name_en, normalized_search_text)
        VALUES (v_bad_l3_id, v_ye_id, v_sa_l1_id, 2, 1, 'عابر للدول', 'Cross Country', 'عابر للدول');
    EXCEPTION WHEN foreign_key_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 1b: Cross-country L2->L1 parent accepted'; END IF;

    -- 1c. Reject modifying an L1 parent that has L2 children to admin_level = 2
    v_caught := false;
    BEGIN
        UPDATE administration.regions
        SET admin_level = 2, parent_region_id = v_aden_r_id, parent_admin_level = 1
        WHERE region_id = v_sanaa_r_id;
    EXCEPTION WHEN foreign_key_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 1c: Parent with L2 children downgraded to L2'; END IF;

    -- 1d. Reject LogisticsHub linked to City in another Region or IsOtherOption
    INSERT INTO administration.logistics_hubs (hub_id, region_id, city_id, hub_kind, name_ar, name_en, normalized_search_text, center_latitude, center_longitude, geofence_radius_km, data_source, verification_status)
    VALUES (v_hub_port_id, v_aden_r_id, v_aden_city_id, 'Port', 'ميناء عدن', 'Port of Aden', 'ميناء عدن port aden', 12.789000, 44.996000, 5.00, 'Manual', 'Verified');

    v_caught := false;
    BEGIN
        INSERT INTO administration.logistics_hubs (region_id, city_id, hub_kind, name_ar, name_en, normalized_search_text, center_latitude, center_longitude, geofence_radius_km)
        VALUES (v_aden_r_id, v_sanaa_city_id, 'Port', 'ميناء متعارض', 'Mismatch Hub', 'ميناء متعارض', 12.789000, 44.996000, 5.00);
    EXCEPTION WHEN foreign_key_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 1d: LogisticsHub cross-region city link accepted'; END IF;

    v_caught := false;
    BEGIN
        INSERT INTO administration.logistics_hubs (region_id, city_id, hub_kind, name_ar, name_en, normalized_search_text, center_latitude, center_longitude, geofence_radius_km)
        VALUES (v_sanaa_r_id, v_other_city_id, 'IndustrialZone', 'منطقة على أخرى', 'Hub On Other', 'منطقه على اخرى', 15.369000, 44.191000, 5.00);
    EXCEPTION WHEN raise_exception THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 1e: LogisticsHub linked to is_other_option city'; END IF;

    -- ========================================================================
    -- 2. BOUNDARY QUALITY & IMPORT BATCH CONSISTENCY
    -- ========================================================================
    v_poly := ST_Multi(ST_GeomFromText('POLYGON((44.90 12.70, 45.20 12.70, 45.20 12.95, 44.90 12.95, 44.90 12.70))', 4326));

    -- 2a. Reject boundary_quality='None' with geometry or batch_id
    v_caught := false;
    BEGIN
        UPDATE administration.regions SET boundary_quality = 'None', boundary_geom = v_poly WHERE region_id = v_aden_r_id;
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 2a: boundary_quality=None allowed non-null geom'; END IF;

    -- 2b. Reject boundary_quality='Exact' with NULL boundary_geom
    v_caught := false;
    BEGIN
        UPDATE administration.regions SET boundary_quality = 'Exact', boundary_geom = NULL WHERE region_id = v_aden_r_id;
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 2b: boundary_quality=Exact allowed NULL geom'; END IF;

    -- 2c. Valid batch + Exact polygon assignment
    INSERT INTO administration.geo_import_batches (batch_id, source_name, source_version, license_code, attribution_text, records_affected_count)
    VALUES (v_batch_id, 'OCHA_HDX', '2025.1', 'CC BY-IGO', 'OCHA Yemen COD-AB', 1);

    UPDATE administration.regions
    SET boundary_geom = v_poly,
        boundary_quality = 'Exact',
        boundary_import_batch_id = v_batch_id,
        boundary_updated_at_utc = now()
    WHERE region_id = v_aden_r_id;

    -- 2d. Spatial ST_Covers & ST_DWithin checks against the imported boundary
    SELECT
        ST_Covers(r.boundary_geom, c.center_point::geometry),
        ST_DWithin(r.boundary_geom::geography, ST_SetSRID(ST_MakePoint(44.895, 12.79), 4326)::geography, 1500)
    INTO v_covered, v_dwithin
    FROM administration.regions r
    JOIN administration.cities c ON c.city_id = v_aden_city_id
    WHERE r.region_id = v_aden_r_id;

    IF NOT v_covered OR NOT v_dwithin THEN
        RAISE EXCEPTION 'Gate Fail 2d: ST_Covers (%) or ST_DWithin (%) failed', v_covered, v_dwithin;
    END IF;

    -- ========================================================================
    -- 3. MANDATORY VS OPTIONAL CENTER_POINT TRIGGERS
    -- ========================================================================
    -- 3a. Districts optional point: created with NULL -> stays NULL; updated with coords -> synced; reset to NULL -> cleared!
    INSERT INTO administration.districts (district_id, city_id, local_unit_kind, name_ar, name_en, normalized_search_text)
    VALUES (v_dist_opt_id, v_sanaa_city_id, 'UzlahOrSector', 'عزلة اختبار', 'Test Uzlah', 'عزله اختبار');

    SELECT center_point INTO v_pt FROM administration.districts WHERE district_id = v_dist_opt_id;
    IF v_pt IS NOT NULL THEN RAISE EXCEPTION 'Gate Fail 3a: District without coords got non-null center_point'; END IF;

    UPDATE administration.districts SET center_latitude = 15.350000, center_longitude = 44.200000 WHERE district_id = v_dist_opt_id;
    SELECT center_point INTO v_pt FROM administration.districts WHERE district_id = v_dist_opt_id;
    IF v_pt IS NULL THEN RAISE EXCEPTION 'Gate Fail 3b: District coords update did not generate center_point'; END IF;

    UPDATE administration.districts SET center_latitude = NULL, center_longitude = NULL WHERE district_id = v_dist_opt_id;
    SELECT center_point INTO v_pt FROM administration.districts WHERE district_id = v_dist_opt_id;
    IF v_pt IS NOT NULL THEN RAISE EXCEPTION 'Gate Fail 3c: District NULL reset did not clear center_point'; END IF;

    -- 3b. Cities mandatory point: reject NULL latitude update
    v_caught := false;
    BEGIN
        UPDATE administration.cities SET center_latitude = NULL WHERE city_id = v_sanaa_city_id;
    EXCEPTION WHEN not_null_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 3d: City accepted NULL center_latitude'; END IF;

    -- ========================================================================
    -- 4. CUSTOM LOCATION SUGGESTIONS CONSTRAINTS, DEDUP & IDEMPOTENCY
    -- ========================================================================
    -- 4a. Reject contradictory City suggestion with parent_city_id NOT NULL
    v_caught := false;
    BEGIN
        INSERT INTO administration.custom_location_suggestions (country_id, parent_region_id, parent_city_id, target_level, entered_name, normalized_entered_name, coord_bucket)
        VALUES (v_ye_id, v_sanaa_r_id, v_sanaa_city_id, 'City', 'مدينة خطأ', 'مدينه خطا', 'NONE');
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 4a: City suggestion allowed non-null parent_city_id'; END IF;

    -- 4b. Reject District suggestion with parent_city_id NULL
    v_caught := false;
    BEGIN
        INSERT INTO administration.custom_location_suggestions (country_id, parent_region_id, parent_city_id, target_level, entered_name, normalized_entered_name, coord_bucket)
        VALUES (v_ye_id, v_sanaa_r_id, NULL, 'District', 'حي يتيم', 'حي يتيم', 'NONE');
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 4b: District suggestion allowed NULL parent_city_id'; END IF;

    -- 4c. NONE dedup partial unique index & GEO sample_point trigger
    INSERT INTO administration.custom_location_suggestions (suggestion_id, country_id, parent_region_id, target_level, entered_name, normalized_entered_name, coord_bucket)
    VALUES (v_sug_none_id, v_ye_id, v_sanaa_r_id, 'City', 'مدينة جديدة', 'مدينه جديده', 'NONE');

    v_caught := false;
    BEGIN
        INSERT INTO administration.custom_location_suggestions (country_id, parent_region_id, target_level, entered_name, normalized_entered_name, coord_bucket)
        VALUES (v_ye_id, v_sanaa_r_id, 'City', 'مدينة جديدة مكررة', 'مدينه جديده', 'NONE');
    EXCEPTION WHEN unique_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 4c: uq_cls_none_dedup allowed duplicate Pending NONE suggestion'; END IF;

    INSERT INTO administration.custom_location_suggestions (suggestion_id, country_id, parent_region_id, parent_city_id, target_level, entered_name, normalized_entered_name, coord_bucket, sample_latitude, sample_longitude)
    VALUES (v_sug_geo_id, v_ye_id, v_aden_r_id, v_aden_city_id, 'LogisticsHub', 'ميناء مقترح', 'ميناء مقترح', 'GEO', 12.801000, 45.011000);

    SELECT sample_point INTO v_pt FROM administration.custom_location_suggestions WHERE suggestion_id = v_sug_geo_id;
    IF v_pt IS NULL THEN RAISE EXCEPTION 'Gate Fail 4d: GEO suggestion did not generate sample_point'; END IF;

    -- 4d. Reject Promoted with 0 or 2 resolved IDs
    v_caught := false;
    BEGIN
        UPDATE administration.custom_location_suggestions
        SET status = 'Promoted', resolved_at_utc = now()
        WHERE suggestion_id = v_sug_none_id;
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 4e: Promoted allowed 0 resolved IDs'; END IF;

    v_caught := false;
    BEGIN
        UPDATE administration.custom_location_suggestions
        SET status = 'Promoted', resolved_at_utc = now(), resolved_city_id = v_sanaa_city_id, resolved_hub_id = v_hub_port_id
        WHERE suggestion_id = v_sug_none_id;
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 4f: Promoted allowed 2 resolved IDs'; END IF;

    -- Valid cross-level Merge: Pending LogisticsHub/City merged into hub
    UPDATE administration.custom_location_suggestions
    SET status = 'Merged', resolved_at_utc = now(), resolved_hub_id = v_hub_port_id, resolution_reason = 'Merged into Port of Aden'
    WHERE suggestion_id = v_sug_geo_id;

    -- 4e. Source ledger idempotency PK (source_load_location_id, target_level)
    INSERT INTO administration.custom_location_suggestion_sources (source_load_location_id, target_level, suggestion_id)
    VALUES (v_src_loc_id, 'City', v_sug_none_id)
    ON CONFLICT (source_load_location_id, target_level) DO NOTHING;

    -- Duplicate same event retry MUST NOT duplicate or overwrite; District from same load_location_id MUST succeed
    INSERT INTO administration.custom_location_suggestion_sources (source_load_location_id, target_level, suggestion_id)
    VALUES (v_src_loc_id, 'City', v_sug_none_id)
    ON CONFLICT (source_load_location_id, target_level) DO NOTHING;

    INSERT INTO administration.custom_location_suggestions (country_id, parent_region_id, parent_city_id, target_level, entered_name, normalized_entered_name, coord_bucket)
    VALUES (v_ye_id, v_sanaa_r_id, v_sanaa_city_id, 'District', 'منطقة الكسارات', 'منطقه الكسارات', 'NONE')
    ON CONFLICT DO NOTHING;

    SELECT COUNT(*) INTO v_occ FROM administration.custom_location_suggestion_sources WHERE source_load_location_id = v_src_loc_id;
    IF v_occ <> 1 THEN RAISE EXCEPTION 'Gate Fail 4g: Source ledger idempotency failed (count=%)', v_occ; END IF;

    -- ========================================================================
    -- 5. MARKETPLACE SNAPSHOTS (CITY NULLABLE + HUB SUPPORT)
    -- ========================================================================
    -- Check that load_publishing_snapshots constraint allows Hub-only or City+Hub and rejects both NULL
    INSERT INTO marketplace.load_publishing_cycles (
        publishing_cycle_id, load_id, owner_account_id, published_by_actor_user_id, cycle_number,
        pricing_mode, audience, distribution_scope, current_distribution_phase, pre_hold_operation_id
    ) VALUES (
        '96000000-0000-0000-0000-000000000001', '97000000-0000-0000-0000-000000000001',
        gen_random_uuid(), gen_random_uuid(), 1, 'FixedPriceInstantBook', 'AllProviders', 'OpenMarketplaceOnly', 'OpenMarketplace', gen_random_uuid()
    );

    v_caught := false;
    BEGIN
        INSERT INTO marketplace.load_publishing_snapshots (
            publishing_cycle_id, load_id, public_load_number, load_source, booking_model,
            primary_cargo_category_id, estimated_total_weight_kg, truck_type_selection_mode,
            freight_price_amount, load_currency,
            origin_region_id, origin_city_id, origin_logistics_hub_id, origin_search_point,
            destination_region_id, destination_city_id, destination_logistics_hub_id,
            stop_count, pickup_window_start_utc, pickup_window_end_utc, snapshot_payload
        ) VALUES (
            '96000000-0000-0000-0000-000000000001', '97000000-0000-0000-0000-000000000001', '#HML-GATE-1', 'ShipperLoad', 'Spot',
            '50000000-0000-0000-0000-000000000001', 5000, 'Standard',
            50000, 'YER',
            v_aden_r_id, NULL, NULL, ST_SetSRID(ST_MakePoint(45.0, 12.8), 4326)::geography,
            v_sanaa_r_id, v_sanaa_city_id, NULL,
            2, now(), now() + interval '4 hours', '{}'::jsonb
        );
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    IF NOT v_caught THEN RAISE EXCEPTION 'Gate Fail 5a: Snapshot accepted both origin_city_id=NULL and origin_logistics_hub_id=NULL'; END IF;

    INSERT INTO marketplace.load_publishing_snapshots (
        publishing_cycle_id, load_id, public_load_number, load_source, booking_model,
        primary_cargo_category_id, estimated_total_weight_kg, truck_type_selection_mode,
        freight_price_amount, load_currency,
        origin_region_id, origin_city_id, origin_logistics_hub_id, origin_search_point,
        destination_region_id, destination_city_id, destination_logistics_hub_id,
        stop_count, pickup_window_start_utc, pickup_window_end_utc, snapshot_payload
    ) VALUES (
        '96000000-0000-0000-0000-000000000001', '97000000-0000-0000-0000-000000000001', '#HML-GATE-1', 'ShipperLoad', 'Spot',
        '50000000-0000-0000-0000-000000000001', 5000, 'Standard',
        50000, 'YER',
        v_aden_r_id, NULL, v_hub_port_id, ST_SetSRID(ST_MakePoint(44.996, 12.789), 4326)::geography,
        v_sanaa_r_id, v_sanaa_city_id, NULL,
        2, now(), now() + interval '4 hours', '{"originHub":"Port of Aden"}'::jsonb
    );

    RAISE NOTICE 'CLEAN TEST DB GATE PASSED ALL ASSERTIONS (1..5)!';
END $$;
