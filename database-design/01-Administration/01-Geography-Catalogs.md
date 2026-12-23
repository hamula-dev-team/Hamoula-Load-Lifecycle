# كتالوجات الإدارة — 1: الكتالوج الجغرافي ومزامنة الإصدارات (`administration`)

> **الحالة:** معتمد ومحدّث (`Geography v1 Upgrade` — الخريطة المعمارية الموحدة)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md)  
> **الجداول المشمولة (9 جداول):**  
> 1. جدول إصدارات مزامنة الكتالوجات (`CatalogVersions` — `administration.catalog_versions`)  
> 2. جدول دفعات الاستيراد الجغرافي (`GeoImportBatches` — `administration.geo_import_batches`)  
> 3. جدول الدول (`Countries` — `administration.countries`)  
> 4. جدول المناطق والمحافظات والمديريات ذات المستويين (`Regions` — `administration.regions`)  
> 5. جدول المدن والقرى والتجمعات السكانية (`Cities` — `administration.cities`)  
> 6. جدول الأحياء والعُزَل الفرعية (`Districts` — `administration.districts`)  
> 7. جدول المرافق اللوجستية العامة (`LogisticsHubs` — `administration.logistics_hubs`)  
> 8. جدول مقترحات المواقع المخصصة (`CustomLocationSuggestions` — `administration.custom_location_suggestions`)  
> 9. جدول مصادر منع تكرار المقترحات (`CustomLocationSuggestionSources` — `administration.custom_location_suggestion_sources`)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الجدول (`C#` / `PostgreSQL`) | الموديول المالك | نوع الجدول | الدور الوظيفي |
|---|---|---|---|
| `CatalogVersion` / `administration.catalog_versions` | `Administration` | `Sync Metadata` | سجل موحد لأرقام إصدارات الكتالوجات (شاملاً `LOGISTICS_HUBS`) لمزامنة `SQLite` في الجوال |
| `GeoImportBatch` / `administration.geo_import_batches` | `Administration` | `Governance Metadata` | توثيق مصدر وإصدار ورخصة وإسناد استيراد الحدود الإدارية (`OCHA/HDX`, `geoBoundaries`) |
| `Country` / `administration.countries` | `Administration` | `Reference Catalog` | الدول المعتمدة + تسميات المستويين الإداريين (`primary/secondary_region_label_*`) + حدود `MultiPolygon` وحوكمة التحقق |
| `Region` / `administration.regions` | `Administration` | `Reference Catalog` | النموذج الهجين ذو المستويين (`admin_level IN (1, 2)`, `parent_region_id`) + حدود `MultiPolygon` بالخادم |
| `City` / `administration.cities` | `Administration` | `Reference Catalog` | التجمعات السكانية (`City`, `TownOrVillage`) بإحداثيات إلزامية و`center_point` (`PostGIS NOT NULL`) وصف «مدينة/مديرية أخرى» |
| `District` / `administration.districts` | `Administration` | `Reference Catalog` | التقسيمات المحلية داخل المدينة (`Neighborhood`, `UzlahOrSector`) بإحداثيات اختيارية (`center_point NULL`) وصف «حي/منطقة أخرى» |
| `LogisticsHub` / `administration.logistics_hubs` | `Administration` | `Reference Catalog` | المرافق اللوجستية العامة فقط (`Port`, `BorderCrossing`, `IndustrialZone`) بإحداثيات إلزامية وربط اختياري بمدينة (`NOT is_other_option`) |
| `CustomLocationSuggestion` / `administration.custom_location_suggestions` | `Administration` | `Curation Workflow` | طابور تجميع ومراجعة مقترحات المواقع المخصصة الواردة عبر `ICustomLocationSuggestionIngestion` دون ترقية تلقائية |
| `CustomLocationSuggestionSource` / `administration.custom_location_suggestion_sources` | `Administration` | `Idempotency Ledger` | سجل منع تضاعف العداد عند إعادة المحاولة بمفتاح `(source_load_location_id, target_level)` |

---

## 2. الإضافات والحقول المعتمدة في `Geography v1`

### أ) دفعات الاستيراد (`administration.geo_import_batches`)
- `batch_id (PK)`, `source_name`, `source_version`, `license_code`, `attribution_text`, `scope_notes?`, `records_affected_count`, `imported_by_actor_id?`, `imported_at_utc`.
- يُنشأ هذا الجدول قبل `countries` و`regions` في `01-init-ph01-and-catalogs.sql` لضمان سلامة المفاتيح الأجنبية.

### ب) `countries` و`regions` (التدرج الإداري المرن والحدود والحوكمة)
- **`countries`**:
  - مسميات المستويين: `primary_region_label_ar/en NOT NULL`، و`secondary_region_label_ar/en NULL` (بشرط الاقتران `chk_countries_secondary_labels_pair`).
  - الحدود المكانية وحوكمتها: `boundary_geom geometry(MultiPolygon, 4326) NULL`، `boundary_quality CHECK IN ('None','Approximate','Exact')`، `boundary_import_batch_id FK -> geo_import_batches`، `boundary_updated_at_utc`، مع قيد الاتساق الإلزامي `chk_countries_boundary_quality_sync`.
  - حوكمة السجل: `data_source`، `verification_status IN ('Draft','NeedsReview','Verified')`، `verification_notes`.
- **`regions`**:
  - التسلسل الهرمي (بحد أقصى مستويين): `admin_level smallint DEFAULT 1`، `parent_region_id uuid NULL`، `parent_admin_level smallint NULL`.
  - القيود المركبة: `uq_regions_id_country UNIQUE (region_id, country_id)`، `uq_regions_id_country_level UNIQUE (region_id, country_id, admin_level)`، وقيد **`fk_regions_parent_same_country_l1 FOREIGN KEY (parent_region_id, country_id, parent_admin_level) REFERENCES administration.regions (region_id, country_id, admin_level)`** مع `chk_regions_level_hierarchy` لمنع الحلقات والمستوى الثالث واختلاف الدولة نهائياً.
  - الحدود والحوكمة: نفس حقول الحدود وقيد `chk_regions_boundary_quality_sync` والحوكمة (`data_source`, `verification_status`, `verification_notes`).

### ج) `cities` و`districts` و`logistics_hubs`
- **`cities`**: أُضيف `settlement_kind CHECK IN ('City','TownOrVillage')`، و`time_zone_id text NULL` (معرف IANA اختياري مُدار لا يُملأ تلقائياً)، و`center_point geography(Point,4326) NOT NULL` (يُولَّد تلقائياً عبر `trg_cities_sync_point`)، و`uq_cities_id_region UNIQUE (city_id, region_id)`، وحقول الحوكمة (`data_source`, `verification_status`, `verification_notes`).
- **`districts`**: أُضيف `local_unit_kind CHECK IN ('Neighborhood','UzlahOrSector')`، و`center_point geography(Point,4326) NULL` (يُولَّد أو يُصفّر عبر `trg_districts_sync_point`)، و`uq_districts_id_city UNIQUE (district_id, city_id)`، وحقول الحوكمة.
- **`logistics_hubs`**: `hub_id PK`، `region_id NOT NULL`، `city_id NULL` مع `fk_hubs_city_region (city_id, region_id)`، و`time_zone_id text NULL` (معرف IANA اختياري مُدار)، `hub_kind CHECK IN ('Port','BorderCrossing','IndustrialZone')`، وTrigger `trg_hubs_guard_non_other_city` يمنع الربط بصف `is_other_option = true`، و`center_point geography(Point,4326) NOT NULL` (`trg_hubs_sync_point`)، و`geofence_radius_km DEFAULT 5.00`، وحقول الحوكمة.

### د) `custom_location_suggestions` و`custom_location_suggestion_sources`
- يجمع المقترحات لـ `target_level IN ('City','District','LogisticsHub')`، بقيود `fk_cls_region_country` و`fk_cls_city_region` و`chk_cls_parent_by_level`، وتصفير `sample_point` عند `coord_bucket = 'NONE'` عبر `trg_cls_sync_point`.
- منع التكرار: `uq_cls_none_dedup` لحالة `NONE`، و`pk_cls_sources (source_load_location_id, target_level)` في جدول المصادر، و3 أعمدة حصرية للحل (`resolved_city_id`, `resolved_district_id`, `resolved_hub_id`) محكومة بـ `chk_cls_resolved_exclusive`.

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **التدرج الهرمي (`Hierarchy FKs` — كلها `ON DELETE RESTRICT`):**
  `countries (1) ──▶ regions (N) ──▶ cities (N) ──▶ districts (N)`.
* **تفرد خيار «أخرى» (`Partial Unique Indexes`):**
  * `uq_cities_other_per_region`: `UNIQUE (region_id) WHERE is_other_option = true` (صف واحد فقط لكل محافظة).
  * `uq_districts_other_per_city`: `UNIQUE (city_id) WHERE is_other_option = true` (صف واحد فقط لكل مدينة).
* **قيود `CHECK`:**
  * منع الفراغ في الأسماء (`btrim(name_ar) <> ''` و`btrim(name_en) <> ''`).
  * نطاقات الإحداثيات (`-90..90` و`-180..180`) وإيجابية `geofence_radius_km > 0` وتزاوج `(center_latitude, center_longitude)` في `districts`.
  * صيغ أكواد الدول (`iso_alpha2 ~ '^[A-Z]{2}$'`, `iso_alpha3 ~ '^[A-Z]{3}$'`).

---

## 4. العلاقات وحدود الـ `Aggregate`

* جميع الجداول الخمسة مملوكة لـ `Administration` وتمثل **جداول مرجعية مستقلة** تُدار من لوحة التحكم (`AdminWeb`)، وتُربط بها جداول `TransportRequests` عبر `Cross-Schema FK` بموجب `ADR-DB-001` مع `ON DELETE RESTRICT`.

---

## 5. الفهارس (`Indexes`)

| اسم الفهرس | الجدول والأعمدة | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `ix_regions_country_active` | `regions (country_id, is_active, sort_order)` | `Composite B-Tree` | قائمة المحافظات النشطة لدولة معينة |
| `ix_cities_region_active` | `cities (region_id, is_active, sort_order)` | `Composite B-Tree` | قائمة المدن النشطة لمحافظة معينة |
| `uq_cities_other_per_region` | `cities (region_id) WHERE is_other_option = true` | `Partial UNIQUE` | ضمان صف «مدينة أخرى» واحد لكل محافظة |
| `ix_cities_search_trgm` | `cities USING GIN (normalized_search_text gin_trgm_ops)` | `GIN (pg_trgm)` | البحث الفوري بالكتابة فور كتابة أول حرفين |
| `ix_districts_city_active` | `districts (city_id, is_active, sort_order)` | `Composite B-Tree` | قائمة المديريات/الأحياء النشطة داخل المدينة |
| `uq_districts_other_per_city` | `districts (city_id) WHERE is_other_option = true` | `Partial UNIQUE` | ضمان صف «حي آخر» واحد لكل مدينة |
| `ix_districts_search_trgm` | `districts USING GIN (normalized_search_text gin_trgm_ops)` | `GIN (pg_trgm)` | البحث الفوري داخل الأحياء والمديريات |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| حماية السلامة المرجعية ومنع تكرار صف `IsOtherOption` وتسريع البحث النصي | **PostgreSQL (`FK RESTRICT`, `Partial UNIQUE`, `GIN pg_trgm`)** | ضمان اتساق الشجرة الجغرافية حتى مع التعديلات المتزامنة في الإدارة. |
| زيادة `catalog_versions.current_version` عند تعديل أي كتالوج | **.NET / EF Core (`Administration Command Handlers`)** | كل أمر إضافة/تعديل/تفعيل من `AdminWeb` يرفع `CurrentVersion + 1` في نفس الـ Transaction. |
| تطبيع النص العربي (`NormalizedSearchText`) ومزامنة `SQLite` على الجوال | **.NET / Mobile App** | الباك اند يولّد `NormalizedSearchText` عند الحفظ، والجوال يفحص `GET /catalogs/versions` ويُحدّث `SQLite` فقط للكتالوجات المتغيرة. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

> **الرموز:** `R` قراءة (عبر API أو مزامنة `SQLite`) • `W` إدارة وإنشاء وتعديل • `—` غير متاح.

| المرحلة / الاستخدام | `Shipper App` | `Shipper Web` | `Partner Web` | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|
| **إدارة الكتالوج وترويج المناطق المخصصة** | `—` | `—` | `—` | `—` | `R/W` (إضافة/تعديل/تعطيل دون حذف) |
| **مزامنة القوائم المحلية (`CatalogVersions`)** | `R` (`SQLite`) | `R` (Cache/API) | `R` (Cache/API) | `R` (`SQLite`) | `R` |
| **PH01: اختيار موقع التحميل والتفريغ** | `R` | `R` | `R` | `—` | `R` |
| **PH03–PH08: عرض المدينة والفلترة في السوق** | `R` | `R` | `R` | `R` (المدينة والمنطقة فقط قبل الضمان) | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

> **المرجع الفيزيائي المعتمد والحي:** التجميع الكامل والمحدّث لجدولَي `geo_import_batches` و`countries` و`regions` و`cities` و`districts` و`logistics_hubs` و`custom_location_suggestions` و`custom_location_suggestion_sources` (شاملاً الـ Triggers وقيود الشجرة والحدود والفهارس المكانية) محفوظ في السكريبت الموحّد: [`database-design/sql/01-init-ph01-and-catalogs.sql`](../sql/01-init-ph01-and-catalogs.sql) وبيانات البداية في [`database-design/sql/02-seed-catalogs-baseline.sql`](../sql/02-seed-catalogs-baseline.sql).

> أضاف ترحيل `09-migrate-geography-time-zones.sql` العمودين الاختياريين. لا تُملأ المناطق الزمنية تاريخياً تلقائياً؛ تُدار يدوياً في `AdminWeb` وتُستخدم فقط عندما تكون قيمة IANA صالحة.

```sql
-- انظر التنفيذ الموحّد الكامل والمحدّث في: database-design/sql/01-init-ph01-and-catalogs.sql
```
