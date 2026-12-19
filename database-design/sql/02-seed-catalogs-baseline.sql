-- ============================================================================
-- Hamoola Central Database Schema — Baseline Catalog Seed Data
-- Target: administration.* tables (idempotent inserts)
-- ============================================================================

BEGIN;

-- 1. Catalog Versions Registry
INSERT INTO administration.catalog_versions (catalog_key, current_version) VALUES
    ('COUNTRIES', 1),
    ('REGIONS', 1),
    ('CITIES', 1),
    ('DISTRICTS', 1),
    ('LOGISTICS_HUBS', 1),
    ('CARGO_CATEGORIES', 1),
    ('MEASUREMENT_UNITS', 1),
    ('PACKAGING_UNITS', 1),
    ('DOCUMENT_TYPES', 1),
    ('TRUCK_TYPES', 1),
    ('BODY_TYPES', 1),
    ('TRAILER_TYPES', 1),
    ('VEHICLE_PRESETS', 1),
    ('HANDLING_REQUIREMENTS', 1),
    ('CURRENCIES', 1),
    ('PUBLISHING_AUDIENCE_POLICIES', 1),
    ('PUBLISHING_DISTRIBUTION_POLICIES', 1),
    ('PRICING_MODE_POLICIES', 1),
    ('ACTOR_OPERATION_POLICIES', 1),
    ('SYSTEM_SETTINGS', 1)
ON CONFLICT (catalog_key) DO NOTHING;

-- 2. Currencies (including per-currency Price Floor & Min Top-Up)
INSERT INTO administration.currencies (
    currency_code, name_ar, name_en, symbol_ar, symbol_en, decimal_places,
    min_freight_amount, min_topup_amount,
    is_allowed_for_freight, is_allowed_for_cargo_value, is_active, sort_order
) VALUES
    ('YER', 'ريال يمني', 'Yemeni Rial', 'ر.ي', 'YER', 0, 5000.00, 1000.00, true, true, true, 1),
    ('SAR', 'ريال سعودي', 'Saudi Riyal', 'ر.س', 'SAR', 2, 50.00, 10.00, true, true, true, 2),
    ('USD', 'دولار أمريكي', 'US Dollar', '$', '$', 2, 10.00, 5.00, true, true, true, 3),
    ('AED', 'درهم إماراتي', 'UAE Dirham', 'د.إ', 'AED', 2, 50.00, 10.00, false, false, false, 4)
ON CONFLICT (currency_code) DO NOTHING;

-- 3. Countries
INSERT INTO administration.countries (
    country_id, iso_alpha2, iso_alpha3, dial_code, name_ar, name_en,
    primary_region_label_ar, primary_region_label_en,
    secondary_region_label_ar, secondary_region_label_en,
    data_source, verification_status, sort_order
) VALUES
    ('10000000-0000-0000-0000-000000000001', 'YE', 'YEM', '+967', 'اليمن', 'Yemen', 'المحافظة', 'Governorate', 'المديرية', 'District', 'Manual', 'Verified', 1),
    ('10000000-0000-0000-0000-000000000002', 'SA', 'SAU', '+966', 'السعودية', 'Saudi Arabia', 'المنطقة', 'Region', 'المحافظة', 'Governorate', 'Manual', 'Verified', 2),
    ('10000000-0000-0000-0000-000000000003', 'AE', 'ARE', '+971', 'الإمارات', 'United Arab Emirates', 'الإمارة', 'Emirate', NULL, NULL, 'Manual', 'Verified', 3)
ON CONFLICT (iso_alpha2) DO NOTHING;

-- 4. Regions (Sample Yemen Governorates — Level 1)
INSERT INTO administration.regions (
    region_id, country_id, admin_level, name_ar, name_en, normalized_search_text,
    data_source, verification_status, sort_order
) VALUES
    ('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 1, 'أمانة العاصمة', 'Amanat Al Asimah', 'امانه العاصمه amanat al asimah', 'Manual', 'Verified', 1),
    ('20000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001', 1, 'عدن', 'Aden', 'عدن aden', 'Manual', 'Verified', 2),
    ('20000000-0000-0000-0000-000000000003', '10000000-0000-0000-0000-000000000001', 1, 'حضرموت', 'Hadramaut', 'حضرموت hadramaut', 'Manual', 'Verified', 3),
    ('20000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000001', 1, 'تعز', 'Taiz', 'تعز taiz', 'Manual', 'Verified', 4)
ON CONFLICT (region_id) DO NOTHING;

-- 5. Cities (Including IsOtherOption fallback per Region)
INSERT INTO administration.cities (
    city_id, region_id, settlement_kind, name_ar, name_en, normalized_search_text,
    center_latitude, center_longitude, geofence_radius_km, is_other_option,
    data_source, verification_status, sort_order
) VALUES
    ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'City', 'صنعاء', 'Sana''a', 'صنعاء امانه العاصمه sanaa', 15.369445, 44.191006, 20.00, false, 'Manual', 'Verified', 1),
    ('30000000-0000-0000-0000-000000000091', '20000000-0000-0000-0000-000000000001', 'City', 'مدينة / مديرية أخرى', 'Other City / District', 'اخرى امانه العاصمه other', 15.369445, 44.191006, 25.00, true, 'Manual', 'Verified', 999),

    ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 'City', 'عدن', 'Aden', 'عدن aden', 12.785497, 45.018654, 18.00, false, 'Manual', 'Verified', 1),
    ('30000000-0000-0000-0000-000000000092', '20000000-0000-0000-0000-000000000002', 'City', 'مدينة / مديرية أخرى', 'Other City / District', 'اخرى عدن other', 12.785497, 45.018654, 25.00, true, 'Manual', 'Verified', 999),

    ('30000000-0000-0000-0000-000000000003', '20000000-0000-0000-0000-000000000003', 'City', 'المكلا', 'Mukalla', 'المكلا حضرموت mukalla', 14.542480, 49.124241, 20.00, false, 'Manual', 'Verified', 1),
    ('30000000-0000-0000-0000-000000000093', '20000000-0000-0000-0000-000000000003', 'City', 'مدينة / مديرية أخرى', 'Other City / District', 'اخرى حضرموت other', 14.542480, 49.124241, 30.00, true, 'Manual', 'Verified', 999),

    ('30000000-0000-0000-0000-000000000004', '20000000-0000-0000-0000-000000000004', 'City', 'تعز', 'Taiz', 'تعز taiz', 13.579520, 44.020910, 15.00, false, 'Manual', 'Verified', 1),
    ('30000000-0000-0000-0000-000000000094', '20000000-0000-0000-0000-000000000004', 'City', 'مدينة / مديرية أخرى', 'Other City / District', 'اخرى تعز other', 13.579520, 44.020910, 25.00, true, 'Manual', 'Verified', 999)
ON CONFLICT (city_id) DO NOTHING;

-- 6. Districts (Sample + IsOtherOption fallback per City)
INSERT INTO administration.districts (
    district_id, city_id, local_unit_kind, name_ar, name_en, normalized_search_text,
    center_latitude, center_longitude, geofence_radius_km, is_other_option,
    data_source, verification_status, sort_order
) VALUES
    ('40000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 'Neighborhood', 'السبعين', 'Al Sabeen', 'السبعين صنعاء alsabeen', 15.323000, 44.205000, 6.00, false, 'Manual', 'Verified', 1),
    ('40000000-0000-0000-0000-000000000091', '30000000-0000-0000-0000-000000000001', 'Neighborhood', 'حي / منطقة أخرى', 'Other District', 'حي منطقه اخرى صنعاء other', NULL, NULL, NULL, true, 'Manual', 'Verified', 999),

    ('40000000-0000-0000-0000-000000000002', '30000000-0000-0000-0000-000000000002', 'Neighborhood', 'خور مكسر', 'Khormaksar', 'خور مكسر عدن khormaksar', 12.811000, 45.036000, 5.00, false, 'Manual', 'Verified', 1),
    ('40000000-0000-0000-0000-000000000003', '30000000-0000-0000-0000-000000000002', 'Neighborhood', 'المنصورة', 'Al Mansoura', 'المنصوره عدن mansoura', 12.852000, 44.978000, 6.00, false, 'Manual', 'Verified', 2),
    ('40000000-0000-0000-0000-000000000092', '30000000-0000-0000-0000-000000000002', 'Neighborhood', 'حي / منطقة أخرى', 'Other District', 'حي منطقه اخرى عدن other', NULL, NULL, NULL, true, 'Manual', 'Verified', 999)
ON CONFLICT (district_id) DO NOTHING;

-- 7. Cargo Categories
INSERT INTO administration.cargo_categories (
    cargo_category_id, code, name_ar, name_en,
    visible_to_individual_shipper, requires_custom_description,
    is_restricted_or_hazardous, is_photo_required, icon_key, sort_order
) VALUES
    ('50000000-0000-0000-0000-000000000001', 'FOOD', 'مواد غذائية', 'Food & Beverages', true, false, false, false, 'cargo_food', 1),
    ('50000000-0000-0000-0000-000000000002', 'CONSTRUCTION', 'مواد بناء', 'Construction Materials', true, false, false, false, 'cargo_construction', 2),
    ('50000000-0000-0000-0000-000000000003', 'FURNITURE', 'أثاث ومنقولات', 'Furniture & Household', true, false, false, true, 'cargo_furniture', 3),
    ('50000000-0000-0000-0000-000000000004', 'AGRICULTURE', 'منتجات زراعية', 'Agricultural Produce', true, false, false, false, 'cargo_agriculture', 4),
    ('50000000-0000-0000-0000-000000000005', 'CHEMICALS', 'مواد كيميائية وصناعية', 'Chemicals & Industrial', false, false, true, false, 'cargo_chemicals', 5),
    ('50000000-0000-0000-0000-000000000099', 'OTHER', 'أخرى', 'Other', true, true, false, true, 'cargo_other', 999)
ON CONFLICT (code) DO NOTHING;

-- 8. Measurement Units
INSERT INTO administration.measurement_units (
    unit_id, code, name_ar, name_en, symbol_ar, symbol_en,
    unit_category, conversion_factor_to_base, visible_to_individual_shipper, sort_order
) VALUES
    ('51000000-0000-0000-0000-000000000001', 'KG', 'كيلوجرام', 'Kilogram', 'كجم', 'kg', 'Weight', 1.000000, true, 1),
    ('51000000-0000-0000-0000-000000000002', 'TON', 'طن', 'Metric Ton', 'طن', 't', 'Weight', 1000.000000, true, 2),
    ('51000000-0000-0000-0000-000000000003', 'CBM', 'متر مكعب', 'Cubic Meter', 'م³', 'm³', 'Volume', 1.000000, false, 3),
    ('51000000-0000-0000-0000-000000000004', 'LITER', 'لتر', 'Liter', 'لتر', 'L', 'Volume', 0.001000, false, 4)
ON CONFLICT (code) DO NOTHING;

-- 9. Packaging Units
INSERT INTO administration.packaging_units (
    packaging_unit_id, code, name_ar, name_en,
    requires_custom_description, visible_to_individual_shipper, icon_key, sort_order
) VALUES
    ('52000000-0000-0000-0000-000000000001', 'CARTON', 'كرتون', 'Carton', false, true, 'pkg_carton', 1),
    ('52000000-0000-0000-0000-000000000002', 'BAG', 'كيس / شوال', 'Bag / Sack', false, true, 'pkg_bag', 2),
    ('52000000-0000-0000-0000-000000000003', 'PIECE', 'قطعة', 'Piece', false, true, 'pkg_piece', 3),
    ('52000000-0000-0000-0000-000000000004', 'PALLET', 'طبلية (بالت)', 'Pallet', false, false, 'pkg_pallet', 4),
    ('52000000-0000-0000-0000-000000000005', 'BUNDLE', 'ربطة / حزمة', 'Bundle', false, true, 'pkg_bundle', 5),
    ('52000000-0000-0000-0000-000000000006', 'BARREL', 'برميل', 'Barrel / Drum', false, false, 'pkg_barrel', 6),
    ('52000000-0000-0000-0000-000000000007', 'CRATE', 'صندوق خشبي', 'Crate', false, false, 'pkg_crate', 7),
    ('52000000-0000-0000-0000-000000000099', 'OTHER', 'أخرى', 'Other', true, true, 'pkg_other', 999)
ON CONFLICT (code) DO NOTHING;

-- 10. Document Types
INSERT INTO administration.document_types (
    document_type_id, code, name_ar, name_en,
    requires_custom_description, visible_to_individual_shipper, sort_order
) VALUES
    ('53000000-0000-0000-0000-000000000001', 'DISPATCH_ORDER', 'إذن صرف', 'Dispatch Order', false, true, 1),
    ('53000000-0000-0000-0000-000000000002', 'DELIVERY_ORDER', 'إذن تسليم حاوية (DO)', 'Delivery Order (Container)', false, false, 2),
    ('53000000-0000-0000-0000-000000000003', 'GATE_PASS', 'تصريح دخول ميناء / مصنع', 'Port / Facility Gate Pass', false, false, 3),
    ('53000000-0000-0000-0000-000000000004', 'PACKING_LIST', 'قائمة تعبئة', 'Packing List', false, false, 4),
    ('53000000-0000-0000-0000-000000000005', 'CUSTOMS_DECLARATION', 'بيان جمركي', 'Customs Declaration', false, false, 5),
    ('53000000-0000-0000-0000-000000000006', 'TRANSIT_PERMIT', 'تصريح مرور / نقل خاص', 'Transit / Special Permit', false, true, 6),
    ('53000000-0000-0000-0000-000000000007', 'OPERATIONAL_INVOICE', 'فاتورة تشغيلية', 'Operational Invoice', false, true, 7),
    ('53000000-0000-0000-0000-000000000099', 'OTHER', 'وثيقة أخرى', 'Other Document', true, true, 999)
ON CONFLICT (code) DO NOTHING;

-- 11. Truck Types
INSERT INTO administration.truck_types (
    truck_type_id, code, name_ar, name_en, structural_category,
    requires_custom_description, default_min_payload_tons, default_max_payload_tons, axle_count, icon_key, sort_order
) VALUES
    ('60000000-0000-0000-0000-000000000001', 'DYNA', 'دينا', 'Dyna / Light Truck', 'Rigid', false, 1.50, 4.50, 2, 'truck_dyna', 1),
    ('60000000-0000-0000-0000-000000000002', 'LORRY', 'لوري', 'Lorry / Medium Truck', 'Rigid', false, 5.00, 12.00, 2, 'truck_lorry', 2),
    ('60000000-0000-0000-0000-000000000003', 'SIX_WHEELER', 'سكس', 'Six-Wheeler Heavy Rigid', 'Rigid', false, 12.00, 22.00, 3, 'truck_six_wheeler', 3),
    ('60000000-0000-0000-0000-000000000004', 'TRACTOR_HEAD', 'رأس تريلا', 'Tractor Head', 'Articulated', false, 20.00, 60.00, 3, 'truck_tractor_head', 4),
    ('60000000-0000-0000-0000-000000000099', 'OTHER', 'أخرى', 'Other', 'Custom', true, 0.00, 100.00, NULL, 'truck_other', 999)
ON CONFLICT (code) DO NOTHING;

-- 12. Body Types
INSERT INTO administration.body_types (
    body_type_id, code, name_ar, name_en, requires_temperature_control, icon_key, sort_order
) VALUES
    ('61000000-0000-0000-0000-000000000001', 'FLATBED', 'مسطح (سطحة)', 'Flatbed', false, 'body_flatbed', 1),
    ('61000000-0000-0000-0000-000000000002', 'DRY_BOX', 'صندوق مغلق', 'Dry Box', false, 'body_dry_box', 2),
    ('61000000-0000-0000-0000-000000000003', 'REEFER', 'مبرد (براد)', 'Reefer (Refrigerated)', true, 'body_reefer', 3),
    ('61000000-0000-0000-0000-000000000004', 'DROPSIDE', 'جوانب', 'Dropside', false, 'body_dropside', 4),
    ('61000000-0000-0000-0000-000000000005', 'TIPPER', 'قلاب', 'Tipper', false, 'body_tipper', 5),
    ('61000000-0000-0000-0000-000000000006', 'TANKER', 'صهريج', 'Tanker', false, 'body_tanker', 6)
ON CONFLICT (code) DO NOTHING;

-- 13. Trailer Types
INSERT INTO administration.trailer_types (
    trailer_type_id, code, name_ar, name_en, equivalent_body_type_id,
    standard_length_feet, max_payload_tons, icon_key, sort_order
) VALUES
    ('62000000-0000-0000-0000-000000000001', 'SEMI_FLATBED_40', 'مقطورة سطحة 40 قدم', '40ft Semi-Flatbed', '61000000-0000-0000-0000-000000000001', 40.00, 40.00, 'trailer_flatbed', 1),
    ('62000000-0000-0000-0000-000000000002', 'LOWBED', 'مقطورة لوبد (منخفضة)', 'Lowbed Trailer', '61000000-0000-0000-0000-000000000001', 45.00, 60.00, 'trailer_lowbed', 2),
    ('62000000-0000-0000-0000-000000000003', 'CONTAINER_CHASSIS', 'شاسيه حاويات', 'Container Chassis', '61000000-0000-0000-0000-000000000001', 40.00, 35.00, 'trailer_container', 3),
    ('62000000-0000-0000-0000-000000000004', 'SEMI_REEFER', 'مقطورة براد', 'Reefer Semi-Trailer', '61000000-0000-0000-0000-000000000003', 40.00, 30.00, 'trailer_reefer', 4)
ON CONFLICT (code) DO NOTHING;

-- 14. Vehicle Presets
INSERT INTO administration.vehicle_presets (
    preset_id, display_name_ar, display_name_en, truck_type_id, body_type_id, trailer_type_id,
    visible_to_individual_shipper, sort_order
) VALUES
    ('63000000-0000-0000-0000-000000000001', 'دينا مسطحة', 'Flatbed Dyna', '60000000-0000-0000-0000-000000000001', '61000000-0000-0000-0000-000000000001', NULL, true, 1),
    ('63000000-0000-0000-0000-000000000002', 'دينا براد', 'Reefer Dyna', '60000000-0000-0000-0000-000000000001', '61000000-0000-0000-0000-000000000003', NULL, true, 2),
    ('63000000-0000-0000-0000-000000000003', 'سكس جوانب', 'Dropside Six-Wheeler', '60000000-0000-0000-0000-000000000003', '61000000-0000-0000-0000-000000000004', NULL, true, 3),
    ('63000000-0000-0000-0000-000000000004', 'تريلا سطحة 40 قدم', '40ft Flatbed Trailer', '60000000-0000-0000-0000-000000000004', NULL, '62000000-0000-0000-0000-000000000001', false, 4),
    ('63000000-0000-0000-0000-000000000005', 'تريلا براد', 'Reefer Trailer', '60000000-0000-0000-0000-000000000004', NULL, '62000000-0000-0000-0000-000000000004', false, 5)
ON CONFLICT (preset_id) DO NOTHING;

-- 15. Handling Requirements
INSERT INTO administration.handling_requirements (
    requirement_id, code, name_ar, name_en, applies_to_all_vehicles,
    requires_custom_description, visible_to_individual_shipper, icon_key, sort_order
) VALUES
    ('64000000-0000-0000-0000-000000000001', 'TARPING', 'غطاء طربال ضد المطر والشمس', 'Tarping Required', false, false, true, 'req_tarp', 1),
    ('64000000-0000-0000-0000-000000000002', 'STRAPS_CHAINS', 'أحزمة وسلاسل تثبيت', 'Straps & Chains', false, false, false, 'req_chains', 2),
    ('64000000-0000-0000-0000-000000000003', 'LIFTGATE', 'بوابة هيدروليكية خلفية', 'Hydraulic Liftgate', false, false, false, 'req_liftgate', 3),
    ('64000000-0000-0000-0000-000000000004', 'PRE_COOLING', 'تبريد مسبق قبل الوصول', 'Pre-Cooling Required', false, false, false, 'req_precool', 4),
    ('64000000-0000-0000-0000-000000000005', 'HSE_PPE_KIT', 'معدات سلامة لدخول المصانع (HSE)', 'HSE Safety PPE Kit', true, false, false, 'req_hse', 5),
    ('64000000-0000-0000-0000-000000000006', 'CRANE_LOADER', 'ونش / رافعة تحميل على الشاحنة', 'Truck-Mounted Crane', false, false, true, 'req_crane', 6),
    ('64000000-0000-0000-0000-000000000007', 'ESCORT_VEHICLE', 'سيارة مرافقة للأحمال الاستثنائية', 'Escort Vehicle', false, false, false, 'req_escort', 7),
    ('64000000-0000-0000-0000-000000000099', 'OTHER', 'متطلب مناولة آخر', 'Other Handling Requirement', true, true, true, 'req_other', 999)
ON CONFLICT (code) DO NOTHING;

-- 16. Handling Requirement to BodyType Mapping
INSERT INTO administration.handling_requirement_body_types (requirement_id, body_type_id) VALUES
    -- Flatbed & Dropside -> Tarping, Straps/Chains, Crane, Escort
    ('64000000-0000-0000-0000-000000000001', '61000000-0000-0000-0000-000000000001'), -- TARPING -> FLATBED
    ('64000000-0000-0000-0000-000000000001', '61000000-0000-0000-0000-000000000004'), -- TARPING -> DROPSIDE
    ('64000000-0000-0000-0000-000000000002', '61000000-0000-0000-0000-000000000001'), -- STRAPS -> FLATBED
    ('64000000-0000-0000-0000-000000000002', '61000000-0000-0000-0000-000000000004'), -- STRAPS -> DROPSIDE
    ('64000000-0000-0000-0000-000000000006', '61000000-0000-0000-0000-000000000001'), -- CRANE -> FLATBED
    ('64000000-0000-0000-0000-000000000007', '61000000-0000-0000-0000-000000000001'), -- ESCORT -> FLATBED
    -- Dry Box & Reefer -> Liftgate
    ('64000000-0000-0000-0000-000000000003', '61000000-0000-0000-0000-000000000002'), -- LIFTGATE -> DRY_BOX
    ('64000000-0000-0000-0000-000000000003', '61000000-0000-0000-0000-000000000003'), -- LIFTGATE -> REEFER
    -- Reefer -> Pre-Cooling
    ('64000000-0000-0000-0000-000000000004', '61000000-0000-0000-0000-000000000003')  -- PRE_COOLING -> REEFER
ON CONFLICT (requirement_id, body_type_id) DO NOTHING;

-- 17. Publishing Audience Policies
INSERT INTO administration.publishing_audience_policies (
    audience_code, name_ar, name_en, description_ar, description_en,
    allowed_for_individual_shipper, is_default_for_individual_shipper,
    allowed_for_commercial_shipper, is_default_for_commercial_shipper,
    allowed_for_outbound_partner, is_default_for_outbound_partner,
    icon_key, sort_order
) VALUES
    (
        'AllProviders',
        'لجميع الناقلين (سائقون مستقلون ومكاتب نقل)',
        'All Providers (Independent Drivers & Transport Partners)',
        'تظهر الشحنة للسائقين المستقلين ومكاتب النقل المؤهلين لتحقيق أسرع استجابة.',
        'Visible to both qualified independent drivers and transport partners.',
        true, true,
        true, true,
        false, false,
        'aud_all', 1
    ),
    (
        'IndependentDriversOnly',
        'السائقون المستقلون فقط',
        'Independent Drivers Only',
        'تظهر الشحنة للسائقين المستقلين فقط دون مكاتب النقل.',
        'Visible exclusively to qualified independent drivers.',
        true, false,
        true, false,
        true, true,
        'aud_drivers', 2
    ),
    (
        'TransportPartnersOnly',
        'مكاتب وشركات النقل فقط',
        'Transport Partners Only',
        'تُحصر الشحنة بمكاتب وشركات النقل المعتمدة فقط.',
        'Visible exclusively to verified transport partners.',
        true, false,
        true, false,
        false, false,
        'aud_partners', 3
    )
ON CONFLICT (audience_code) DO NOTHING;

-- 18. Publishing Distribution Scope Policies (Network options strictly for Transport Partners)
INSERT INTO administration.publishing_distribution_policies (
    distribution_scope_code, name_ar, name_en, description_ar, description_en,
    allowed_for_individual_shipper, is_default_for_individual_shipper,
    allowed_for_commercial_shipper, is_default_for_commercial_shipper,
    allowed_for_outbound_partner, is_default_for_outbound_partner,
    icon_key, sort_order
) VALUES
    (
        'OpenMarketplaceOnly',
        'السوق المفتوح فقط',
        'Open Marketplace Only',
        'تُطرح الشحنة مباشرة في السوق العام.',
        'Publish directly to the open marketplace.',
        true, true,
        true, true,
        true, true,
        'dist_open', 1
    ),
    (
        'PrivateNetworkOnly',
        'شبكتي الخاصة فقط',
        'My Private Network Only',
        'تُطرح حصرياً لسائقي شبكة مكتب النقل الخاصة دون الظهور في السوق العام.',
        'Publish exclusively to your private driver network.',
        false, false,
        false, false,
        true, false,
        'dist_network', 2
    ),
    (
        'NetworkThenMarketplace',
        'شبكتي الخاصة أولاً ثم السوق المفتوح',
        'Private Network First, Then Open Marketplace',
        'تُطرح لشبكة المكتب الخاصة أولاً، وتنتقل تلقائياً للسوق المفتوح عند انتهاء المهلة.',
        'Offer to private network first, then auto-transition to open marketplace on timeout.',
        false, false,
        false, false,
        true, false,
        'dist_waterfall', 3
    )
ON CONFLICT (distribution_scope_code) DO NOTHING;

-- 19. Pricing Mode Policies
INSERT INTO administration.pricing_mode_policies (
    pricing_mode_code, name_ar, name_en, description_ar, description_en,
    allowed_for_individual_shipper, is_default_for_individual_shipper,
    allowed_for_commercial_shipper, is_default_for_commercial_shipper,
    allowed_for_outbound_partner, is_default_for_outbound_partner,
    icon_key, sort_order
) VALUES
    (
        'FixedPriceInstantBook',
        'حجز فوري بسعر ثابت',
        'Fixed Price Instant Book',
        'يتطلب توفر الرصيد في المحفظة عند النشر ويتم تأكيد الحجز فوراً لأول ناقل مؤهل.',
        'Requires wallet balance pre-hold on publish; confirms immediately upon instant booking.',
        true, true,
        true, false,
        true, true,
        'price_instant', 1
    ),
    (
        'OpenBidding',
        'قابل لتقديم العروض (مزايدة مفتوحة)',
        'Open Bidding',
        'يمكن النشر برصيد صفر واستقبال عروض الناقلين ثم الشحن قبل الترسية.',
        'Publish with zero balance, collect competitive bids, and fund wallet prior to awarding.',
        true, false,
        true, true,
        true, false,
        'price_bidding', 2
    )
ON CONFLICT (pricing_mode_code) DO NOTHING;

-- 20. Actor Operation Policies (4 Financial/Operational Roles, 0% v1 Commission)
INSERT INTO administration.actor_operation_policies (
    actor_role_code, name_ar, name_en,
    owner_commission_rate, provider_commission_rate,
    can_create_and_publish_loads, can_use_private_network, can_place_bids,
    can_instant_book, can_request_reversal, can_topup_wallet, can_withdraw_payout,
    max_published_loads_override, max_pending_bids_override
) VALUES
    ('IndividualShipper', 'شاحن عادي (فرد)', 'Individual Shipper', 0.0000, 0.0000, true, false, false, false, true, true, true, NULL, NULL),
    ('CommercialShipper', 'شاحن تجاري (شركة/تاجر)', 'Commercial Shipper', 0.0000, 0.0000, true, false, false, false, true, true, true, 50, NULL),
    ('TransportPartner', 'شريك نقل (مكتب/أسطول)', 'Transport Partner', 0.0000, 0.0000, true, true, true, true, true, true, true, 100, NULL),
    ('IndependentDriver', 'سائق مستقل', 'Independent Driver', 0.0000, 0.0000, false, false, true, true, true, true, true, NULL, 5)
ON CONFLICT (actor_role_code) DO NOTHING;

-- 21. System Settings Baseline v1 + Initial Audit Entry
INSERT INTO administration.system_settings (
    settings_id, settings_version, is_current,
    require_pre_hold_on_instant_book_publish,
    change_reason, created_by_actor_user_id, created_by_role
) VALUES (
    '70000000-0000-0000-0000-000000000001', 1, true,
    false,
    'Initial v1 baseline system settings per approved database design',
    '00000000-0000-0000-0000-000000000000', 'SystemSeed'
)
ON CONFLICT (settings_version) DO NOTHING;

INSERT INTO administration.system_settings_audit_log (
    audit_id, settings_version, previous_settings_version, changed_fields,
    previous_snapshot_json, new_snapshot_json,
    change_reason, changed_by_actor_user_id, changed_by_role
)
SELECT
    '71000000-0000-0000-0000-000000000001', 1, NULL,
    ARRAY['BASELINE_SEED_V1'],
    '{}'::jsonb,
    jsonb_build_object(
        'settingsVersion', 1,
        'minPickupLeadMinutes', 30,
        'defaultIndividualPickupWindowMinutes', 120,
        'maxPickupAdvanceDays', 30,
        'prePickupCutoffMinutes', 60,
        'noShowGraceMinutes', 30,
        'maxActiveDraftsPerOwner', 20,
        'maxActivePublishedLoadsPerOwner', 15,
        'maxStopsPerLoad', 10,
        'allowMultistopForIndividual', false,
        'maxItemsPerLoad', 30,
        'maxCargoPhotosPerLoad', 6,
        'maxSupportingDocsPerLoad', 5,
        'maxCargoPhotoSizeMb', 10,
        'maxSupportingDocSizeMb', 25,
        'minNetworkPhaseMinutes', 15,
        'maxNetworkPhaseMinutes', 1440,
        'defaultNetworkPhaseMinutes', 60,
        'minBiddingWindowMinutes', 30,
        'maxBiddingWindowMinutes', 10080,
        'maxPublishingCyclesPerLoad', 10,
        'defaultDriverSearchRadiusKm', 50,
        'maxDriverSearchRadiusKm', 300,
        'biddingAntiSnipingThresholdMinutes', 0,
        'biddingAntiSnipingExtendMinutes', 0,
        'biddingAntiSnipingMaxExtensions', 0,
        'requirePreHoldOnInstantBookPublish', false,
        'allowOpenBiddingWithZeroBalance', true,
        'maxBidRevisionsPerBid', 5,
        'bidWithdrawCutoffMinutes', 0,
        'maxPendingBidsPerIndependentDriver', 5,
        'reversalResponseWindowMinutes', 60,
        'freeReversalHoursBeforePickup', 8,
        'lateReversalCompensationRate', 0,
        'topupReceiptReviewSlaMinutes', 120,
        'payoutReviewSlaMinutes', 120,
        'settlementAutoConfirmHours', 48,
        'disputeClaimWindowHours', 72,
        'sagaMaxAutoRetries', 5
    ),
    'Initial v1 baseline system settings seed',
    '00000000-0000-0000-0000-000000000000',
    'SystemSeed'
WHERE NOT EXISTS (
    SELECT 1 FROM administration.system_settings_audit_log WHERE settings_version = 1
);

COMMIT;
