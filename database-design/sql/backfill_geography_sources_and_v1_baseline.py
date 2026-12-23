"""
Verified Backfill Script — Geography Sources & v1 Approved Baseline
strictly verifies 1-to-1 PostGIS spatial match (IoU > 0.99) before inserting
external P-Codes/shapeISO mappings and v1 Approved baseline revisions.
NEVER modifies countries.boundary_geom or regions.boundary_geom.
"""
import json
import os
import uuid
import psycopg2

GEO_DIR = r"C:\Users\Mostafa Tonin\.gemini\antigravity\brain\3857fd8f-2209-4da0-9df4-c805b02b94d2\scratch\geo_stage2"
DB_DSN = "dbname=hamoola_db_test user=postgres password=123456 host=localhost port=5432"

SOURCE_OCHA = "51000000-0000-0000-0000-000000000001"
SOURCE_GEOB = "51000000-0000-0000-0000-000000000002"
NS_BACKFILL = uuid.UUID("c7f902ab-11e4-49b0-9f11-88a7d39b2026")


def match_single_entity(cur, country_iso2, target_level, admin_level, geom_json, ext_code):
    if target_level == "Country":
        cur.execute(
            """
            SELECT country_id, name_en, boundary_quality, boundary_import_batch_id,
                   ST_Area(ST_Intersection(boundary_geom, g.geom))
                   / NULLIF(ST_Area(ST_Union(boundary_geom, g.geom)), 0) AS iou
            FROM administration.countries
            CROSS JOIN (SELECT ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(%s), 4326)), 3)) AS geom) g
            WHERE iso_alpha2 = %s
              AND boundary_geom IS NOT NULL
              AND ST_Intersects(boundary_geom, g.geom)
            """,
            (geom_json, country_iso2),
        )
    else:
        cur.execute(
            """
            SELECT r.region_id, r.name_en, r.boundary_quality, r.boundary_import_batch_id,
                   ST_Area(ST_Intersection(r.boundary_geom, g.geom))
                   / NULLIF(ST_Area(ST_Union(r.boundary_geom, g.geom)), 0) AS iou
            FROM administration.regions r
            JOIN administration.countries c ON c.country_id = r.country_id
            CROSS JOIN (SELECT ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(%s), 4326)), 3)) AS geom) g
            WHERE c.iso_alpha2 = %s
              AND r.admin_level = %s
              AND r.boundary_geom IS NOT NULL
              AND ST_Intersects(r.boundary_geom, g.geom)
              AND ST_Area(ST_Intersection(r.boundary_geom, g.geom))
                  / NULLIF(ST_Area(ST_Union(r.boundary_geom, g.geom)), 0) > 0.99
            """,
            (geom_json, country_iso2, admin_level),
        )

    rows = cur.fetchall()
    if len(rows) != 1:
        raise RuntimeError(
            f"STOPPING BACKFILL: Non-unique match for {country_iso2} {target_level} L{admin_level} ({ext_code}): found {len(rows)} rows."
        )
    entity_id, name_en, quality, batch_id, iou = rows[0]
    if iou is None or iou <= 0.99 or batch_id is None or quality == "None":
        raise RuntimeError(
            f"STOPPING BACKFILL: Low IoU ({iou}) or missing batch ({batch_id}) for {ext_code}."
        )
    return str(entity_id), name_en, quality, str(batch_id), float(iou)


def load_features(rel_path):
    with open(os.path.join(GEO_DIR, rel_path), "r", encoding="utf-8") as f:
        return json.load(f)["features"]


def main():
    datasets = [
        ("YE", SOURCE_OCHA, "Country", 0, "adm0_pcode", None, "adm0_name", load_features(os.path.join("yem_hdx", "yem_admin0.geojson"))),
        ("YE", SOURCE_OCHA, "Region",  1, "adm1_pcode", "adm0_pcode", "adm1_name1", load_features(os.path.join("yem_hdx", "yem_admin1.geojson"))),
        ("YE", SOURCE_OCHA, "Region",  2, "adm2_pcode", "adm1_pcode", "adm2_name1", load_features(os.path.join("yem_hdx", "yem_admin2.geojson"))),
        ("SA", SOURCE_GEOB, "Country", 0, "shapeISO",   None, "shapeName", load_features("SAU_ADM0_full.geojson")),
        ("SA", SOURCE_GEOB, "Region",  1, "shapeISO",   "shapeGroup", "shapeName", load_features("SAU_ADM1_full.geojson")),
        ("AE", SOURCE_GEOB, "Country", 0, "shapeISO",   None, "shapeName", load_features("ARE_ADM0_full.geojson")),
        ("AE", SOURCE_GEOB, "Region",  1, "shapeISO",   "shapeGroup", "shapeName", load_features("ARE_ADM1_full.geojson")),
    ]

    conn = psycopg2.connect(DB_DSN)
    conn.autocommit = False
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT iso_alpha2, country_id::text FROM administration.countries")
            country_ids = {row[0]: row[1] for row in cur.fetchall()}

            total_mapped = 0
            total_revisions = 0

            for iso2, source_id, target_level, adm_lvl, code_key, parent_key, name_key, features in datasets:
                cid = country_ids[iso2]
                map_scope = "Country" if target_level == "Country" else "Region"
                for feat in features:
                    props = feat["properties"]
                    ext_code = str(props[code_key]).strip()
                    ext_parent = str(props[parent_key]).strip() if parent_key and props.get(parent_key) else None
                    ext_name = str(props.get(name_key) or "").strip() or None
                    geom_json = json.dumps(feat["geometry"])

                    entity_id, _, quality, batch_id, iou = match_single_entity(
                        cur, iso2, target_level, adm_lvl, geom_json, ext_code
                    )

                    mapping_id = str(uuid.uuid5(NS_BACKFILL, f"map:{source_id}:{cid}:{map_scope}:{ext_code}"))
                    cur.execute(
                        """
                        INSERT INTO administration.geo_source_entity_mappings (
                            mapping_id, source_id, country_id, target_scope, target_entity_id,
                            external_code, external_parent_code, external_name, match_confidence, is_verified
                        ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, true)
                        ON CONFLICT (source_id, country_id, target_scope, external_code) DO UPDATE SET
                            target_entity_id = EXCLUDED.target_entity_id,
                            external_parent_code = EXCLUDED.external_parent_code,
                            external_name = EXCLUDED.external_name,
                            match_confidence = EXCLUDED.match_confidence,
                            is_verified = true,
                            updated_at_utc = now();
                        """,
                        (mapping_id, source_id, cid, map_scope, entity_id, ext_code, ext_parent, ext_name, round(iou, 3)),
                    )
                    total_mapped += 1

                    # Insert v1 Approved Baseline revision ONLY if no Approved revision already exists
                    rev_id = str(uuid.uuid5(NS_BACKFILL, f"rev1:{target_level}:{entity_id}"))
                    cur.execute(
                        """
                        INSERT INTO administration.geo_boundary_revisions (
                            revision_id, batch_id, target_level, target_id, revision_no,
                            status, boundary_quality, boundary_geom, is_geometry_pruned,
                            external_code, external_name, match_method, match_confidence,
                            iou_score, sym_diff_area_km2, is_valid_geom, validation_summary,
                            reviewed_at_utc, review_note
                        )
                        SELECT
                            %s, %s, %s, %s, 1,
                            'Approved', %s, NULL, false,
                            %s, %s, 'ManualBaseline', %s,
                            %s, 0.0000, true, 'Verified v1 Approved Baseline linked without modifying live geometry.',
                            now(), 'Initial baseline linked cleanly against verified existing PostGIS geometry.'
                        WHERE NOT EXISTS (
                            SELECT 1 FROM administration.geo_boundary_revisions r
                            WHERE r.target_level = %s AND r.target_id = %s
                        );
                        """,
                        (
                            rev_id, batch_id, target_level, entity_id, quality,
                            ext_code, ext_name, round(iou, 3), round(iou, 5),
                            target_level, entity_id,
                        ),
                    )
                    total_revisions += cur.rowcount

            print(f"VERIFIED BACKFILL COMPLETE: mappings_upserted={total_mapped}, baseline_v1_revisions_inserted={total_revisions}")
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


if __name__ == "__main__":
    main()
