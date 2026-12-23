-- ============================================================================
-- Migration 07: Allow ExactPin + Region load stops & clean/seed Yemen capitals
-- Idempotent & non-destructive: preserves approved country/region boundaries.
-- Data attribution for capital names: YemenOpenSource/Yemen-info (MIT License)
-- Coordinates derived from verified OCHA/HDX ADM2 district polygon centroids
-- (ST_PointOnSurface) already stored in administration.regions.
-- ============================================================================

BEGIN;

-- 1. Relax Marketplace snapshot stop constraints to allow verified Region + ExactPin
--    when a settlement city or logistics hub is not yet cataloged.
ALTER TABLE marketplace.load_publishing_snapshots
    DROP CONSTRAINT IF EXISTS chk_lps_origin_location_ref;

ALTER TABLE marketplace.load_publishing_snapshots
    ADD CONSTRAINT chk_lps_origin_location_ref
    CHECK (
        origin_city_id IS NOT NULL
        OR origin_logistics_hub_id IS NOT NULL
        OR (origin_region_id IS NOT NULL AND origin_search_point IS NOT NULL)
    );

ALTER TABLE marketplace.load_publishing_snapshots
    DROP CONSTRAINT IF EXISTS chk_lps_dest_location_ref;

ALTER TABLE marketplace.load_publishing_snapshots
    ADD CONSTRAINT chk_lps_dest_location_ref
    CHECK (
        destination_city_id IS NOT NULL
        OR destination_logistics_hub_id IS NOT NULL
        OR (
            destination_region_id IS NOT NULL
            AND snapshot_payload->'destination'->>'latitude' IS NOT NULL
            AND snapshot_payload->'destination'->>'longitude' IS NOT NULL
        )
    );

-- 2. Safely remove corrupted street rows stored inside administration.cities
--    (شارع الخمسين = Egypt coords, طريق السليل = Saudi Arabia coords) ONLY if unreferenced.
DELETE FROM administration.cities c
WHERE c.city_id IN (
    '01a28227-9d12-7deb-9cfa-85e73b639bfd'::uuid, -- شارع الخمسين (30.140096, 31.377727)
    '01a283f9-d112-7afa-8e74-29b805a6967b'::uuid  -- طريق السليل (20.430281, 44.957946)
)
AND NOT EXISTS (SELECT 1 FROM transport_requests.load_locations ll WHERE ll.city_id = c.city_id)
AND NOT EXISTS (SELECT 1 FROM transport_requests.partner_clients pc WHERE pc.default_city_id = c.city_id)
AND NOT EXISTS (SELECT 1 FROM marketplace.load_publishing_snapshots s WHERE s.origin_city_id = c.city_id OR s.destination_city_id = c.city_id)
AND NOT EXISTS (SELECT 1 FROM administration.districts d WHERE d.city_id = c.city_id)
AND NOT EXISTS (SELECT 1 FROM administration.logistics_hubs h WHERE h.city_id = c.city_id)
AND NOT EXISTS (SELECT 1 FROM administration.custom_location_suggestions cs WHERE cs.parent_city_id = c.city_id OR cs.resolved_city_id = c.city_id);

-- 3. Fix mislinked Sana'a & Amran City records
--    (Both were erroneously attached to الثوره district instead of their L1 governorates;
--     Amran City also had Sana'a coordinates instead of Amran district polygon centroid.)
UPDATE administration.cities
SET region_id = '20000000-0000-0000-0000-000000000001'::uuid, -- أمانة العاصمة
    updated_at_utc = now()
WHERE city_id = '30000000-0000-0000-0000-000000000001'::uuid
  AND region_id <> '20000000-0000-0000-0000-000000000001'::uuid;

UPDATE administration.cities
SET region_id = '2652e919-f65a-599d-a92d-f5b8bda8b76a'::uuid, -- عمران (L1)
    center_latitude = 15.692815,
    center_longitude = 43.757931,
    verification_status = 'Verified',
    verification_notes = 'Reparented to Amran governorate; coordinates from OCHA/HDX Amran district polygon centroid (names cross-checked with YemenOpenSource/Yemen-info, MIT).',
    data_source = 'OCHA_HDX',
    updated_at_utc = now()
WHERE city_id = '01a28180-fce7-7605-9a35-ec4633515161'::uuid
  AND (region_id <> '2652e919-f65a-599d-a92d-f5b8bda8b76a'::uuid OR center_latitude = 15.369400);

-- 4. Seed missing Yemeni governorate capitals (15 capitals -> covers all 22 governorates with existing 6 cities)
--    NOTE: We intentionally do NOT bulk-import Yemen-info's 41,494 villages or 2,235 uzaal (no coordinates).
INSERT INTO administration.cities (
    city_id,
    region_id,
    name_ar,
    name_en,
    normalized_search_text,
    center_latitude,
    center_longitude,
    geofence_radius_km,
    settlement_kind,
    is_other_option,
    sort_order,
    is_active,
    data_source,
    verification_status,
    verification_notes
)
VALUES
    ('30000000-0000-0000-0000-000000000101'::uuid, 'c47513e0-b3c5-5e52-8a34-9625351c79cc'::uuid, 'الحزم', 'Al-Hazm', 'الحزم حزم al-hazm al hazm الجوف', 16.078340, 45.030692, 12.00, 'City', false, 10, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Al Jawf. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX Al Hazm ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000102'::uuid, '5e3ed59d-3d62-5e52-bd30-d48eba4fa19a'::uuid, 'مدينة مأرب', 'Ma''rib City', 'مدينه مارب مارب marib city ma''rib city', 15.424060, 45.298024, 12.00, 'City', false, 11, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Ma''rib. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000103'::uuid, 'cfca7b40-6351-5854-ab45-931ff7cf6205'::uuid, 'عتق', 'Ataq', 'عتق ataq شبوه', 14.566640, 46.850137, 12.00, 'City', false, 12, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Shabwah. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000104'::uuid, '45742e0f-80f5-5f45-accc-ca85161a4722'::uuid, 'الغيضة', 'Al-Ghaidhah', 'الغيضه الغيظه غيضه al-ghaidhah al ghaydhah المهره', 16.263825, 52.009057, 12.00, 'City', false, 13, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Al Maharah. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX Al Ghaydhah ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000105'::uuid, '1962d727-7ddb-5b02-b580-30df56363494'::uuid, 'مدينة الحديدة', 'Al-Hodeidah City', 'مدينه الحديده الحديده al-hodeidah al hudaydah', 14.788165, 42.993102, 15.00, 'City', false, 14, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Al Hudaydah. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX Al Hali ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000106'::uuid, '9d555505-dc99-5db3-a25d-1325d8258835'::uuid, 'مدينة إب', 'Ibb City', 'مدينه اب اب ibb city', 13.992068, 44.092629, 12.00, 'City', false, 15, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Ibb. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000107'::uuid, '7cafc09e-6fbf-5307-8d08-386c79fd7b2c'::uuid, 'مدينة ذمار', 'Dhamar City', 'مدينه ذمار ذمار dhamar thamar city', 14.607890, 44.398940, 12.00, 'City', false, 16, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Dhamar. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000108'::uuid, 'd21e7d20-7aab-5401-b8ea-3ae1b8a71a8e'::uuid, 'مدينة حجة', 'Hajjah City', 'مدينه حجه حجه hajjah city', 15.684032, 43.593240, 10.00, 'City', false, 17, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Hajjah. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000109'::uuid, 'b0ddf03e-bf79-5a5b-8204-6f498c4afee5'::uuid, 'مدينة صعدة', 'Sa''dah City', 'مدينه صعده صعده sadah sa''dah city', 16.928785, 43.757135, 12.00, 'City', false, 18, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Sa''dah. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000110'::uuid, 'ac64749e-905b-527c-a312-aa24bdd31584'::uuid, 'مدينة البيضاء', 'Al-Baidha City', 'مدينه البيضاء البيضاء al-baidha al bayda city', 13.983284, 45.573002, 12.00, 'City', false, 19, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Al Bayda. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000111'::uuid, 'cd5a9d59-6133-5cb6-950c-910a1bb7e08c'::uuid, 'مدينة الضالع', 'Ad Dali'' City', 'مدينه الضالع الضالع ad dali al dhale city', 13.713630, 44.762959, 10.00, 'City', false, 20, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Ad Dali''. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000112'::uuid, 'aca7ca3c-00c7-52a0-b4fa-af80cdda2072'::uuid, 'مدينة المحويت', 'Al-Mahwit City', 'مدينه المحويت المحويت al-mahwit al mahweet city', 15.462465, 43.546115, 10.00, 'City', false, 21, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Al Mahwit. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000113'::uuid, 'ad3d4208-d4fe-519e-aac9-b6a87c25d7ed'::uuid, 'الحوطة', 'Al-Hawtah', 'الحوطه حوطه al-hawtah al hotah لحج', 13.060745, 44.877970, 10.00, 'City', false, 22, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Lahj. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000114'::uuid, 'f3ba30b9-9b5b-579a-b0ca-fb981278a1d6'::uuid, 'الجبين', 'Al-Jabin', 'الجبين جبين al-jabin al jabeen ريمه', 14.691035, 43.616892, 8.00, 'City', false, 23, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Raymah. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.'),
    ('30000000-0000-0000-0000-000000000115'::uuid, '16d7f82e-62b3-545e-ac1e-78e27df05852'::uuid, 'زنجبار', 'Zinjibar', 'زنجبار zinjibar zunjubar ابين', 13.142950, 45.411192, 10.00, 'City', false, 24, true, 'OCHA_HDX', 'Verified', 'Governorate capital of Abyan. Name: YemenOpenSource/Yemen-info (MIT); coordinates: OCHA/HDX ADM2 polygon centroid.')
ON CONFLICT (city_id) DO NOTHING;

-- 5. Bump CITIES catalog version so mobile/web delta sync receives the cleaned catalog
UPDATE administration.catalog_versions
SET current_version = current_version + 1,
    updated_at_utc = now()
WHERE catalog_key = 'CITIES';

COMMIT;
