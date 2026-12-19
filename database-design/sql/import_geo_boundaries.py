import os
import json
import uuid
import urllib.request
import psycopg2

GEO_DIR = r"C:\Users\Mostafa Tonin\.gemini\antigravity\brain\3857fd8f-2209-4da0-9df4-c805b02b94d2\scratch\geo_stage2"
DB_DSN = "dbname=hamoola_db_test user=postgres password=123456 host=localhost port=5432"

NS_GEO = uuid.UUID("a4b8d19e-71f4-4c5b-9f13-0d82e3b41002")

# Country UUIDs from 02-seed-catalogs-baseline.sql
COUNTRY_YE = "10000000-0000-0000-0000-000000000001"
COUNTRY_SA = "10000000-0000-0000-0000-000000000002"
COUNTRY_AE = "10000000-0000-0000-0000-000000000003"

# Preserve existing seeded Yemen L1 UUIDs
EXISTING_YEM_L1_IDS = {
    "YEM.003": "20000000-0000-0000-0000-000000000001",  # أمانة العاصمة
    "YEM.014": "20000000-0000-0000-0000-000000000002",  # عدن
    "YEM.009": "20000000-0000-0000-0000-000000000003",  # حضرموت
    "YEM.005": "20000000-0000-0000-0000-000000000004",  # تعز
}

YEM_L1_CLEAN_NAMES = {
    "YEM.001": ("إب", "Ibb"),
    "YEM.002": ("أبين", "Abyan"),
    "YEM.003": ("أمانة العاصمة", "Amanat Al Asimah"),
    "YEM.004": ("البيضاء", "Al Bayda"),
    "YEM.005": ("تعز", "Taiz"),
    "YEM.006": ("الجوف", "Al Jawf"),
    "YEM.007": ("حجة", "Hajjah"),
    "YEM.008": ("الحديدة", "Al Hudaydah"),
    "YEM.009": ("حضرموت", "Hadramaut"),
    "YEM.010": ("ذمار", "Dhamar"),
    "YEM.011": ("شبوة", "Shabwah"),
    "YEM.012": ("صعدة", "Sa'dah"),
    "YEM.013": ("صنعاء", "Sana'a"),
    "YEM.014": ("عدن", "Aden"),
    "YEM.015": ("لحج", "Lahj"),
    "YEM.016": ("مأرب", "Ma'rib"),
    "YEM.017": ("المحويت", "Al Mahwit"),
    "YEM.018": ("المهرة", "Al Maharah"),
    "YEM.019": ("عمران", "Amran"),
    "YEM.020": ("الضالع", "Ad Dali'"),
    "YEM.021": ("ريمة", "Raymah"),
    "YEM.022": ("سقطرى", "Socotra"),
}

SAU_L1_NAMES = {
    "SA-01": ("منطقة الرياض", "Riyadh Region", 1),
    "SA-02": ("منطقة مكة المكرمة", "Makkah Region", 2),
    "SA-03": ("منطقة المدينة المنورة", "Al Madinah Region", 3),
    "SA-04": ("المنطقة الشرقية", "Eastern Region", 4),
    "SA-05": ("منطقة القصيم", "Al-Qassim Region", 5),
    "SA-06": ("منطقة حائل", "Hail Region", 6),
    "SA-07": ("منطقة تبوك", "Tabuk Region", 7),
    "SA-08": ("منطقة الحدود الشمالية", "Northern Borders Region", 8),
    "SA-09": ("منطقة جازان", "Jazan Region", 9),
    "SA-10": ("منطقة نجران", "Najran Region", 10),
    "SA-11": ("منطقة الباحة", "Al Bahah Region", 11),
    "SA-12": ("منطقة الجوف", "Al Jawf Region", 12),
    "SA-14": ("منطقة عسير", "'Asir Region", 13),
}

ARE_L1_NAMES = {
    "AE-AZ": ("أبوظبي", "Abu Dhabi", 1),
    "AE-DU": ("دبي", "Dubai", 2),
    "AE-SH": ("الشارقة", "Sharjah", 3),
    "AE-AJ": ("عجمان", "Ajman", 4),
    "AE-UQ": ("أم القيوين", "Umm al-Quwain", 5),
    "AE-RK": ("رأس الخيمة", "Ras al-Khaimah", 6),
    "AE-FU": ("الفجيرة", "Fujairah", 7),
}


def normalize_arabic(text):
    if not text:
        return ""
    out = []
    for ch in text.strip():
        if ("\u064B" <= ch <= "\u065F") or ch in ("\u0670", "\u0640"):
            continue
        if ch in ("أ", "إ", "آ"):
            out.append("ا")
        elif ch == "ة":
            out.append("ه")
        elif ch == "ى":
            out.append("ي")
        else:
            out.append(ch.lower())
    return "".join(out)


def build_search_text(*parts):
    tokens = []
    for p in parts:
        if p and p.strip():
            tokens.extend(normalize_arabic(p).split())
    # Deduplicate preserving order
    seen = set()
    uniq = []
    for t in tokens:
        if t not in seen:
            seen.add(t)
            uniq.append(t)
    return " ".join(uniq)


def ensure_full_gb(url, filename):
    path = os.path.join(GEO_DIR, filename)
    if not os.path.exists(path) or os.path.getsize(path) == 0:
        req = urllib.request.Request(url, headers={"User-Agent": "HamoolaGeoImporter/1.0"})
        with urllib.request.urlopen(req, timeout=60) as resp:
            with open(path, "wb") as f:
                f.write(resp.read())
    return path


def load_json(path):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def main():
    # Download full resolution ADM0/ADM1 for SAU & ARE (exact coastlines)
    sau_adm0_path = ensure_full_gb(
        "https://www.geoboundaries.org/data/snapshots/1c423398df24ddf6e730b116567d2181c9782778d0459c3f3b76ca2f9f12b6bc/gbOpen/SAU/ADM0/geoBoundaries-SAU-ADM0.geojson",
        "SAU_ADM0_full.geojson",
    )
    sau_adm1_path = ensure_full_gb(
        "https://www.geoboundaries.org/data/snapshots/1c423398df24ddf6e730b116567d2181c9782778d0459c3f3b76ca2f9f12b6bc/gbOpen/SAU/ADM1/geoBoundaries-SAU-ADM1.geojson",
        "SAU_ADM1_full.geojson",
    )
    are_adm0_path = ensure_full_gb(
        "https://www.geoboundaries.org/data/snapshots/1c423398df24ddf6e730b116567d2181c9782778d0459c3f3b76ca2f9f12b6bc/gbOpen/ARE/ADM0/geoBoundaries-ARE-ADM0.geojson",
        "ARE_ADM0_full.geojson",
    )
    are_adm1_path = ensure_full_gb(
        "https://www.geoboundaries.org/data/snapshots/1c423398df24ddf6e730b116567d2181c9782778d0459c3f3b76ca2f9f12b6bc/gbOpen/ARE/ADM1/geoBoundaries-ARE-ADM1.geojson",
        "ARE_ADM1_full.geojson",
    )

    yem0 = load_json(os.path.join(GEO_DIR, "yem_hdx", "yem_admin0.geojson"))["features"]
    yem1 = load_json(os.path.join(GEO_DIR, "yem_hdx", "yem_admin1.geojson"))["features"]
    yem2 = load_json(os.path.join(GEO_DIR, "yem_hdx", "yem_admin2.geojson"))["features"]
    sau0 = load_json(sau_adm0_path)["features"]
    sau1 = load_json(sau_adm1_path)["features"]
    are0 = load_json(are_adm0_path)["features"]
    are1 = load_json(are_adm1_path)["features"]

    batch_ye_id = str(uuid.uuid5(NS_GEO, "batch:OCHA_HDX:cod-ab-yem:2026-12-08"))
    batch_sa_id = str(uuid.uuid5(NS_GEO, "batch:GeoBoundaries:SAU:ADM0-ADM1:2017"))
    batch_ae_id = str(uuid.uuid5(NS_GEO, "batch:GeoBoundaries:ARE:ADM0-ADM1:2017"))

    conn = psycopg2.connect(DB_DSN)
    conn.autocommit = False
    try:
        with conn.cursor() as cur:
            # 1. Register GeoImportBatches
            batches = [
                (
                    batch_ye_id,
                    "OCHA_HDX",
                    "2026-12-08 (cod-ab-yem v1)",
                    "CC BY-IGO",
                    "OCHA / HDX Yemen Subnational Administrative Boundaries (COD-AB)",
                    "Yemen ADM0 (1 country), ADM1 (22 governorates), ADM2 (335 districts)",
                    len(yem0) + len(yem1) + len(yem2),
                ),
                (
                    batch_sa_id,
                    "GeoBoundaries",
                    "gbOpen 2017 (SAU ADM0/ADM1)",
                    "ODbL 1.0",
                    "geoBoundaries Open Database (www.geoboundaries.org) — Saudi Arabia ADM0/ADM1",
                    "Saudi Arabia ADM0 (1 country) and ADM1 (13 official regions)",
                    len(sau0) + len(sau1),
                ),
                (
                    batch_ae_id,
                    "GeoBoundaries",
                    "gbOpen 1995/2017 (ARE ADM0/ADM1)",
                    "Public Domain / ODbL 1.0",
                    "geoBoundaries Open Database (www.geoboundaries.org) — United Arab Emirates ADM0/ADM1",
                    "United Arab Emirates ADM0 (1 country) and ADM1 (7 official emirates)",
                    len(are0) + len(are1),
                ),
            ]
            for b in batches:
                cur.execute(
                    """
                    INSERT INTO administration.geo_import_batches (
                        batch_id, source_name, source_version, license_code, attribution_text,
                        scope_notes, records_affected_count
                    ) VALUES (%s, %s, %s, %s, %s, %s, %s)
                    ON CONFLICT (batch_id) DO UPDATE SET
                        source_version = EXCLUDED.source_version,
                        license_code = EXCLUDED.license_code,
                        attribution_text = EXCLUDED.attribution_text,
                        scope_notes = EXCLUDED.scope_notes,
                        records_affected_count = EXCLUDED.records_affected_count,
                        imported_at_utc = now();
                    """,
                    b,
                )

            # 2. Update Country Boundaries (YE, SA, AE)
            geom_expr = "ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(%s), 4326)), 3))"

            def update_country_boundary(country_id, geojson_obj, quality, batch_id, source_name):
                cur.execute(
                    f"""
                    UPDATE administration.countries
                    SET boundary_geom = {geom_expr},
                        boundary_quality = %s,
                        boundary_import_batch_id = %s,
                        boundary_updated_at_utc = now(),
                        data_source = %s,
                        verification_status = 'Verified',
                        updated_at_utc = now()
                    WHERE country_id = %s;
                    """,
                    (json.dumps(geojson_obj), quality, batch_id, source_name, country_id),
                )

            update_country_boundary(COUNTRY_YE, yem0[0]["geometry"], "Exact", batch_ye_id, "OCHA_HDX")
            update_country_boundary(COUNTRY_SA, sau0[0]["geometry"], "Exact", batch_sa_id, "GeoBoundaries")
            update_country_boundary(COUNTRY_AE, are0[0]["geometry"], "Exact", batch_ae_id, "GeoBoundaries")

            # 3. Upsert Yemen ADM1 (22 Governorates)
            yem1_sorted = sorted(yem1, key=lambda f: f["properties"]["adm1_pcode"])
            yem1_id_by_pcode = {}
            for idx, feat in enumerate(yem1_sorted, 1):
                p = feat["properties"]
                pcode = p["adm1_pcode"]
                rid = EXISTING_YEM_L1_IDS.get(pcode, str(uuid.uuid5(NS_GEO, f"region:YE:{pcode}")))
                yem1_id_by_pcode[pcode] = rid
                name_ar, name_en = YEM_L1_CLEAN_NAMES[pcode]
                search_txt = build_search_text(name_ar, p.get("adm1_name1"), name_en, p.get("adm1_name"))
                sort_ord = idx if pcode not in EXISTING_YEM_L1_IDS else {"YEM.003": 1, "YEM.014": 2, "YEM.009": 3, "YEM.005": 4}[pcode]
                cur.execute(
                    f"""
                    INSERT INTO administration.regions (
                        region_id, country_id, parent_region_id, admin_level, parent_admin_level,
                        name_ar, name_en, normalized_search_text,
                        boundary_geom, boundary_quality, boundary_import_batch_id, boundary_updated_at_utc,
                        data_source, verification_status, sort_order, is_active
                    ) VALUES (
                        %s, %s, NULL, 1, NULL,
                        %s, %s, %s,
                        {geom_expr}, 'Exact', %s, now(),
                        'OCHA_HDX', 'Verified', %s, true
                    )
                    ON CONFLICT (region_id) DO UPDATE SET
                        name_ar = EXCLUDED.name_ar,
                        name_en = EXCLUDED.name_en,
                        normalized_search_text = EXCLUDED.normalized_search_text,
                        boundary_geom = EXCLUDED.boundary_geom,
                        boundary_quality = EXCLUDED.boundary_quality,
                        boundary_import_batch_id = EXCLUDED.boundary_import_batch_id,
                        boundary_updated_at_utc = now(),
                        data_source = 'OCHA_HDX',
                        verification_status = 'Verified',
                        updated_at_utc = now();
                    """,
                    (rid, COUNTRY_YE, name_ar, name_en, search_txt, json.dumps(feat["geometry"]), batch_ye_id, sort_ord),
                )

            # 4. Upsert Yemen ADM2 (335 Directorates linked to ADM1 via Composite FK)
            yem2_sorted = sorted(yem2, key=lambda f: f["properties"]["adm2_pcode"])
            for idx, feat in enumerate(yem2_sorted, 1):
                p = feat["properties"]
                pcode2 = p["adm2_pcode"]
                pcode1 = p["adm1_pcode"]
                parent_rid = yem1_id_by_pcode[pcode1]
                rid2 = str(uuid.uuid5(NS_GEO, f"region:YE:{pcode2}"))
                name_ar = p["adm2_name1"].strip()
                name_en = p["adm2_name"].strip()
                parent_ar, parent_en = YEM_L1_CLEAN_NAMES[pcode1]
                search_txt = build_search_text(name_ar, name_en, parent_ar, parent_en)
                cur.execute(
                    f"""
                    INSERT INTO administration.regions (
                        region_id, country_id, parent_region_id, admin_level, parent_admin_level,
                        name_ar, name_en, normalized_search_text,
                        boundary_geom, boundary_quality, boundary_import_batch_id, boundary_updated_at_utc,
                        data_source, verification_status, sort_order, is_active
                    ) VALUES (
                        %s, %s, %s, 2, 1,
                        %s, %s, %s,
                        {geom_expr}, 'Exact', %s, now(),
                        'OCHA_HDX', 'Verified', %s, true
                    )
                    ON CONFLICT (region_id) DO UPDATE SET
                        parent_region_id = EXCLUDED.parent_region_id,
                        name_ar = EXCLUDED.name_ar,
                        name_en = EXCLUDED.name_en,
                        normalized_search_text = EXCLUDED.normalized_search_text,
                        boundary_geom = EXCLUDED.boundary_geom,
                        boundary_quality = EXCLUDED.boundary_quality,
                        boundary_import_batch_id = EXCLUDED.boundary_import_batch_id,
                        boundary_updated_at_utc = now(),
                        data_source = 'OCHA_HDX',
                        verification_status = 'Verified',
                        updated_at_utc = now();
                    """,
                    (rid2, COUNTRY_YE, parent_rid, name_ar, name_en, search_txt, json.dumps(feat["geometry"]), batch_ye_id, idx),
                )

            # 5. Upsert Saudi Arabia ADM1 (13 Regions)
            for feat in sau1:
                iso = feat["properties"]["shapeISO"]
                name_ar, name_en, sort_ord = SAU_L1_NAMES[iso]
                rid = str(uuid.uuid5(NS_GEO, f"region:SA:{iso}"))
                search_txt = build_search_text(name_ar, name_en, iso)
                cur.execute(
                    f"""
                    INSERT INTO administration.regions (
                        region_id, country_id, parent_region_id, admin_level, parent_admin_level,
                        name_ar, name_en, normalized_search_text,
                        boundary_geom, boundary_quality, boundary_import_batch_id, boundary_updated_at_utc,
                        data_source, verification_status, sort_order, is_active
                    ) VALUES (
                        %s, %s, NULL, 1, NULL,
                        %s, %s, %s,
                        {geom_expr}, 'Exact', %s, now(),
                        'GeoBoundaries', 'Verified', %s, true
                    )
                    ON CONFLICT (region_id) DO UPDATE SET
                        name_ar = EXCLUDED.name_ar,
                        name_en = EXCLUDED.name_en,
                        normalized_search_text = EXCLUDED.normalized_search_text,
                        boundary_geom = EXCLUDED.boundary_geom,
                        boundary_quality = 'Exact',
                        boundary_import_batch_id = EXCLUDED.boundary_import_batch_id,
                        boundary_updated_at_utc = now(),
                        data_source = 'GeoBoundaries',
                        verification_status = 'Verified',
                        updated_at_utc = now();
                    """,
                    (rid, COUNTRY_SA, name_ar, name_en, search_txt, json.dumps(feat["geometry"]), batch_sa_id, sort_ord),
                )

            # 6. Upsert UAE ADM1 (7 Emirates)
            for feat in are1:
                iso = feat["properties"]["shapeISO"]
                name_ar, name_en, sort_ord = ARE_L1_NAMES[iso]
                rid = str(uuid.uuid5(NS_GEO, f"region:AE:{iso}"))
                search_txt = build_search_text(name_ar, name_en, iso)
                cur.execute(
                    f"""
                    INSERT INTO administration.regions (
                        region_id, country_id, parent_region_id, admin_level, parent_admin_level,
                        name_ar, name_en, normalized_search_text,
                        boundary_geom, boundary_quality, boundary_import_batch_id, boundary_updated_at_utc,
                        data_source, verification_status, sort_order, is_active
                    ) VALUES (
                        %s, %s, NULL, 1, NULL,
                        %s, %s, %s,
                        {geom_expr}, 'Exact', %s, now(),
                        'GeoBoundaries', 'Verified', %s, true
                    )
                    ON CONFLICT (region_id) DO UPDATE SET
                        name_ar = EXCLUDED.name_ar,
                        name_en = EXCLUDED.name_en,
                        normalized_search_text = EXCLUDED.normalized_search_text,
                        boundary_geom = EXCLUDED.boundary_geom,
                        boundary_quality = 'Exact',
                        boundary_import_batch_id = EXCLUDED.boundary_import_batch_id,
                        boundary_updated_at_utc = now(),
                        data_source = 'GeoBoundaries',
                        verification_status = 'Verified',
                        updated_at_utc = now();
                    """,
                    (rid, COUNTRY_AE, name_ar, name_en, search_txt, json.dumps(feat["geometry"]), batch_ae_id, sort_ord),
                )

            # 7. Bump COUNTRIES and REGIONS catalog versions
            cur.execute(
                """
                UPDATE administration.catalog_versions
                SET current_version = current_version + 1,
                    updated_at_utc = now()
                WHERE catalog_key IN ('COUNTRIES', 'REGIONS');
                """
            )
        conn.commit()
        print("SUCCESS: Stage 2 boundaries imported into hamoola_db_test!")
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


if __name__ == "__main__":
    main()
