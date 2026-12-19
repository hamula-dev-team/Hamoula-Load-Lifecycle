# المرحلة الثانية: التصميم المعماري المنقح لمنظومة المصادر الجغرافية والحدود — منصة حمولة (`Hamoola`)

> **نوع الوثيقة:** تصميم معماري منقح للمراجعة والاعتماد (`PHASE 2 REFINED ARCHITECTURE — DESIGN ONLY`)  
> **المرجع الأساسي:** [06-Geographic-Sources-and-Boundary-Fetching-Architecture.md](./06-Geographic-Sources-and-Boundary-Fetching-Architecture.md) و[01-Geography-Catalogs.md](./01-Geography-Catalogs.md)  
> **المبدأ الحاكم:** **قابلية التوسع دون تعقيد زائد (`Scalable but Simple`)**  
> **تاريخ الوثيقة والتحقق:** `2026-12-18`  
> **حالة التنفيذ:** **لم يُنفذ أي تعديل في الكود أو قاعدة البيانات أو SQL أو الحزم أو Git**

> [!NOTE]
> **التمييز المعرفي في هذه الوثيقة:**
> - `[حقيقة مثبتة | Verified]`: تم التحقق منها من كود المشروع، قاعدة `hamoola_db_test`، أو الفحص الحي للمصادر (`2026-12-18`).
> - `[قرار معتمد | Approved]`: مثبت في توجيهات المرحلة الثانية (`أولاً`).
> - `[استنتاج | Inferred]`: نتيجة هندسية أو قانونية مبنية مباشرة على الحقائق المثبتة.
> - `[مقترح للتنقيح | Proposal]`: تصميم منقح معروض للاعتماد قبل الانتقال للتنفيذ.
> - `[غير محسوم | Open]`: قرار تقني/قانوني ينتظر موافقة مالك المشروع.

---

## 1. الملخص التنفيذي (`Executive Summary`)

استندت الدراسة الأولية (`06-Geographic-Sources...`) إلى **6 جداول جديدة مقترحة** بجانب `geo_import_batches` القائم. وبإخضاعها لتدقيق المرحلة الثانية تحت مبدأ **«قابلية التوسع دون تعقيد زائد»** وإلزاميات القسم الرابع (`§رابعاً`)، يقدّم هذا التنقيح بنية أبسط وأمتن من خلال:
1. **تقليص الجداول الجديدة من 6 إلى 4 كيانات ضرورية فقط + إعادة استثمار `geo_import_batches`:** إلغاء كلٍّ من `geo_fetch_runs` و`geo_boundary_draft_batches` بدمجهما داخل `administration.geo_import_batches` القائم، ودمج `geo_boundary_draft_items` داخل `administration.geo_boundary_revisions`، ما يحفظ جميع القدرات (سجل مصادر متعدد الدول والمستويات، ربط `P-Codes`، مسودات، مقارنة مكانية، اعتماد يدوي، واستعادة الإصدارات) بأقل عدد جداول بلا تكرار.
2. **منع تكرار تخزين الهندسة الفعلية دون فقدان الاستعادة:** استخدام نمط **التبديل الصفري التكرار (`Zero-Duplicate Live-Cache Swap`)** بحيث تبقى الهندسة المعتمدة الحية في `countries.boundary_geom` و`regions.boundary_geom` فقط (دون كسر أي استعلام حالي في `PostGIS`)، بينما تحتفظ `geo_boundary_revisions` بهندسة **المسودات (`Draft`)** و**الإصدارات السابقة (`Superseded`)** فقط دون نسخ مكرر للنسخة النشطة!
3. **تصحيح فجوة التواريخ وربط `P-Codes` وتجارة `ODbL`:** فصل تاريخ تحديث حزمة المصدر (`2026-12-08` في HDX) عن تاريخ تعديل الهندسة الفعلي (`2023-10-09`)، وتأسيس جسر موثوق لربط المعرفات الخارجية (`P-Codes` / `shapeISO`) بعيداً عن الافتراض الهش لـ `UUIDv5`، مع توضيح الحدود التقنية والقانونية لسياسة `ODbL` التي تستدعي مراجعة قانونية.

---

## 2. القرارات المعتمدة الملتزَم بها (`Approved Baseline`)

1. `[قرار معتمد | Approved]` **مصادر حدود اليمن:**
   - **`OCHA / HDX COD-AB (cod-ab-yem)`**: المصدر الأساسي المفضل لحدود اليمن `ADM0 / ADM1 / ADM2`.
   - **`geoBoundaries`**: مصدر ثانوي للمقارنة والتحقق.
   - **`OSM / HOTOSM`**: مرجع استكشافي ومقارن فقط، ولا يدخل مباشرة في الدليل الجغرافي المعتمد (الخيار `ODbL - Option A`)؛ وعند الحاجة لبيانات مثل المنافذ البرية يجب التحقق الإداري المستقل وتوثيق المصدر والترخيص.
   - **`ADM3` (العُزل):** غير متوفرة بشكل مكتمل رسمياً (`cod-ab-yem` حذفها لعدم الاكتمال)، فلا يُفترض توفر مضلعاتها في الإصدار الأول.
2. `[قرار معتمد | Approved]` **فصل التواريخ:** إلزامية التمييز الصريح بين **تاريخ تحديث الحزمة في المنصة (`package_modified_at`)**، **التاريخ الفعلي لتعديل/إنشاء الحدود الهندسية (`geometry_as_of_date`)**، و**تاريخ الجلب إلى حمولة (`imported_at_utc`)**.
3. `[قرار معتمد | Approved]` **قاعدة الجلب والاعتماد:** جلب الحدود لا يعني اعتمادها أبداً، والرفع اليدوي للملفات خارج نطاق المرحلة الحالية (`§سادساً` — يظل محتملاً مستقبلاً فقط).

---

## 3. الوضع الحالي ونقاط التدقيق الإلزامية (`Verified State & Mandatory Audit`)

### 3.1 التدقيق 1: عدد السجلات مقابل عدد المضلعات والتواريخ الفعلية
`[حقيقة مثبتة | Verified]` من استعلام `hamoola_db_test` وملف [import_geo_boundaries.py](file:///D:/HamoolaProject/Hamoula-Load-Lifecycle/database-design/sql/import_geo_boundaries.py#L144-L188) ومنشور HDX (`2026-12-18`):

| الدولة | مستوى `ADM0` (`countries`) | مستوى `L1` (`regions`) | مستوى `L2` (`regions`) | مجموع السجلات ذات المضلعات | مصدر البذر الفعلي والتاريخ الموثق مقابل التاريخ الهندسي |
|---|---|---|---|---|---|
| **اليمن (`YE`)** | `1` دولة (`1` مضلع) | `22` محافظة (`22` مضلعاً) | `335` مديرية (`335` مضلعاً) | **`358`** | `OCHA COD-AB`: تحديث حزمة HDX **`2026-12-08`**، مراجعة الدقة `2026-09-30`، **التعديل الهندسي الفعلي من المصدر: `2023-10-09`** (`valid_for: 2019-11-22`). |
| **السعودية (`SA`)** | `1` دولة (`1` مضلع) | `13` منطقة (`13` مضلعاً) | **`0`** (`لا توجد صفوف L2 في DB`) | **`14`** | `geoBoundaries gbOpen`: التمثيل المعلن **`2017`**، رخصة **`ODbL 1.0`** *(ملاحظة تدقيق قانوني لاحقاً)*. |
| **الإمارات (`AE`)** | `1` دولة (`1` مضلع) | `7` إمارات (`7` مضلعات) | **`0`** (`لا توجد صفوف L2`) | **`8`** | `geoBoundaries gbOpen`: التمثيل المعلن **`1995/2017`**، رخصة `Public Domain / ODbL 1.0`. |
| **الإجمالي في `hamoola_db_test`** | **`3`** | **`42`** | **`335`** | **`380` مضلعاً** | مطابقة `358 + 14 + 8 = 380` في `geo_import_batches` (كلها `Verified` و`Exact` و`0` أخطاء `ST_IsValid`). |

### 3.2 التدقيق 2: إمكانية استعادة وربط `P-Codes` و`shapeISO`
`[حقيقة مثبتة | Verified]` لا يجوز افتراض تطابق `region_id` مع أي كود خارجي للأسباب المثبتة في [import_geo_boundaries.py](file:///D:/HamoolaProject/Hamoula-Load-Lifecycle/database-design/sql/import_geo_boundaries.py#L18-L23):
- 4 محافظات يمنية (`أمانة العاصمة`, `عدن`, `حضرموت`, `تعز`) تحمل معرفات بذرية يدوية (`20000000-...-0001`..`0004`) غير مشتقة من `YEM.003/014/009/005`.
- بقية السجلات الـ 373 استُخدم لها `uuid.uuid5(NS_GEO, ...)`، **أما أي سجل يُنشأ لاحقاً عبر `AdminWeb` فيستخدم `Guid.CreateVersion7()` العشوائي الترتيب**.
- **آلية الاستعادة الآمنة لـ 380 سجل حالي (مرة واحدة عند الترحيل):** يمكن استعادة الربط الدقيق 100% إلى `geo_source_entity_mappings` دون تخمين عبر 3 خطوات حتمية: (1) جدول التعيين الصريح للمحافظات الـ 4 الموروثة، (2) مطابقة `uuid5(NS_GEO, ...)` للـ 373 كياناً، (3) التحقق التأكيدي المزدوج بتطابق الهندسة (`ST_Equals` / `IoU >= 0.99`) مع الأسماء العربية والإنجليزية المخزنة.

### 3.3 التدقيق 3 و7: تقليص الجداول ومنع التكرار الوظيفي
`[استنتاج | Inferred]`
- في الدراسة السابقة طُرِحت 6 جداول جديدة، مع وجود جدول `geo_import_batches` فعلياً:
  - **`geo_fetch_runs` + `geo_boundary_draft_batches` + `geo_import_batches`**: تؤدي **الوظيفة نفسها** (تسجيل هوية دفعة الجلب، مصدرها، تاريخها، حالتها، والمشرف المسؤول). دمجها في تطوير منضبط لجدول **`administration.geo_import_batches`** القائم يزيل جدولين كاملين ويحفظ توافق `boundary_import_batch_id`.
  - **`geo_boundary_draft_items` + `geo_boundary_revisions`**: دمجها في جدول واحد هو **`administration.geo_boundary_revisions`** (بحالات `Draft | Approved | Superseded | Rejected`) يزيل جدولاً ثالثاً ويسمح بترقية نفس الصف من مسودة إلى إصدار معتمد دون نقل بيانات بين جدولين.

### 3.4 التدقيق 6: الأثر على عقود `PH01–PH09` الحالية
`[حقيقة مثبتة | Verified]` بمراجعة `IGeographyReferenceReader`، `LoadLocationResolver`، `MarketplacePublishingCoordinator`، `PostGisMarketplaceSearchQuery`، و`PublicGeographySyncService`:
- لا يقرأ أي موديول خارج `Administration` (`TransportRequests`, `Marketplace`, `Finance`, `ShipperApp`) جدول `geo_import_batches` ولا حقل `boundary_geom`؛ بل تستهلك فقط `PublicGeographySyncService` (التي تستبعد `boundary_geom`) و`PostGisSpatialValidationQuery` (التي تقرأ `countries.boundary_geom` و`regions.boundary_geom` الحيين).
- **أثر التصميم المنقح على `PH01–PH09`:** **صفري (`Zero Breaking Changes`)** — بل يرفع موثوقية `PostGisSpatialValidationQuery` لأن المسودات غير المعتمدة لن تدخل `countries/regions.boundary_geom` أصلاً!

---

## 4. النموذج النهائي المقترح للجداول والعلاقات (`Minimal Scalable Schema`)

بدلاً من 6 جداول جديدة، يتكوّن التصميم المنقح من **جدول واحد مطوّر (`geo_import_batches`) + 4 جداول جديدة فقط** داخل `administration` (تصميم مفاهيمي غير منفذ):

| الكيان (`administration.*`) | الحالة | المسؤولية الوحيدة (`Single Responsibility`) | الأعمدة والمفاتيح والقيود الأساسية |
|---|---|---|---|
| **1. `geo_sources`** | جديد | سجل المصادر الجغرافية الرسمية/المفتوحة وبياناتها الوصفية ورخصتها الافتراضية. | `source_id (uuid PK)`, `source_code (text UNIQUE)`, `name_ar/en`, `producer_name`, `official_url`, `adapter_key` (`OCHA_HDX_CKAN`, `GEOBOUNDARIES_V6`, `OSM_READONLY_COMPARE`, ...), `data_category` (`Boundaries`, `Places`, `Hubs`), `default_license_code`, `allows_commercial_use`, `has_share_alike`, `attribution_template`, `is_active`. |
| **2. `geo_source_coverage_rules`** | جديد | مصفوفة القواعد المرنة: أي مصدر يخدم أي دولة وأي مستوى إداري (يدعم `1..N` مستوى مستقبلاً دون تقييد). | `rule_id (uuid PK)`, `source_id (FK)`, `country_id (FK -> countries)` أو `country_iso3`, `external_level_code` (`ADM0`, `ADM1`, `ADM2`, `ADM3`, ...), `external_level_rank` (`smallint`), `target_scope` (`Country`, `Region_L1`, `Region_L2`, `District`, `LogisticsHub`), `dataset_ref` (`cod-ab-yem` أو `gbOpen/YEM/ADM1`), `preference_role` (`Primary`, `SecondaryCompare`, `Fallback`, `Blocked`), `license_override`, `has_share_alike_override`, `allows_commercial_override`.<br>**قيد فريد:** `UNIQUE (country_id, target_scope) WHERE preference_role = 'Primary'` (مصدر أساسي واحد فقط لكل مستوى في كل دولة). |
| **3. `geo_source_entity_mappings`** | جديد | ربط المعرفات الخارجية (`P-Codes`, `shapeISO`, `shapeID`, `OSM ID`, `UN/LOCODE`) بكيان حمولة الداخلي مع إمكانية تعدد المصادر لنفس الكيان. | `mapping_id (uuid PK)`, `source_id (FK)`, `target_scope` (`Country`, `Region`, `City`, `LogisticsHub`), `target_entity_id (uuid)`, `external_code` (`text`), `external_name`, `confidence` (`numeric(4,3)`), `is_verified`.<br>**قيود وفهارس:** `UNIQUE (source_id, target_scope, external_code)` + فهرس بحث `(target_scope, target_entity_id)`. |
| **4. `geo_import_batches`** | **موجود ومطوّر** | توحيد «دفعة الجلب» و«مسودة الجلب» و«اعتماد الإسناد» في سجل واحد بدون `geo_fetch_runs` أو `draft_batches`. | يُبقى على أعمدته الـ 9 الحالية، ويُضاف: `source_id (FK NULL لقديمه)`, `coverage_rule_id (FK NULL)`, `country_id (FK NULL)`, `target_scope`, `status` (`Fetching`, `ValidationFailed`, `ReadyForReview`, `Approved`, `PartiallyApproved`, `Rejected`), **`package_modified_at_utc`**, **`geometry_as_of_date`** (`date`), `approved_by_actor_id`, `approved_at_utc`, `rejection_reason`. |
| **5. `geo_boundary_revisions`** | جديد | احتواء مسودات المضلعات ومقاييس المقارنة، ثم تتبع الإصدارات التاريخية (`Approved` / `Superseded`) للاستعادة بلا تكرار. | `revision_id (uuid PK)`, `batch_id (FK -> geo_import_batches)`, `target_level` (`Country | Region`), `target_id (uuid)`, `revision_no (int)`, `status` (`Draft | Rejected | Approved | Superseded`), `boundary_quality` (`Approximate | Exact`), **`boundary_geom` (`geometry(MultiPolygon,4326) NULL`)**, `external_code`, `comparison_metrics_json` (`IoU`, `sym_diff_area_km2`, `hausdorff_m`, `impacted_entities`), `is_valid_geom (bool)`, `validation_summary`, `restored_from_revision_id (FK NULL)`, `reviewed_by_actor_id`, `reviewed_at_utc`, `review_note`.<br>**قيود:** `UNIQUE (target_level, target_id) WHERE status = 'Approved'`، وقيد `CHECK`: `Draft` و`Superseded` تملكان `boundary_geom NOT NULL` (انظر §4.1 حول عدم تكرار الهندسة). |

### 4.1 حل مسألة عدم تكرار تخزين الهندسة (`Audit Point 5`)
`[مقترح للتنقيح | Proposal]` لتجنب تخزين مضلعات `Yemen` الثقيلة مرتين بلا داعٍ عند تفعيلها:
- **الحالة `Draft`:** `geo_boundary_revisions.boundary_geom` يحمل الهندسة الجديدة المجلوبة؛ بينما `countries`/`regions.boundary_geom` يحتفظ بحدود الإنتاج السابقة دون أي مساس.
- **لحظة `Approve` (معاملة SQL ذرية):**
  1. يتم أرشفة الإصدار `Approved` السابق إلى `Superseded` بنقل مضلع الإنتاج الحالي من `countries/regions.boundary_geom` إلى عمود `boundary_geom` في سجل الـ `Superseded` القديم (للحفاظ على إمكانية استعادته).
  2. يتم كتابة مضلع المسودة إلى `countries/regions.boundary_geom` وتُحدّث `boundary_import_batch_id` و`boundary_quality`.
  3. تتحول المسودة إلى `status = 'Approved'` **مع تصفير `boundary_geom = NULL` داخل `geo_boundary_revisions`** (لأن نسختها النشطة موجودة فعلاً في `countries/regions.boundary_geom`!).
- **لحظة `Rejected` / `Discard`:** تُحفظ النتيجة ومقاييس الرفض، ويمكن جدولة تصفير `boundary_geom` للمسودات المرفوضة بعد مهلة مراجعة (مثلاً 30 يوماً) لتحرير المساحة.
- **لحظة `Rollback` (الاستعادة):** ينتقل المضلع الحالي من `countries/regions.boundary_geom` إلى `Superseded`، ويُنسخ مضلع الإصدار المختار من `Superseded.boundary_geom` عائداً إلى `countries/regions.boundary_geom`، مع إدراج سجل `Approved` جديد يشير إلى `restored_from_revision_id` لضمان سجل مراجعة غير هدّام.
- **المكسب:** **نسخة واحدة نشطة فقط على القرص** (`1x` في `countries/regions`) + **حفظ مضمون 100% للنسخ التاريخية** في `Superseded` للاستعادة الفورية!

---

## 5. مخطط العلاقات المحدّث (`Refined ERD`)

```mermaid
erDiagram
    GEO_SOURCES ||--o{ GEO_SOURCE_COVERAGE_RULES : "defines coverage"
    GEO_SOURCES ||--o{ GEO_SOURCE_ENTITY_MAPPINGS : "maps external codes"
    GEO_SOURCES ||--o{ GEO_IMPORT_BATCHES : "tracks provenance"
    COUNTRIES ||--o{ GEO_SOURCE_COVERAGE_RULES : "configures levels"
    GEO_SOURCE_COVERAGE_RULES ||--o{ GEO_IMPORT_BATCHES : "triggers fetch"
    GEO_IMPORT_BATCHES ||--o{ GEO_BOUNDARY_REVISIONS : "contains drafts and versions"
    GEO_IMPORT_BATCHES ||--o{ COUNTRIES : "active boundary batch"
    GEO_IMPORT_BATCHES ||--o{ REGIONS : "active boundary batch"
    COUNTRIES ||--o{ REGIONS : "contains L1 and L2"
    GEO_BOUNDARY_REVISIONS ||--o| GEO_BOUNDARY_REVISIONS : "restored from"
```

---

## 6. دورة جلب الحدود ومقارنتها واعتمادها (`Fetch -> Diff -> Review -> Approve -> Version`)

```mermaid
flowchart TD
    S1["1. اختيار الدولة والمستوى الإداري والمصدر المسموح تجارياً من geo_source_coverage_rules"] --> S2["2. الخادم (Backend Adapter) يجلب من API المصدر (HDX CKAN / geoBoundaries v6)"]
    S2 -- "رخصة محظورة أو فشل API" --> F1["تسجيل geo_import_batches بحالة ValidationFailed"]
    S2 -- "نجح السحب" --> S3["3. حفظ الدفعة (ReadyForReview) ونسخ المضلعات كـ Draft داخل geo_boundary_revisions"]
    S3 --> S4["4. PostGIS Validate: فحص ST_IsValid + ST_MakeValid + ST_CollectionExtract(3) + التحقق من عدم الفراغ"]
    S4 --> S5["5. Entity Match: مطابقة P-Code/shapeISO ثم التطابق المطبّع (pg_trgm) ثم التداخل الهندسي داخل الأب"]
    S5 --> S6["6. Compare: حساب IoU وST_SymDifference (km²) وHausdorff وفجوات وتداخل الأخوة وأثر المدن/المرافق"]
    S6 --> S7["7. عرض الخريطة في AdminWeb: الحالي مقابل المسودة + مناطق الإضافة/الاقتطاع + مقارنة بمصدر ثانوي (geoBoundaries/OSM)"]
    S7 --> S8{"8. قرار المشرف الصريح"}
    S8 -- "رفض" --> R1["تحديث الحالة إلى Rejected مع سبب الرفض وترك الإنتاج بلا مساس"]
    S8 -- "اعتماد يدوي" --> S9["9-10. معاملة SQL ذرية (Transaction + rowVersion): أرشفة الحي إلى Superseded + تفعيل الجديد في countries/regions + AuditLog"]
```

### ملاحظات المقارنة مع المصادر الثانوية (`geoBoundaries` / `OSM`):
- لا يُنصح بحفظ مضلعات **المقارنة الثانوية** تلقائياً؛ يمكن جلبها عابراً في مسودة مؤقتة `ComparisonOnly` (أو مقارنة `geo_boundary_revisions` في دفتين) لإظهار الفارق البصري والعددي (`مثلاً: التطابق بين OCHA وgeoBoundaries لمحافظة عدن 91.2%، فارق مساحة 14 كم² في الحزام الساحلي`).
- **الأتمتة vs التدخل البشري:** يؤتمت النظام التحقق الهندسي، والمطابقة، وحساب مقاييس `IoU` و`SymDifference`، وإبراز المدن/المرافق التي ستخرج عن حدودها، والكشف عن المحافظات المفقودة؛ ويبقى **تحديد الفائز عند التنازع، وربط الكيانات حديثة الانقسام، والاعتماد النهائي، والـ Rollback** قراراً بشرياً مقيداً بصلاحية المشرف.

---

## 7. سياسة المصادر والتراخيص (`ODbL` والمراجعة القانونية — التدقيق #4)

### 7.1 مصفوفة القواعد والالتزامات التعاقدية
| الفئة في `geo_sources` | مثال فعلي مفحوص | التجاري (`allows_commercial_use`) | `has_share_alike` | السلوك المسموح به في النظام |
|---|---|---|---|---|
| **مفتوحة تجارياً بلا Share-Alike** | `OCHA COD-AB` (`CC BY 3.0 IGO`)، `GeoNames` (`CC BY 4.0`)، `Natural Earth` (`PD`)، `Overture Places` (`CDLA 2.0`) | `true` | `false` | مسموح اعتمادها كمصدر أساسي (`Primary`) وحفظها في المرجع الحي والمزامنة مع تضمين الإسناد المطلوب في صفحة المصادر والتطبيقات. |
| **مشاركة بالمثل (`ODbL 1.0`)** | `OSM / Geofabrik`، `HOTOSM`، `geoBoundaries YEM ADM0/1`، `Overture divisions` | `true` | `true` | في السياسة المعتمدة (**الخيار A**): يُمنع تعيينها كمصدر أساسي (`Primary`)؛ تُستخدم في **`SecondaryCompare`** للمعاينة والمقارنة فقط، ولا تُحفظ بياناتها آلياً في الجداول المرجعية الحية. |
| **غير تجارية / مقيدة** | `GADM v4.1` | `false` | N/A | **محظورة برمجياً (`Blocked`)**؛ يرفض النظام إنشاء أي قاعدة تغطية أو مسودة منها. |

### 7.2 توضيح حاسم حول الحدود التقنية والقانونية لـ `ODbL` (`§أولاً 2` و`§رابعاً 4`)
`[استنتاج قانوني/تقني | Inferred — يستدعي مراجعة مستشار قانوني مختص قبل التوسع التجاري]`  
- **مجرد فصل جداول مسودات المقارنة عن جداول الإنتاج تقنياً في قاعدة البيانات لا يغني عن الانضباط السلوكي والقانوني:**
  1. **متى تكون آمنًا غالباً؟** عند استخدام `OSM` في شاشة **مقارنة بصرية عابرة** لاكتشاف وجود خلل في بيانات `OCHA` (مثلاً اكتشاف منطقة ساحلية)، ثم تعديل/توثيق بياناتك عبر مصدر مرخص غير `ODbL` أو تحقق ميداني مستقل تماماً دون نسخ هندسة `OSM`.
  2. **متى تحتاج مراجعة قانونية ملزمة (`Triggers Legal Review`)؟**
     - **حالة 1 (نسخ هندسة أو إحداثيات مباشرة من طبقة `ODbL`):** إذا نقل المشرف مضلعاً أو إحداثيات منفذ بري من خريطة/طبقة `OSM` مباشرة أو استخدم «اعتماد مسودة `geoBoundaries` لدولة مثل **السعودية**» (التي تبين في `import_geo_boundaries.py` وفي API أنها تحت `ODbL 1.0`!)، فإن دمجها داخل جدول `countries`/`regions`/`logistics_hubs` الذي يُستهلك في الأسواق أو عبر `/api/v1/public/catalogs/geography/sync` قد يُخضع قاعدة البيانات المشتقة لالتزام `ODbL Share-Alike`.
     - **حالة 2 (الدول المستقبلية بلا بديل غير `ODbL`):** ستحتاج المنصة وقتها لقرار قانوني إما بتأمين مصدر حكومي/تجاري مرخص للسعودية والخليج، أو تفعيل طبقة معزولة قانونياً بموجب شروط `Produced Work vs Collective Database` في رخصة `ODbL §4.4–4.6`.
     - **الإجراء الفوري المطلوب لبيانات `SA` و`AE` الحالية:** الإشارة إلى أن البذر الحالي للسعودية (14 مضلعاً من `geoBoundaries 2017`) موثق في `geo_import_batches` برخصة `ODbL 1.0`؛ لذا يلزم إدراجه في جدول المراجعة القانونية والبحث عن بديل `CC BY-IGO` (إن توفر في HDX `cod-ab-sau`) أو ترخيص وطني سعودي.

---

## 8. عقود Backend المقترحة (`Minimal Backend Architecture & APIs`)

لا نحتاج لاستيراد أنماط معقدة (`MediatR`, `EventBus` إضافي، أو `Microservices`). يكتفي التصميم المنقح بـ **Adapter Pattern بسيط لكل مزود خارجي (`IGeoSourceAdapter`: `OchaHdxAdapter`, `GeoBoundariesAdapter`)** + **خدمتين متماسكتين داخل `Hamoola.Modules.Administration` (`<= 200` سطر لكل منهما)**:
1. `BoundaryIngestionService`: تنفذ سحب الحزمة من API المزود، إنشاء صف `geo_import_batches` + مسودات `geo_boundary_revisions`، وتشغيل `PostGisBoundaryComparisonQuery`.
2. `BoundaryGovernanceService`: تدير عرض المسودات/الفروقات، التحقق من الرخصة، الاعتماد اليدوي الذري (`Transaction + rowVersion`)، الترفيع، والرجوع لإصدار سابق، والتعديل البسيط لسجل المصادر.

*(ومع إيقاف الجلب من المتصفح في `boundaryLookupService.ts` تماماً، لأن الخادم يمنع تعرض المتصفح لمشاكل CORS وانقطاع ملفات 3–4 MB ويتيح حساب الفروقات في `PostGIS` قبل العرض).*

### نقاط النهاية الضرورية فقط (`/api/v1/admin/catalogs/geography/...` — محمية بـ `SuperAdmin` / `Admin` + `AdminAuditLog`):
| الطريقة والمسار | المسؤولية |
|---|---|
| `GET /sources` & `PUT /sources/{sourceId}/rules/{ruleId}` | عرض سجل المصادر وقواعد التغطية لكل دولة ومستوى (مع فرض قيود `allows_commercial_use` و`has_share_alike`). |
| `POST /boundaries/fetch-draft` | تشغيل جلب من الخلفية (`countryId`, `targetScope`, `sourceId`, optional `compareSourceId`) -> يعيد `batchId` في حالة `ReadyForReview`. |
| `GET /boundaries/drafts/{batchId}` | يعيد ملخص الدفعة، تواريخ المصدر (`packageModified` vs `geometryAsOf`)، قائمة العناصر المفحوصة ومقاييس الفروقات (`IoU`, `diffKm2`, أثر المدن)، + GeoJSON مبسّط للمعاينة فقط. |
| `POST /boundaries/drafts/{batchId}/approve` | اعتماد يدوي صريح (لكل الدفعة أو لوحدات محددة، مع `reason` و`rowVersion`) -> ترقية ذرية إلى `countries/regions.boundary_geom` وأرشفة القديم إلى `Superseded`. |
| `POST /boundaries/drafts/{batchId}/reject` | رفض المسودة وتوثيق السبب دون لمس الإنتاج. |
| `GET /boundaries/{targetLevel}/{targetId}/revisions` | عرض سجل الإصدارات التاريخية (`Approved` + `Superseded` + بيانات المصدر والمشرف المعتمد). |
| `POST /boundaries/{targetLevel}/{targetId}/revisions/{revisionId}/restore` | استعادة إصدار سابق (`Rollback`) عبر نفس آلية التبديل الذرية مع تسجيل سبب التراجع. |

---

## 9. تصور الإدارة في `AdminWeb` (مركز الخرائط والحدود)

يبقى **الدليل الجغرافي** مصدر الحقيقة الوحيد لإضافة/تعديل/تعطيل الكيانات (دون جلب أو اعتماد حدود تلقائياً عند إنشاء الدولة أو المنطقة)، بينما يصبح **مركز الخرائط والحدود** (`/catalogs/geography/maps-center`) مساحة عمل مكانية متخصصة تضم:
1. **محدد السياق العلوي:** اختيار **الدولة** ← اختيار **المستوى الإداري** بالتسمية المحلية الديناميكية (لليمن: `الدولة` / `المحافظة` / `المديرية`) ← اختيار **المصدر** (مع إظهار شارة الرخصة وآخر تاريخ هندسي مسجل).
2. **شريط تشغيل الجلب وطابور المسودات:** زر **«جلب مسودة الحدود للمراجعة»** (وإمكانية طلب مقارنة مع المصدر الثانوي `geoBoundaries` أو `OSM` كمرجع بصري) وقائمة المسودات المعلقة (`ReadyForReview`).
3. **منطقة المراجعة البصرية المتكاملة (خريطة `MapLibre GL` + بطاقة التحليل):**
   - الخريطة تعرض 3 طبقات قابلة للتبديل: **الحدود المعتمدة حالياً** + **المسودة الجديدة** + **خريطة الفروقات (زيادة/نقصان)**.
   - البطاقة تعرض بلغة المشرف الإداري البسيطة (خالية من `MultiPolygon` أو `SRID`): نسبة التطابق (`مثلاً 97.8%`)، فارق المساحة بالكيلومتر المربع، الوحدات غير المطابقة أو الجديدة، وأثر التغيير على المدن والمرافق الحالية (`0 مدن خرجت عن حدودها`)، بالإضافة إلى **المصدر + الرخصة + تاريخ الهندسة الفعلي**.
   - أزرار القرار: **«اعتماد الحدود»** (مع نافذة تأكيد)، **«رفض المسودة»**، أو الانتقال لتبويب **«سجل الإصدارات والاستعادة»** لاستعراض أي نسخة سابقة ومعاينتها على الخريطة قبل استعادتها.

---

## 10. خطة التنفيذ المرحلية (`Phased Implementation Plan — Non-Executed`)

| المرحلة | النطاق والتغييرات المزمعة | الاعتماديات والمتطلبات السابقة | الملفات/الوحدات المتأثرة |
|---|---|---|---|
| **المتطلب التمهيدي (`Gate 0`)** | حسم القرارات المتبقية (§13)، ترحيل `ADM0–2` `P-Codes` واسترداد `SA/AE`، وإزالة الحفظ التلقائي للحدود في `AdminWeb` (`GeographyFormDrawer`) كخطوة أمان سريعة. | موافقة مالك المشروع. | `AdminWeb` (`GeographyFormDrawer`, `geographyMutationService`)، مراجعة بيانات `hamoola_db_test`. |
| **المرحلة 1 (`DB & Backfill`)** | إضافة الـ 4 جداول وتوسيع `geo_import_batches` + دوال المقارنة `PostGIS`؛ بذر `geo_sources` و`coverage_rules`؛ تعبئة `geo_source_entity_mappings` لـ 380 كياناً؛ وإنشاء سجل `v1 Approved` المرجعي في `geo_boundary_revisions`. | نجاح `Gate 0` واجتياز `clean-test-db-gate.sql`. | `Hamoula-Load-Lifecycle/database-design/sql/`, `AdministrationDbContext` وEF Configurations. |
| **المرحلة 2 (`Backend Adapters & Comparison`)** | بناء `OchaHdxAdapter` و`GeoBoundariesAdapter`، محرك المطابقة والمقارنة (`ST_SymDifference`, `IoU`, `pg_trgm`)، و7 نقاط نهاية للعملية الكاملة + حراسة التراخيص (`ODbL` و`Blocked`). | المرحلة 1 + `.RequireAuthorization()`. | `Hamoola.Modules.Administration` (`Application`, `Infrastructure`, `APIs`, `Resources`). |
| **المرحلة 3 (`AdminWeb Center UI`)** | بناء مساحة عمل مركز الخرائط والحدود (المصادر، المسودات، الخريطة المقارنة، الاعتماد/الرفض، الإصدارات/الاستعادة) وإزالة `boundaryLookupService.ts` المباشر من المتصفح. | المرحلة 2 + APIs جاهزة. | `AdminWeb/src/features/geography-catalog/**`, `locales/{ar,en}/geography.json`. |
| **المرحلة 4 (`Cross-Check & Release Gate`)** | تشغيل اختبارات التكامل `PostGIS`، اختبارات التوافق مع `PH01–PH09` و`ShipperApp`، والتحقق الحي عبر Browser. | المرحلة 3. | `Hamoola.IntegrationTests`, `ShipperApp` sync verification. |

---

## 11. اختبارات القبول (`Acceptance & Verification Criteria`)

1. **اختبارات `PostGIS` والتكامل الخلفي (`IntegrationTests`):**
   - جلب مسودة لا يغيّر `countries.boundary_geom` ولا `regions.boundary_geom` ولا يؤثر في نتائج `PostGisSpatialValidationQuery`.
   - معاملة الاعتماد (`Approve`) تنفذ التبديل الذري، تمنع وجود نسختين `Approved` لنفس الكيان (`Partial UNIQUE`)، وتصون مضلع `Superseded` للاستعادة.
   - الاستعادة (`Rollback`) تعيد المضلع القديم بدقة وتبقي خط التاريخ متصلاً (`Append-Only`).
2. **اختبارات التراخيص والأمان:**
   - رفض إنشاء قاعدة تغطية أو ترقية مسودة لأي مصدر `allows_commercial_use = false` (مثل `GADM`).
   - حظر تعيين مصدر `has_share_alike = true` (`ODbL`) كـ `Primary` دون استثناء نظامي موثّق.
3. **اختبارات المقارنة والـ `P-Codes`:**
   - مطابقة `358` كياناً يمنياً باستخدام `adm1_pcode`/`adm2_pcode` بدقة 100% رغم تعديل الاسم العربي يدوياً في حمولة.
   - رصد الاختلاف الهندسي (`IoU < 1` و`sym_diff_area_km2 > 0`) واكتشاف خروج مدينة اختبارية خارج الحدود الجديدة قبل الاعتماد (`Impact Preview`).
4. **اختبارات التوافق مع `ShipperApp` و`PH01–PH09`:**
   - استمرار `/api/v1/public/catalogs/geography/sync` بالرد خلال `< 200ms` بدون `boundary_geom` وبنفس عقود الحقول (`rowVersion`, `logisticsHubId`, `adminLevel`).

---

## 12. المخاطر والاعتماديات (`Risks & Dependencies`)

- **خطر الاعتماد على بنية HDX CKAN المتغيرة:** تغيير مسمى المورد داخل حزمة `cod-ab-yem` مستقبلاً يوقِف التحليل الآلي إذا رُبط بـ `resource_id` صلب؛ **الحل:** مطابقة المورد داخل استجابة CKAN بنمط الاسم (`*.geojson.zip`) والتحقق من أعمدة `adm1_pcode`/`adm2_pcode` و`adm0_en` قبل القبول.
- **حجم ملفات GeoJSON في المراجعة:** استعراض `335` مديرية يمنية بكامل الدقة دفعة واحدة في المتصفح يبطئ الرسم في MapLibre؛ **الحل:** تبسيط الهندسة للعرض عبر `ST_SimplifyPreserveTopology` في طبقة الاستعلام الخادمية مع إبقاء المضلعات الأصلية داخل PostgreSQL.
- **الوضوح القانوني للسعودية والإمارات (`ODbL`):** الاعتماد طويل الأمد لحدود `geoBoundaries 2017` المصنفة `ODbL 1.0` يحتاج قراراً ومراجعة قانونية قبل الإطلاق التجاري في تلك الأسواق.

---

## 13. القرارات المتبقية التي تحتاج موافقتنا (`Remaining Open Decisions`)

1. **موافقة الهندسة المبسطة (4 جداول جديدة + تطوير `geo_import_batches`):** هل توافق على دمج دفعات الجلب والمسودات في `geo_import_batches` و`geo_boundary_revisions` بهذه التشكيلة الرباعية بدلاً من 6 جداول؟
2. **اعتماد نمط منع تكرار الهندسة (`Sub-option 5B`):** هل توافق على حفظ الهندسة النشطة في `countries/regions.boundary_geom` وتصفيرها في سجل `Approved` بعد نقل القديم إلى `Superseded` (صفر تكرار + استعادة كاملة)، أم تفضل الاحتفاظ بنسخة مكررة دائمة في `geo_boundary_revisions` لبساطة الاستعلام؟
3. **سياسة الاحتفاظ بالمسودات المرفوضة (`Rejected Drafts`):** هل نحتفظ بهندسة المسودات المرفوضة لمدة محددة (مثل `30` يوماً) ثم نُبقي البيانات الوصفية فقط بعد تصفير المضلع، أم تُصفّر فور الرفض؟
4. **ملف الحدود السعودي الحالي (`SAU` ذو رخصة `ODbL 1.0` من `geoBoundaries 2017`):** هل يُفتح مسار موازٍ لاحقاً لاستبدال حدود السعودية بمصدر رسمي أو `CC BY-IGO` (عند توفره)، وهل نضع علامة «بحاجة لمراجعة قانونية» في سجله الحالي إلى حين ذلك؟
5. **موعد إزالة الجلب والاعتماد التلقائي في `AdminWeb`:** هل نبدأ المرحلة التنفيذية بإغلاق `autoBoundary` التلقائي في `GeographyFormDrawer` تمهيداً لبناء المسار المنقح في `Backend`؟
