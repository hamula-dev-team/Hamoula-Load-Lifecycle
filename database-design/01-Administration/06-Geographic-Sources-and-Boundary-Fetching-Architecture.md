# دراسة المصادر الجغرافية ومعمارية جلب الحدود ومقارنتها — منصة حمولة (`Hamoola`)

> **نوع الوثيقة:** دراسة معمارية، وتحليل مصادر وترخيص، وتصميم منظومة (`STUDY / DESIGN / PROPOSAL ONLY`)  
> **النطاق الجغرافي الأول:** الجمهورية اليمنية (`YE / YEM`) مع تصميم قابل للتوسع لمختلف التقسيمات الدولية  
> **تاريخ التحقق الفعلي من المصادر والروابط والنظام:** `2026-12-18`  
> **الحالة:** مسودة مراجعة واعتماد معماري — **لم يُنفّذ أي تعديل على الكود أو قاعدة البيانات أو SQL Scripts أو Git أو الحزم**  
> **تنويه النطاق (§5):** لا يشمل نطاق التصميم الحالي رفع ملفات الحدود يدوياً من المستخدمين؛ يقتصر الجلب على مصادر خارجية موثقة عبر آلية منظمة داخل النظام (ويُشار للرفع اليدوي أدناه كخيار مستقبلي مؤجل فقط).

---

## مرجع توثيق الدقة والتمييز المعرفي (§7)

- `[حقيقة مثبتة | Verified]`: معلومة شوهدت مباشرة في كود المشروع، أو استعلامات `psql` القرائية على `hamoola_db_test`، أو صفحات الويب وواجهات API ومستودعات GitHub المفحوصة عبر **Browser** بتاريخ `2026-12-18`.
- `[استنتاج | Inferred]`: خلاصة هندسية أو قانونية مستنتجة مباشرة من نصوص التراخيص والكود المثبتين.
- `[غير متاح / متعذر | Unavailable]`: مصدر تعذر التحقق منه برمجياً أو حياً لحظة الفحص (مثل Cloudflare `403` أو صيانة بوابة `NGA MSI` أو انتهاء مهلة `Overpass/docs`).
- `[تصميم مقترح | Proposal]`: تصور معماري أو نموذج بيانات مقترح للنقاش والاعتماد **وليس منفذاً حالياً**.

---

## 1. الملخص التنفيذي (`Executive Summary`)

تمتلك منصة **حمولة** قاعدة بيانات مكانية متقدمة (`PostgreSQL 18.7` + `PostGIS 3.7.0` + `pg_trgm 1.6`) واستيرادات أولية قائمة، إلا أن آلية إدارة المصادر وجلب الحدود الحالية تعاني من أربع فجوات جوهرية تمنع اعتبارها منظومة حوكمة جغرافية ناضجة:
1. **ازدواجية وتضارب الجلب الفعلي:** البذر الأولي لليمن (`358` كياناً) تم عبر سكريبت Python خارجي لمرة واحدة (`import_geo_boundaries.py`) أسقط جميع أكواد `OCHA P-Codes` بعد استخدامها، بينما تقوم الواجهة الحالية (`AdminWeb / boundaryLookupService.ts`) بالاتصال المباشر من المتصفح بـ `geoBoundaries` و`Nominatim` وتحفظ النتيجة فوراً واعتمادها تلقائياً كـ `Exact` دون مراجعة أو تاريخ إصدارات — **بل وتربط حدود `ADM1` للمستوى الثاني (`L2` المديريات) بالخطأ**!
2. **خلط التراخيص ومخاطر `ODbL`:** أظهر الفحص الحي لـ `geoBoundaries API v6` أن مستوى `ADM0` و`ADM1` لليمن في `geoBoundaries` مصدره `OSM/Wambacher` (عام 2017 برخصة **`ODbL 1.0` ذات شرط Share-Alike**)، بينما مستوى `ADM2` في المنصة نفسها مصدره `OCHA/CSO` (2021 برخصة `CC BY 3.0 IGO`)! كما أن `GADM` تحظر الاستخدام التجاري صراحة، و`Natural Earth` تفتقر للمستوى الثاني خارج الولايات المتحدة.
3. **غياب محرك مقارنة المصادر (`Multi-Source Diffing`) وسجل المصادر المرن (`Source Registry`):** لا يوجد في قاعدة البيانات جدول يعرّف المصادر المعتمدة وأولوياتها ورخصها لكل دولة ومستوى إداري، ولا جدول ربط للمعرفات الخارجية (`P-Codes / ISO-3166-2 / ShapeID / UN-LOCODE`)، ولا آلية قياس الفروقات المكانية (`ST_SymDifference` / `IoU`) بين مصدرين.
4. **غياب دورة المسودات والإصدارات والاستعادة (`Draft -> Diff -> Review -> Approve -> Rollback`):** `geo_import_batches` يوثق وصف الدفعة فقط ولا يخزن المضلعات التاريخية ولا يدعم التراجع.

**التوصية المعمارية الأساسية:**
- **لحدود اليمن (`ADM0`, `ADM1`, `ADM2`):** اعتماد **`OCHA / HDX COD-AB (cod-ab-yem)`** كمصدر **أساسي وحيد مفضل (`Primary`)**؛ كونه الأحدث (`2026-12-08`) والأكثر تطابقاً مع التقسيم الرسمي للجهاز المركزي للإحصاء اليمني (`CSO`: `1` دولة، `22` محافظة، `335` مديرية) وبرخصة **`CC BY 3.0 IGO`** التجارية الخالية من قيود `Share-Alike`. ويُستخدم **`geoBoundaries gbOpen`** أو **`OSM / Geofabrik`** كمصادر **مرجعية/ثانوية للمقارنة البصرية فقط (`Comparison / QA`)**.
- **لمستوى `ADM3` (العُزل) في اليمن:** ثبُت من حزمة `cod-ab-yem` الرسمية أن طبقة `ADM3` **حُذفت لعدم اكتمالها** على مستوى الجمهورية؛ لذا يظل تمثيل العُزل والأحياء في `administration.districts` وفق المعمارية المعتمدة دون فرض مضلعات حدود غير مكتملة.
- **للمدن والقرى والمرافق اللوجستية (منفصلة تماماً عن الحدود):** فصل خط مصادر الأماكن والمرافق عن الحدود الإدارية: `GeoNames` (`CC BY 4.0`) + `OCHA Yemen Airports & Seaports` (`CC BY-IGO`) + `Overture Maps Places` (`CDLA Permissive 2.0` بدون OSM!) + `UN/LOCODE` كأساس تجاري نظيف، مع إبقاء `OSM / HOTOSM / Nominatim / Overpass` مرجعاً استكشافياً/تحققياً مقيّداً بضوابط `ODbL`.
- **المعمارية المقترحة:** إضافة أربع لبنات متكاملة حول البنية الحالية دون هدمها: (1) **سجل المصادر الجغرافية (`geo_sources` + `geo_source_coverage_rules`)**، (2) **سجل ربط المعرفات الخارجية (`geo_source_entity_mappings`)**، (3) **حوض المسودات والمقارنة (`geo_boundary_draft_batches` & `geo_boundary_draft_items`)**، و(4) **سجل الإصدارات المعتمدة والرجوع (`geo_boundary_revisions`)** داخل الخادم عبر جلب خلفي (لا من المتصفح).

---

## 2. الوضع الحالي والأدلة التي تم فحصها (`Current State & Verified Evidence`)

### أ. الوضع في قاعدة البيانات (`hamoola_db_test` — PostgreSQL 18.7 / PostGIS 3.7.0 / `pg_trgm 1.6`)
- `[حقيقة مثبتة | Verified]` ترميز القاعدة `UTF8` (`datcollate/datctype`: `English_United States.1252`), واختبار `show_trgm('صنعاء')` وتطابق `'صنعاء'/'صنعا'` أعطى `0.5714286`, ما يؤكد عمل `pg_trgm` على النصوص العربية عند اقترانه بدالة تطبيع.
- `[حقيقة مثبتة | Verified]` تحتوي `administration.countries` على 3 دول (`YE`, `SA`, `AE`) و`regions` على `377` منطقة (`YE`: `22` محافظة `L1` + `335` مديرية `L2`؛ `SA`: `13` منطقة `L1`؛ `AE`: `7` إمارات `L1`).
- `[حقيقة مثبتة | Verified]` جدول `administration.geo_import_batches` يحمل 3 سجلات فقط (`OCHA_HDX` لـ 358 سجل يمني، و`GeoBoundaries` لـ 14 سجل سعودي و8 إماراتي)، دون تخزين المضلعات السابقة أو ارتباطات بالمسودات أو `imported_by_actor_id` (قيمته `NULL` في الثلاث دفعات).
- `[حقيقة مثبتة | Verified]` سكريبت البذر المعتمد سابقاً [import_geo_boundaries.py](file:///D:/HamoolaProject/Hamoula-Load-Lifecycle/database-design/sql/import_geo_boundaries.py#L231-L310) استخدم أكواد `YEM.001..022` و`adm2_pcode` و`SA-01` و`AE-AZ` لتوليد `UUIDv5`، ثم **لم يحفظ أي كود خارجي في قاعدة البيانات** — ما يعني انقطاع الصلة المرجعية بالـ P-Codes عند التحديثات اللاحقة!

### ب. الوضع في الخلفية والواجهة (`Hamoola-Backend` & `AdminWeb`)
- `[حقيقة مثبتة | Verified]` نقطة النهاية `POST /api/v1/admin/catalogs/geography/boundaries/import` في [SpatialToolsService.cs](file:///D:/HamoolaProject/hamoola-for-me/Hamoola-Backend/Modules/Administration/Hamoola.Modules.Administration/Application/Features/Geography/Spatial/SpatialToolsService.cs#L72-L163) و[PostGisSpatialValidationQuery.cs](file:///D:/HamoolaProject/hamoola-for-me/Hamoola-Backend/Modules/Administration/Hamoola.Modules.Administration/Infrastructure/Persistence/Spatial/PostGisSpatialValidationQuery.cs#L318-L361) تقوم بـ `UPDATE` فوري على `boundary_geom` في `countries` أو `regions` بلا مسودة وبلا حفظ للإصدار السابق وبلا معاملة شاملة موحدة وبلا التحقق من `rowVersion`.
- `[حقيقة مثبتة | Verified]` الواجهة [boundaryLookupService.ts](file:///D:/HamoolaProject/hamoola-for-me/AdminWeb/src/features/geography-catalog/services/boundaryLookupService.ts#L42-L177) تجلب `ADM0` و`ADM1` من `geoboundaries.org` و`Nominatim` مباشرة من المتصفح، وتُثبّت `ADM1` حتى لمناطق المستوى الثاني (`L2`)، وترسلها للحفظ الفوري مع الكيان بجودة `Exact` عبر [geographyMutationService.ts](file:///D:/HamoolaProject/hamoola-for-me/AdminWeb/src/features/geography-catalog/services/geographyMutationService.ts#L102-L132).

---

## 3. المحور الأول: دراسة مصادر الحدود الإدارية لليمن (`Yemen Boundary Sources`)

تم فحص جميع المصادر المذكورة ومصادر مقارنة إضافية مباشرةً عبر المتصفح بتاريخ `2026-12-18`:

### 3.1 OCHA / HDX — `cod-ab-yem` (اليمن — الحدود الإدارية دون الوطنية)
- **الروابط الرسمية المفحوصة:**
  - صفحة البيانات: `https://data.humdata.org/dataset/cod-ab-yem` (`HTTP 200`, تم التحقق `2026-12-18`)
  - واجهة CKAN API: `https://data.humdata.org/api/3/action/package_show?id=cod-ab-yem` (`HTTP 200`, `success: true`)
- **الجهة المنتجة وسلسلة المصدر (`Lineage`):**
  - المصدر الأصلي المثبت في البيانات الوصفية: **الجهاز المركزي للإحصاء اليمني (`Central Statistical Organization - CSO`)**.
  - الجهة المساهمة والموثّقة للبيانات العملياتية المشتركة: **مكتب الأمم المتحدة لتنسيق الشؤون الإنسانية في اليمن (`OCHA Yemen`)** وفريق **FISS** (`ocha-fis-data@un.org`).
- **التغطية الإدارية والدقة:**
  - **`ADM0`:** اليمن (`1` كيان، `17` عموداً).
  - **`ADM1`:** المحافظات (`22` محافظة تشمل سقطرى وأمانة العاصمة، `24` عموداً، بأسماء عربية وإنجليزية `adm1_name1` / `adm1_name` وأكواد `YEM.001`..`YEM.022`).
  - **`ADM2`:** المديريات (`335` مديرية، `31` عموداً، بأسماء عربية وإنجليزية وأكواد `YEM.001.001`.. إلخ).
  - **`ADM3` (العُزل):** **غير متوفرة** — ملاحظة المنشور الرسمي تنص صراحة على حذف مستوى `Admin Level 3` لعدم توفر تغطية كاملة على جميع المحافظات.
  - تتوفر ملفات مساعدة (`yem_adminlines`: 921 خطاً حدودياً؛ `yem_adminpoints`: 359 نقطة مركزية) بجودة طبوغرافية نظيفة (380 مضلعاً خالياً من أخطاء `ST_IsValid` كما تحققنا في `hamoola_db_test`).
- **التحديث والتواريخ:** آخر تعديل للملفات `2026-12-08`؛ مراجعة الدقة والاكتمال `2026-09-30`؛ فترة صلاحية السياق الإحصائي `2019-11-22`؛ آخر تحرير هندسي من المصدر `2023-10-09`. يتحدث تلقائياً عند وجود مراجعة رسمية من OCHA via `HDX Scraper`.
- **الترخيص والاستخدام التجاري:** **`CC BY 3.0 IGO`** (`http://creativecommons.org/licenses/by/3.0/igo/legalcode`). تسمح بالنسخ والتعديل والاستخدام **«لأي غرض، بما في ذلك الأغراض التجارية»** دون شرط `Share-Alike`، بشرط نسبة المصدر، ذكر التعديلات، وتضمين رابط الرخصة، مع بند التحكيم الخاص بالمنظمات الحكومية الدولية.
- **الصيغ والوصول البرمجي:** `yem_admin_boundaries.geojson.zip` (`3.3 MB`), `.gdb.zip` (`1.9 MB`), `.shp.zip` (`3.9 MB`), `.xlsx` (`73.4 KB`). الوصول البرمجي متاح وموثوق عبر **HDX CKAN API** (أو مكتبة `OCHA-DAP/hdx-python-api` أو عميل HTTP مباشر في .NET). ملاحظة: لا توفر هذه الحزمة رابط ArcGIS REST أو COD v2 API مباشرة ضمن الموارد.
- **الملاءمة لـ PostGIS:** ممتازة جداً؛ GeoJSON جاهز للاستيراد بـ `ST_GeomFromGeoJSON` + `ST_MakeValid` + `ST_Multi` وبمعرفات `adm1_pcode`/`adm2_pcode` القياسية.

### 3.2 `geoBoundaries` (`wmgeolab/geoBoundaries`)
- **الروابط الرسمية المفحوصة:** `https://www.geoboundaries.org/`, `https://github.com/wmgeolab/geoBoundaries` (`v6.0.0`, محدث build API حتى `Nov 02, 2026`), و`https://www.geoboundaries.org/api/current/gbOpen/YEM/ALL/` (`HTTP 200`, تم التحقق `2026-12-18`).
- **الجهة المنتجة:** مختبر **William & Mary geoLab**. أما مسارات `gbHumanitarian` و`gbAuthoritative` لليمن فأعادت **`404 Not Found`**.
- **اكتشاف حرج في سلسلة المصدر والرخصة داخل `gbOpen/YEM`:**
  - **`YEM ADM0` و`YEM ADM1` (22 محافظة):** مصدرها الحقيقي **`OpenStreetMap, Wambacher`** بتاريخ تمثيل **`2017`** وبرخصة **`Open Data Commons Open Database License 1.0 (ODbL 1.0)`** (أي خاضعة لشرط المشاركة بالمثل!).
  - **`YEM ADM2` (335 مديرية):** مصدرها **`Central Statistical Organization (CSO), OCHA Yemen`** بتاريخ تمثيل **`2021`** وبرخصة **`CC BY 3.0 IGO`**.
- **الدقة والوصول البرمجي:** توفر واجهة REST JSON دقيقة تعيد `gjDownloadURL` (دقة كاملة) و`simplifiedGeometryGeoJSON` (نسخة مبسطة)، بالإضافة إلى `boundaryYearRepresented` و`boundaryLicense` و`shapeID` و`shapeISO`. لكن دقة `ADM0/ADM1` لليمن قديمة (`2017`) وأقل موثوقية إدارياً من حزمة `OCHA cod-ab-yem` المحدثة (`2026-12-08`)، خصوصاً في السواحل والحدود الإدارية، فضلاً عن إشكال اختلاط رخصة `ODbL`.

### 3.3 `OpenStreetMap` / `Geofabrik` / `OSM-Boundaries`
- **الروابط المفحوصة:** `https://download.geofabrik.de/asia/yemen/index.html` (`HTTP 200`), `https://osm-boundaries.com/` (`HTTP 200`), `https://wiki.openstreetmap.org/wiki/Tag:boundary%3Dadministrative` (`2026-12-18`).
- **الخصائص:** مقتطفات `Geofabrik` تتحدث يومياً (`yemen-latest.osm.pbf` بحجم `41.6 MB`، `shp.zip` `98.5 MB`، `gpkg.zip` `101 MB`). في وسم OSM المقترح لليمن: `admin_level=4` (محافظة)، `5` (عدن)، `6` (مديرية). `OSM-Boundaries` تتطلب تسجيل دخول OAuth لحساب OSM وتتحدث شهرياً.
- **الموثوقية والترخيص:** حدود OSM لليمن تطوعية قد يغفل فيها فصل بعض المديريات أو تتأثر بتعديلات محررين غير رسميين، وترخيصها **`ODbL 1.0` (`Share-Alike`)**؛ لذا **لا يوصى باعتمادها كمصدر حدود إدارية رسمي لليمن**، بل كمرجع بصري أو لمراقبة الفروقات الميدانية والطرق.

### 3.4 `GADM v4.1` (مرفوض تجارياً)
- **الروابط المفحوصة:** `https://gadm.org/license.html`, `https://gadm.org/download_country.html`, `https://gadm.org/maps/YEM_1.html` (`2026-12-18`).
- **الحكم القاطع:** رغم توفر `ADM0/1/2` بصيغ `GPKG/SHP/GeoJSON`، تنص رخصة `GADM` صراحة على **حظر الاستخدام التجاري وإعادة التوزيع دون إذن كتابي مسبق** (`academic use and other non-commercial use` فقط)، كما أن خريطة `YEM_1` على موقعهم تذكر 21 تقسيماً فقط تاريخياً (غياب سقطرى). **يجب استبعاد GADM وحظره في سجل مصادر حمولة.**

### 3.5 `Natural Earth v5.1` (`nvkelso/natural-earth-vector`)
- **الروابط المفحوصة:** `https://www.naturalearthdata.com/about/terms-of-use/`, `https://www.naturalearthdata.com/downloads/10m-cultural-vectors/`, `https://github.com/nvkelso/natural-earth-vector` (`v5.1.2`, `2026-12-18`).
- **الخصائص:** **ملكية عامة (`Public Domain`)** مسموح بها تجارياً بلا قيود؛ لكن مقياسها `1:10m` منخفض الدقة للتحقق الساحلي، والأهم أن **`Admin 2` يقتصر على الولايات المتحدة فقط** (`NO ADM2` لليمن). صالحة فقط كخلفية مرجعية خفيفة على مستوى الدولة (`ADM0`) أو عند غياب بديل لدولة أخرى.

### 3.6 `Overture Maps Foundation` — ثيم `divisions` (`2026-12-16.0`)
- **الروابط المفحوصة:** `https://stac.overturemaps.org/catalog.json`, `https://github.com/OvertureMaps/docs`, `https://github.com/OvertureMaps/schema` (`v2.1.0`, `2026-12-18`). *(تنبيه: `docs.overturemaps.org` انتهت مهلتها بـ Timeout، وتم التحقق من مستودعات GitHub الرسمية وفهرس STAC المباشر).*
- **الخصائص:** ثيم `divisions` (`division_area`, `division_boundary`) يدمج بيانات **OSM + geoBoundaries** بإصدار شهري (`2026-12-16.0`) بصيغة `GeoParquet` على S3/Azure (تُستخرج بـ DuckDB). وبسبب دمجه لبيانات OSM، فإن **`divisions` يخضع لترخيص `ODbL`** (Share-Alike) — ما يجعله مفيداً للمقارنة واستكشاف المناطق المستقبلية لا مصدراً أساسياً صافياً من ODbL لليمن.

### 3.7 `UN SALB` وبوابة الجهاز المركزي للإحصاء اليمني (`CSO`) و`FieldMaps.io`
- **ملاحظة تحقق (`§7`):** مصدر OCHA COD-AB الموثق في HDX يؤكد أن أصل بياناته الهندسية والرموز (`ADM0–ADM2`) صادر عن **الجهاز المركزي للإحصاء اليمني (`CSO`)**. ومنصات مثل `FieldMaps.io` تعيد توزيع طبقات COD-AB مع معالجة تطابق الحواف (`Edge-matched`). أما محاولات الجلب الآلي المباشر لـ `cso-ye.org` أو الاعتماد على بوابات غير مستقرة التشغيل دون API موثق وواضح الترخيص، فلا تغني عن قناة **HDX/OCHA** الرسمية الموثوقة الوصول والتكرار.

---

## 4. جدول مقارنة مصادر الحدود الإدارية وتقييمها (`§6.4`)

| المصدر | الجهة المنتجة / الأصلية | مستويات اليمن المتوفرة | دقة الهندسة وجودة `PostGIS` | آخر تحديث مرصود | الصيغ والوصول البرمجي | الرخصة | الصلاحية التجارية | الحكم لحمولة (اليمن) |
|---|---|---|---|---|---|---|---|---|
| **OCHA / HDX (`cod-ab-yem`)** | OCHA FISS / CSO اليمن | `ADM0 (1)`, `ADM1 (22)`, `ADM2 (335)` *(لا ADM3)* | **عالية جداً** (380 مضلعاً سليماً + P-Codes ثنائية اللغة) | `2026-12-08` (مراجعة `2026-09`) | CKAN REST API -> `GeoJSON.zip`, `SHP`, `GDB`, `XLSX` | `CC BY 3.0 IGO` | **نعم** (بشرط النسبة، بدون Share-Alike) | **الأساسي الموصى به (`ADM0/1/2`)** |
| **geoBoundaries (`gbOpen YEM`)** | William & Mary geoLab (`OSM 2017` لـ ADM0/1؛ `OCHA/CSO 2021` لـ ADM2) | `ADM0 (1)`, `ADM1 (22)`, `ADM2 (335)` | متوسطة–جيدة (ADM0/1 أقدم ببيانات 2017 OSM) | Build `Nov 02, 2026`؛ بيانات `2017`/`2021` | REST API v6 مباشر -> GeoJSON كامل ومبسط | مختلطة: `ODbL 1.0` (`0/1`) + `CC BY-IGO` (`2`) | نعم مع تحفظ `ODbL` لـ ADM0/1 | **مقارنة ثانوية لليمن؛ أساسي احتياطي لدول لا تتوفر في HDX** |
| **OSM / Geofabrik / OSM-Boundaries** | مجتمع OSM (خام) | `admin_level=4/6` (متفاوت الاكتمال) | متفاوتة (تعتمد على المتطوعين، عرضة للفجوات) | يومي (`Geofabrik`) / شهري (`OSM-Boundaries`) | PBF/SHP/GPKG أو OAuth web / Overpass | `ODbL 1.0` | نعم مع **التزام Share-Alike** | **للمقارنة والاستكشاف البصري فقط (غير معتمد أساساً)** |
| **Overture `divisions`** | Overture (دمج OSM + geoBoundaries) | دول ومناطق ومديريات | جيدة لكنها مختلطة التراخيص | `2026-12-16.0` (شهري) | GeoParquet (S3/Azure عبر DuckDB) | `ODbL 1.0` | نعم مع **Share-Alike** | **بديل مقارنة مستقبلي للتوسع الدولي فقط** |
| **Natural Earth (`v5.1`)** | NACIS / مجتمع الخرائط | `ADM0`, `ADM1` فقط (**لا ADM2**) | منخفضة (`1:10m` — تفتقد تفاصيل السواحل والمديريات) | `v5.1.1 / v5.1.2` | GitHub / Zip GeoJSON & SHP | `Public Domain` | **نعم كلياً** (بلا أي قيود) | **مساعد عام للمستوى الوطني فقط عند غياب غيره** |
| **GADM (`v4.1`)** | GADM | `ADM0`, `ADM1 (21 قديماً)`, `ADM2` | جيدة لكنها غير مواكبة لتقسيم سقطرى سابقاً | `v4.1` | تحميل GPKG/GeoJSON | رخصة خاصة غير تجارية | **ممنوع تجارياً** | **مرفوض ومحظور في النظام** |

---

## 5. التوصية الرسمية للمصدر المفضل لكل مستوى إداري (اليمن + التوسع الدولي)

| المستوى في حمولة | المصطلح المحلي (اليمن) | المصدر المفضل (`Primary`) | المصدر الثانوي للمقارنة (`Secondary / QA`) | مبررات الاختيار |
|---|---|---|---|---|
| **`ADM0` (الدولة)** | الجمهورية اليمنية (`countries`) | **`OCHA / HDX COD-AB (cod-ab-yem)`** | `geoBoundaries gbOpen (ADM0)` + `Natural Earth` | توحيد خط الساحل والجزر والحدود مع بيانات المحافظات والمديريات بلا تعارض ترخيصي (`CC BY-IGO`)، مع تفادي تشتت `geoBoundaries` (بيانات 2017 OSM) كأصل. |
| **`ADM1` (المستوى 1)** | المحافظة (`22` وحدة في `regions`) | **`OCHA / HDX COD-AB (yem_admin1)`** | `geoBoundaries gbOpen (ADM1)` / `OSM` | أحدث إصدار (`2026-12-08`) متسق مع `CSO`، يحوي أسماء عربية وإنجليزية رسمية و`adm1_pcode` ثابت، وخالٍ من شرط `ODbL`. |
| **`ADM2` (المستوى 2)** | المديرية (`335` وحدة في `regions`) | **`OCHA / HDX COD-AB (yem_admin2)`** | `geoBoundaries gbOpen (ADM2 — CSO 2021)` | المصدر الوحيد الموثوق المكتمل لـ 335 مديرية يمنية مرتبطة هرمياً بـ `adm1_pcode` وسليمة هندسياً في PostGIS. |
| **`ADM3` / المحلي** | العزلة / الحي (`districts`) | **دليل حمولة الإداري + مقترحات الشاحنين + مراجعة `GeoNames / OSM`** *(نقاط أو دون حدود مضلعة)* | مراجعة بصرية من خرائط الأساس / مسح ميداني | لعدم وجود تغطية `ADM3` رسمية شاملة في COD-AB Yemen. |
| **دول التوسع مستقبلاً** | `SA`, `AE`, `OM`, `EG` وغيرها | 1) **OCHA COD-AB** (إن توفر عبر HDX)<br>2) **بوابة إحصاء وطنية مرخصة تجارياً**<br>3) **`geoBoundaries gbOpen` (مع فحص نوع الرخصة لكل مستوى)** | `Natural Earth` (لـ `ADM0`), `Overture divisions` (للمقارنة البصرية) | تمنع قاعدة "مصدر لكل دولة ومستوى" تكرار خطأ فرض مصدر واحد على دول ذات تقسيمات ورخص مختلفة. |

---

## 6. المحور الثالث: دراسة مصادر المدن والقرى والمرافق اللوجستية (`Places & Hubs Sources`)

**مبدأ الفصل الصارم:** لا تُؤخذ المدن والموانئ والمنافذ والمناطق الصناعية من حزم الحدود الإدارية (`COD-AB` يحتوي فقط على نقاط مراكز إدارية عامة لا تعبر عن المرافق اللوجستية). كما يجب فصل المعايير بين كل فئة:

### أ. تقييم المصادر المتاحة (`2026-12-18`)
1. **`GeoNames` (`YE.zip` — `2026-12-18`, `3.6 MB`):**
   - `[حقيقة مثبتة | Verified]` مرخص تحت **`CC BY 4.0`** (مسموح تجارياً بدون `Share-Alike`)، يتحدث يومياً بترميز `UTF-8 TSV` وWGS84.
   - يغطي أكواداً مفيدة جداً لحمولة: `P.PPL / PPLA / PPLA2 / PPLC` (مدن وقرى وعواصم محافظات/مديريات)، `L.PRT` (موانئ)، `L.INDS` (مناطق صناعية)، `S.BP` (نقاط/معالم حدودية).
   - **نقطة ضعف:** قد تتفاوت دقة الإحداثيات أو الإملاء العربي للقرى الصغيرة؛ لذا يصلح كقاعدة بذرية واقتراحية موثقة الترخيص تحتاج مراجعة المشرف.
2. **`Overture Maps — theme=places` (إصدار `2026-12-16.0`):**
   - `[حقيقة مثبتة | Verified]` يحتوي على `+88` مليون نقطة اهتمام (`Meta`, `Foursquare`, `Microsoft`, `BrightQuery`, `AllThePlaces`) **بدون أي بيانات من OSM**، ومرخص بـ **`CDLA Permissive 2.0 / Apache 2.0 / CC0`** (نظيف تجارياً بلا التزام `Share-Alike`).
   - ممتاز لاستكشاف **المناطق الصناعية (`IndustrialZones`)**، والمجمعات التجارية/المستودعات الكبرى، والمدن عند التوسع للخليج، عبر استعلام GeoParquet بـ `DuckDB`. التغطية في القرى اليمنية النائية أضعف من OSM وGeoNames، ويظل يحتاج تصفية صارمة لكي لا تُجلب شركات خاصة غير لوجستية كـ `LogisticsHub`.
3. **`OCHA Yemen Airports & Seaports` (`yemen-airports-and-seaports` على HDX):**
   - `[حقيقة مثبتة | Verified]` مصدره حكومة اليمن / وزارة الإدارة المحلية / `CSO` برخصة **`CC BY-IGO`** (آخر تعديل `2022-07-19`)؛ يتضمن ملف `Yemen_ports.xls` بحالة تشغيل/تضرر الموانئ اليمنية الرسمية — مهم للتحقق المرجعي من قائمة الموانئ البحرية اليمنية الرسمية.
4. **`UN/LOCODE (UNECE)` و`NGA World Port Index (Pub 150)`:**
   - **UN/LOCODE (`YE`):** المعيار الدولي لأكواد الموانئ ونقاط التخليص الجمركي (`YE ADN` عدن، `YE HOD` الحديدة، `YE ZAM` المكلا، `YE MOK` المخا، `YE NIS` نشطون). **تنويه تحقق:** الوصول المباشر لصفحات `unece.org` حُجب بـ Cloudflare `403`، كما لا توجد أرشيفات له على HDX؛ لذا يُعتمد على استيراد الحزمة الدورية الرسمية يدوياً/مجدولاً كمرجع أكواد ومراجعة وليس كـ API حي متكرر.
   - **NGA WPI (Pub 150):** بيانات ملكية عامة أمريكية (`Public Domain`)، **لكن البوابة `msi.nga.mil` كانت تحت الصيانة (`ERR_CONNECTION_TIMED_OUT`)** عند التحقق في `2026-12-18` (مع رابط احتياطي `WPI.zip`)؛ لذا يُصنَّف مصدراً ثانوياً غير موثوق الاتصالية الحية.
5. **`OpenStreetMap` / `HOTOSM on HDX` (`hotosm_yem_populated_places`, `hotosm_yem_sea_ports` — `2026-12-02`):**
   - `[حقيقة مثبتة | Verified]` أعلى مصدر مفتوح تفصيلاً لـ **المنافذ البرية (`barrier=border_control` / `amenity=customs` مثل شحن وصرفيت والوديعة والطوال)**، والطرق المؤدية للموانئ، وأسماء القرى والعُزل والأحياء اليمنية، وتصنف على HDX بموارد جاهزة (`GeoJSON`, `GeoParquet`) بتحديث شهري.
   - **القيد الجوهري:** مرخصة بـ **`ODC-ODbL 1.0`**. كما أثبت فحص بحثنا الحي في `AdminWeb` أن بحث `Photon/OSM` عن `"منفذ الوديعة"` أعاد نقاط مطاعم وجوازات عامة؛ لذا لا يصح اعتماد نقاط OSM تلقائياً دون مراجعة بشرية وتصنيف `LogisticsHub` الصحيح! *(أيضاً كشف بحث HDX غياب أي مجموعات بيانات مستقلة للمنافذ البرية أو المناطق الصناعية في اليمن (`0` نتائج)، ما يجعل التكامل البشري مع `OSM/GeoNames/Overture` ضرورة لا مفر منها.)*

### ب. مصفوفة اختيار مصادر الأماكن والمرافق
| نوع الكيان في حمولة | المصدر المفضل للاقتراح/البذر | المصدر المرجعي للتحقق والمقارنة | ملاحظة حوكمة النقل الثقيل |
|---|---|---|---|
| **المدن والقرى (`cities`)** | `GeoNames (YE.zip — CC BY 4.0)` + `OCHA yem_adminpoints (CC BY-IGO)` | `HOTOSM Yemen Populated Places (ODbL)` | تجنب نسخ قاعدة OSM كاملة دون عزل رخصة؛ التثبت من ربط كل مدينة بالمديرية الأم via `ST_Covers`. |
| **الأحياء والعزل (`districts`)** | الإدخال الإداري + مقترحات الشاحنين + `GeoNames (PPLX)` | `OSM / Nominatim` (كمقتَرح مرجعي بصري فقط) | الإحداثيات اختيارية في `districts`. |
| **الموانئ (`Port`)** | `OCHA Yemen Seaports` + أكواد `UN/LOCODE` + `GeoNames (L.PRT)` | `HOTOSM Sea Ports` + صور الأقمار الصناعية (`Satellite`) | تحديد **نقطة تعامل الشاحنات البرية / بوابة الميناء** وليس نقطة المرسى البحري العميق (`15 كم` هامش تحقق). |
| **المنافذ البرية (`BorderCrossing`)** | الإدارة المرجعية المعتمدة + استرشاد بـ `OSM (border_control)` و`GeoNames (S.BP)` | المسح المكاني مقابل خط الحدود الدولي (`15 كم` هامش حدودي) | يتطلب ربطاً بالمنطقة `region_id` مع بقاء `city_id NULL` غالباً. |
| **المناطق الصناعية (`IndustrialZone`)** | `Overture Maps places (CDLA 2.0)` + `GeoNames (L.INDS)` + تعريف الإدارة | `OSM (landuse=industrial)` | فرض معايير المرافق الكبرى فقط كي لا يتحول الجدول لدليل مصانع خاصة. |

---

## 7. متطلبات الترخيص والاستخدام التجاري والنسبة (`Licensing & Commercial Compliance`)

`[استنتاج قانوني تقني من نصوص التراخيص المثبتة | Inferred — يوصى بمراجعة مستشار قانوني قبل الإطلاق التجاري الكامل]`

| نوع الرخصة | مصادر أمثلة | التجاري | تعديل الحدود/الأماكن | `Share-Alike` (مشاركة بالمثل) | المتطلبات الإلزامية في حمولة |
|---|---|---|---|---|---|
| **`Public Domain` / `CC0`** | `Natural Earth`, `NGA WPI`, أجزاء من `Overture Places` | مسموح كلياً | مسموح | **لا** | لا يوجد التزام قانوني (الإشارة للمصدر مستحسنة). |
| **`CC BY 4.0`** | `GeoNames` | مسموح | مسموح | **لا** | إظهار الإسناد واسم المصدر ورابط الرخصة وبيان إجراء تعديلات (في صفحة/تذييل «مصادر البيانات» وفي تطبيقات الشاحن والسائق عند العرض). |
| **`CC BY 3.0 IGO`** | `OCHA / HDX COD-AB`, `geoBoundaries YEM-ADM2` | مسموح ("لأي غرض، حتى تجارياً") | مسموح | **لا** | نسبة الفضل لـ `OCHA / CSO Yemen` ورابط `creativecommons.org/licenses/by/3.0/igo/` وتوضيح التغييرات + الاعتراف ببند فض المنازعات (الوساطة/التحكيم). |
| **`CDLA Permissive 2.0`** | `Overture Maps Places` | مسموح | مسموح | **لا** | الاحتفاظ بإشعارات الحقوق والإسناد المتوفرة عند التوزيع. |
| **`ODbL 1.0`** | `OSM`, `Geofabrik`, `HOTOSM`, `geoBoundaries YEM ADM0/1`, `Overture divisions` | مسموح | مسموح | **نعم (حرج!)** | إذا خُلطت قاعدة بيانات `ODbL` مع بياناتك لتكوين `Derivative Database` مُتاح علناً أو للعملاء (مثل المزامنة العامة عبر `/public/catalogs/geography/sync`)، قد يُلزم الطرف المشتق بإتاحة التعديلات والإضافات على تلك القاعدة تحت `ODbL` مع الإسناد الصريح `© OpenStreetMap contributors`. |
| **رخصة غير تجارية (`GADM`)** | `GADM` | **ممنوع** | ممنوع تجارياً | N/A | **محظورة تماماً** في `geo_sources` بحكم قيد النظام `allows_commercial_use = false`. |

### السياسة المعمارية الموصى بها لتفادي عدوى `ODbL` داخل حمولة:
1. حفظ حقل `license_code` و`share_alike_obligation` و`commercial_use_allowed` في **سجل المصادر (`geo_sources`)**.
2. منع ترقية أي دفعة/مصدر موسوم بـ `commercial_use_allowed = false` بقيد في الخلفية والقاعدة (`Reject` تلقائي).
3. في المصادر المشتقة للحدود الأساسية المعتمدة (`countries`, `regions` المتزامنة والمستخدمة لإنتاج اللقطات): **الأولوية الدائمة لمصادر خالية من `Share-Alike`** (`OCHA CC BY-IGO`, `Natural Earth`, البيانات الحكومية المعتمدة)، بينما يُستخدم `OSM / geoBoundaries ODbL` داخل **بيئة المراجعة والمقارنة المعزولة (`geo_boundary_drafts`)** كمرجع هندسي للمشرف؛ وفي حال أرادت الإدارة اعتماد مضلع مصدره `ODbL` في دولة لا تتوفر لها بدائل أخرى، يظهر تحذير صريح أثناء المراجعة لتسجيل قرار الاستخدام وإبراز إسناد OSM بوضوح.

---

## 8. المحور الرابع: تصميم سجل المصادر الجغرافية (`Geographic Source Registry Architecture`)

*(تصميم مفاهيمي لـ `PostgreSQL + Administration` — بدون إنشاء أي جداول أو migrations حالياً)*

لتحقيق المتطلب في المحور الرابع وتلافي انعدام مرونة النظام الحالي عند التوسع لدول بتقسيمات مختلفة (`1..N` مستويات إدارية) ومصادر مختلفة لكل مستوى، نقترح فصل "دفعة الجلب التاريخية" (`geo_import_batches` الحالية) عن **«سجل المصادر الجغرافية القابل للتهيئة»** و**«سجل ربط المعرفات الخارجية»**.

### 8.1 الكيانات المكونة للسجل وعلاقاتها المقترحة

```mermaid
flowchart TD
    GS["geo_sources (تعريف المصدر، الجهة، الرخصة، النوع، الأولوية)"] --> GSR["geo_source_coverage_rules (التغطية لكل دولة ومستوى إداري وتصنيف كيان)"]
    GS --> GFB["geo_fetch_runs / geo_import_batches (سجل محاولات الجلب وتاريخها وحالتها)"]
    GSR --> GDB["geo_boundary_draft_batches (مسودات الجلب وقنوات المقارنة)"]
    GDB --> GDI["geo_boundary_draft_items (عناصر المسودة + الفروقات + حالة التحقق)"]
    GSEM["geo_source_entity_mappings (ربط P-Code / ISO / OSM_ID بكيان حمولة)"] --> GDI
    GDI -- "بعد المراجعة والاعتماد اليدوي" --> GBR["geo_boundary_revisions (إصدارات الحدود: Approved / Superseded + Rollback)"]
    GBR --> CR["countries و regions (الحد المعتمد الحي فقط: boundary_geom)"]
```

### 8.2 تفاصيل الكيانات المقترحة (نموذج البيانات المستقبلي)

1. **`administration.geo_sources` (دليل المصادر الجغرافية):**
   - `source_id` (`uuid PK`), `source_code` (`text UNIQUE` مثل `OCHA_HDX_COD`, `GEOBOUNDARIES_V6`, `GEONAMES`, `OVERTURE_PLACES`, `OSM_GEOFABRIK`, `NATURAL_EARTH`).
   - `display_name_ar` / `display_name_en`, `producer_name`, `official_url`, `api_endpoint_template` (أو معرف موصل برمجي `adapter_key` في الخلفية لعدم وضع روابط عشوائية مفتوحة).
   - `data_category`: `AdminBoundaries | PlacesAndSettlements | PortsAndHubs | Mixed`.
   - الحوكمة القانونية: `license_code` (`CC_BY_IGO`, `CC_BY_4_0`, `ODbL_1_0`, `CDLA_P_2`, `PublicDomain`, `Restricted`), `license_url`, `allows_commercial_use` (`boolean`), `has_share_alike` (`boolean`), `attribution_template` (`text`).
   - الاعتمادية: `trust_tier` (`Authoritative | Institutional | Community | Restricted`), `default_priority` (`smallint`), `is_active` (`boolean`).

2. **`administration.geo_source_coverage_rules` (قواعد تغطية المصدر لكل دولة ومستوى إداري):**
   - يعالج تباين الدول (`§4` — لا نفترض مستويين ثابتين ولا مصدراً واحداً لكل الدولة):
   - `rule_id` (`uuid PK`), `source_id` (`FK`), `country_iso3` (`char(3)`).
   - `external_level_code` (`text` مثل `'ADM0'`, `'ADM1'`, `'ADM2'`, `'ADM3'`, `'Settlements'`, `'Ports'`), `external_level_rank` (`smallint`, غير محدود بـ `2`).
   - `target_hamoola_scope` (`text` مثل `'Country'`, `'Region_L1'`, `'Region_L2'`, `'District'`, `'City'`, `'LogisticsHub'`, `'Future_Region_L3'`).
   - `dataset_identifier` (مثل `cod-ab-yem` في HDX أو `gbOpen/YEM/ADM1` في geoBoundaries).
   - `preference_role`: **`Primary` | `SecondaryComparison` | `Fallback` | `Blocked`**.
   - `latest_known_version`, `latest_source_release_date_utc`, `last_synced_at_utc`, `last_check_status`.
   - `UNIQUE (country_iso3, target_hamoola_scope, preference_role) WHERE preference_role = 'Primary'` (لا يوجد إلا مصدر واحد مفضل لكل مستوى في كل دولة!).

3. **`administration.geo_source_entity_mappings` (جسر المعرفات الخارجية `P-Codes Crosswalk`):**
   - **الأهمية:** يحل مشكلة إسقاط أكواد `YEM.001` / `SA-01` في السكريبت السابق.
   - `mapping_id` (`uuid PK`), `source_id` (`FK`), `country_iso3`, `target_scope` (`Country | Region | City | LogisticsHub`), `target_entity_id` (`uuid` — معرف سجل حمولة).
   - `external_code` (مثل `YEM.003.001` أو `UN/LOCODE: YEADN` أو `GeoNames: 71137`), `external_name_primary`, `external_name_alt`.
   - `confidence_score` (`numeric(4,3)`), `is_verified` (`boolean`).
   - `UNIQUE (source_id, country_iso3, target_scope, external_code)`.

4. **`administration.geo_fetch_runs` / توسيع `geo_import_batches`:**
   - يربط كل عملية جلب بمصدرها (`source_id`) وقاعدة تغطيتها (`rule_id`)، مسجلاً `source_version` وتاريخ إصدار البيانات لدى المصدر وتاريخ الجلب الفعلي والحالة (`FetchedToDraft | DiffReady | Approved | PartiallyApproved | Rejected | Failed`).

---

## 9. المحور الثاني: آلية جلب البيانات ومقارنتها بين المصادر (`Multi-Source Comparison Engine`)

### 9.1 خط أنابيب المطابقة بين الكيانات (`Entity Matching`) رغم اختلاف الأسماء والأكواد
عند جلب حدود (مثل مقارنة `geoBoundaries ADM1` أو `OSM` مع `OCHA COD-AB` أو البيانات المخزنة في حمولة)، ننفذ مطابقة متدرجة من 3 مستويات:
1. **المطابقة الحتمية بالأكواد القياسية (أولوية 1 — ثقة 100%):**
   - البحث في `geo_source_entity_mappings` عبر `external_code` (`adm1_pcode` / `adm2_pcode` / `shapeISO` مثل `ISO 3166-2: SA-01`, `YE-AD`)، أو `ISO Alpha-3` للدولة.
2. **المطابقة الهجينة بالاسم المطبّع والعلاقات الأبوية (`pg_trgm` + `arabic_normalize` — أولوية 2):**
   - تطبيع الأسماء العربية (حذف التشكيل، `أ/إ/آ -> ا`, `ة -> ه`, `ى -> ي`, حذف سوابق مثل `محافظة `/`مديرية `/`منطقة `) والإنجليزية (حذف الحروف اللاتينية الخاصة/الفواصل مثل `Ta'izz` -> `Taiz`, `Ad Dali'` -> `Dali`).
   - مقارنتها بمساعدة `similarity()` من `pg_trgm` **داخل نفس الأب فقط** (مثلاً لا تقارن مديرية في تعز إلا بمديريات `parent_region_id = تعز` لمنع الخلط بين أسماء مكررة مثل `القاهرة` في تعز وأمانة العاصمة أو `المنصورة`!).
3. **المطابقة المكانية الهندسية (أولوية 3 — للتحقق والعزل):**
   - إذا اختلف الاسم تماماً أو لم يُطابق، حساب نقطة المركز أو التقاطع (`ST_Intersects` / أعلى نسبة تداخل `ST_Area(ST_Intersection(A,B)) / ST_Area(ST_Union(A,B))`)؛ فأي مضلعين في مستويين متنافسين يتقاطعان بنسبة **> 65%** مع نفس الأب يُرشّحان كـ **"تطابق مكاني محتمل رغم اختلاف الاسم"**.

### 9.2 قياس الفروقات الهندسية واكتشاف الفجوات والتداخلات (`PostGIS Metric Engine`)
بعد مطابقة كل كيان حالي (`A`) بالكيان الوارد من المصدر (`B`) أو مقارنة مصدرين خارجيين (`B1` مقابل `B2`)، تحسب `PostgreSQL/PostGIS` تلقائياً:
- **مؤشر التطابق المساحي (`IoU / Jaccard Index`):**  
  `ST_Area(ST_Intersection(A, B)) / NULLIF(ST_Area(ST_Union(A, B)), 0)`  
  - مثلاً: `>= 0.98` = تطابق شبه تام؛ `0.85–0.97` = اختلاف حدودي متوسط (سواحل/تبسيط)؛ `< 0.85` = تعارض جوهري يستدعي المراجعة الحتمية.
- **مساحة الفرق المتماثل (`Symmetric Difference Area km²`):**  
  `ST_Area(ST_SymDifference(A, B)::geography) / 1e6` — لإظهار حجم المساحة المضافة أو المقتطعة بالكيلومتر المربع، وإنتاج مضلعين فرعيين تفاعليين للعرض على الخريطة:
  - **مناطق مضافة (`Added Area`)**: `ST_Difference(B, A)` (تظهر بالأخضر الشفاف على MapLibre).
  - **مناطق مقتطعة (`Removed Area`)**: `ST_Difference(A, B)` (تظهر بالأحمر الشفاف على MapLibre).
- **أقصى انحراف حدي (`Hausdorff Distance`):** `ST_HausdorffDistance(A::geography, B::geography)` (أو تحويل متري محلي) لاكتشاف الفروقات الموضعية الحادة حتى لو كانت المساحة الكلية متشابهة.
- **اكتشاف العيوب الطوبولوجية على مستوى الطبقة (`Layer-Wide Integrity`):**
  - **كيانات مفقودة (`Missing Entities`):** سجلات موجودة في حمولة ولم ترد في المصدر الجديد (أو العكس: كيانات جديدة ظهرت في المصدر مثل انقسام مديرية).
  - **فجوات داخلية (`Gaps`):** طرح مجموع المضلعات الفرعية من حدود الدولة/المحافظة الأم `ST_Difference(Parent, ST_Union(Children))` لاكتشاف مناطق بيضاء غير مغطاة بأي محافظة/مديرية.
  - **تداخل الجيران (`Sibling Overlaps`):** فحص أي تقاطع مساحي ذي دلالة (`ST_Area(ST_Intersection(C1, C2)) > عتبة`) بين مديريتين أو محافظتين متجاورتين.

### 9.3 ماذا يؤتمت وماذا يحتاج مراجعة بشرية؟
| مؤتمت بالكامل في الخلفية (`PostGIS` + `NetTopologySuite`) | يحتاج مراجعة وقرار المشرف البشري |
|---|---|
| استلام ملف المصدر من API، فحص `ST_IsValid` و`ST_IsValidReason`، وإصلاح الهندسة المبدئية (`ST_MakeValid` + `ST_CollectionExtract(3)`)، وتقدير عدد الأجزاء/الجزر وعدد الرؤوس (`ST_NPoints`). | اختيار المصدر الفائز عند تضارب `OCHA` و`geoBoundaries` مثلاً حول شريط حدودي أو جزيرة. |
| مطابقة الأكواد (`P-Codes`)، والأسماء المطبعة، وحساب `IoU` و`Symmetric Difference` والفجوات والتداخلات بين الأخوة. | التعامل مع كيان مفقود أو منقسم حديثاً (إنشاء سجل جديد، دمج، أو ربط يدوي عبر `Crosswalk`). |
| مقارنة النقاط الحيوية الحالية (`cities` و`logistics_hubs`) مع المسودة الجديدة لإبراز كم مدينة أو مرفق قد يخرج فجأة عن حدود محافظته إذا اعتُمِدت المسودة (`Impact Preview`!). | القرار النهائي بالاعتماد (`Approve`) أو الرفض (`Reject`) مع تدوين سبب التغيير. |

### 9.4 عرض الحدود المتنافسة على الخريطة في `AdminWeb` (`MapLibre GL`)
في لوحة المقارنة المقترحة بمركز الخرائط والحدود:
- طبقة 1: **الحدود المعتمدة حالياً** (خط صلب بلون بنفسجي هادئ أو رمادي محايد).
- طبقة 2: **مسودة المصدر المرشح (أو المصدر المتنافس `B`)** (خط متقطع بلون برتقالي/نحاسي مع شفافية تعبئة خفيفة).
- طبقة 3 (اختيارية عند المقارنة): **طبقة الفروقات (`Diff Layer`)** المولّدة في الخادم (`Added` أخضر، `Removed` أحمر)، مع أزرار تبديل الطبقات وبطاقة مقاييس بسيطة للمشرف (`نسبة التطابق 96.4% • فارق مساحة 12.8 كم² • تأثير على 0 مدن`).
- معالجة الأداء للمضلعات الضخمة: إرسال **GeoJSON مبسّط للعرض البصري فقط** (`ST_SimplifyPreserveTopology(geom, 0.0005)` أو اختيار طبقة المعاينة السريعة) في الخريطة، بينما تُحسب كل مقاييس الدقة وتُحفظ **الهندسة الأصلية الكاملة** في `PostGIS` على الخادم!

---

## 10. المحور الخامس: دورة المسودات والمراجعة والاعتماد والاستعادة (`Draft-Review-Approve Lifecycle`)

**القاعدة الذهبية المعمارية:** جلب الحدود من أي مصدر خارجي **لا يمسّ أبداً `countries.boundary_geom` أو `regions.boundary_geom` الحيين** ولا يدخل في فحوصات `PostGisSpatialValidationQuery` للطلبات والنشر قبل الاعتماد الصريح.

### 10.1 الحالات (`State Machine`) للمسودات والإصدارات
- **حالة دفعة/مسودة الجلب (`geo_boundary_draft_batches.status`):**
  1. `Fetching`: جارٍ السحب من API المصدر الخارجي في الخلفية.
  2. `ValidationFailed`: فشل هيكلي أو ترخيص غير تجاري أو هندسة فارغة.
  3. `ReadyForReview`: تم التحقق الهندسي وحساب الفروقات وتنتظر مراجعة المشرف.
  4. `Approved` / `PartiallyApproved`: تم اعتماد العناصر المختارة وترقيتها إلى الإصدارات الحية.
  5. `Rejected` / `Discarded`: تم رفض المسودة دون تعديل الإنتاج.
- **حالة سجل الإصدار المعتمد (`geo_boundary_revisions.status`):**
  - `Approved` (نسخة واحدة نشطة فقط لكل `(target_level, target_id)` عبر `Partial UNIQUE Index`).
  - `Superseded` (النسخ التاريخية السابقة — محتفظ بها كاملة للرجوع إليها).
  - `RolledBack` (وسم تتبع إضافي أو إنشاء نسخة `Approved` جديدة منسوخة عن نسخة `Superseded` قديمة للحفاظ على تسلسل تاريخي غير هدّام `Append-Only Revision Log`!).

### 10.2 مخطط التدفق الكامل من الجلب حتى الاعتماد والاستعادة (`10 Steps + Rollback`)

```mermaid
flowchart TD
    A["1-2. اختيار الدولة والمستوى الإداري والمصدر الموثوق من سجل المصادر"] --> B["3. الخلفية تجلب الحزمة من API المصدر وتحفظها في منطقة المسودات (Draft Batch)"]
    B -- "رخصة غير تجارية أو فشل اتصال" --> F1["إيقاف وتسجيل الفشل برسالة واضحة للمشرف"]
    B -- "نجح الجلب" --> C["4. فحص هندسي آلي في PostGIS (ST_IsValid / إصلاح وتكوين MultiPolygon / فحص الفراغ)"]
    C --> D["5. مطابقة الكيانات بالأكواد والأسماء (geo_source_entity_mappings + pg_trgm)"]
    D --> E["6. حساب الفروقات المكانية ضد الحدود الحالية + أثر التغيير على المدن والمرافق"]
    E --> F["7. عرض الخريطة المقارنة في مركز الخرائط والحدود (حالي مقابل مسودة + فروقات)"]
    F --> G{"8. مراجعة المشرف المختص"}
    G -- "تحتاج مصدر بديل أو مقارنة مصدر آخر" --> A
    G -- "رفض المسودة" --> R["وسم المسودة Rejected بدون مساس بالإنتاج"]
    G -- "9. اعتماد يدوي صريح" --> H["10. معاملة SQL ذرية واحدة (Transaction + rowVersion check)"]
    H --> I["تحويل الإصدار السابق إلى Superseded + إدراج Approved جديد في geo_boundary_revisions"]
    I --> J["نسخ الهندسة المعتمدة إلى countries/regions.boundary_geom + رفع CatalogVersion + AdminAuditLog"]
    J -. "عند الحاجة لاستعادة سابقة" .-> K["استعراض geo_boundary_revisions -> معاينة -> استعادة بإنشاء إصدار جديد من التاريخي"]
```

---

## 11. المحور السادس: التصور المعماري للتكامل مع النظام الحالي (`Integration Architecture`)

### 11.1 ما يُحافظ عليه كما هو دون إعادة بناء
1. جداول المرجع الأساسية (`countries`, `regions` بمستوييها وقيود `fk_regions_parent_same_country_l1`, `cities`, `districts`, `logistics_hubs`, `custom_location_suggestions`) تبقى سليمة دون كسر أي عقد في `PH01–PH09` أو `TransportRequests` أو `Marketplace` أو مزامنة `ShipperApp`.
2. أسلوب حقن البيانات المكانية عبر `NpgsqlCommand` في `PostGisSpatialValidationQuery`، وعدم تحميل `boundary_geom` في قوائم `DTO` أو `PublicGeographySyncService`.
3. `geo_import_batches` يُستثمر كسجل إسناد وتدقيق للدفعات المعتمدة عبر ربطه بـ `source_id` (اختياري مرجعياً) دون حذف سجل الاستيرادات الثلاثة القائمة (`OCHA_HDX`, `GeoBoundaries`).
4. مكتبة `MapLibre GL` (`6.22.0`) في `AdminWeb` وإطار `NetTopologySuite` (`10.0.0`) في الخلفية.

### 11.2 ما يحتاج تطويراً وإضافة في الخلفية والواجهة
1. **تقسيم الأدوار التقنية (الخادم مقابل المتصفح):**
   - **إلغاء جلب الحدود من المتصفح (`AdminWeb`)**: ملف `boundaryLookupService.ts` الذي يجلب من `geoboundaries.org` و`Nominatim` مباشرة في المتصفح يُستبدل بطلبات لـ **الخلفية (`Hamoola-Backend`)**. الجلب من الخلفية يحمي من CORS، يمنع انقضاء المهلة، يوحّد التطبيع وفحص `PostGIS`، ويتيح معالجة ملفات ZIP/GeoJSON الكبيرة (`3.3 MB` في `cod-ab-yem`!) بكفاءة قبل أن تصل للمتصفح نسخة خفيفة مبسطة للمعاينة.
2. **الأدوات والمكتبات مفتوحة المصدر المقترحة من واقع فحص GitHub:**
   - **لجلب HDX:** استهلاك **HDX CKAN API** مباشرة عبر `HttpClient` في .NET مع `System.IO.Compression.ZipArchive` لقراءة `.geojson.zip` (لا يلزم حزمة Python في وقت التشغيل، ويمكن الاستعانة بنمط `OCHA-DAP/hdx-python-api` أو سكريبتات الصيانة عند التحضير الدفعي).
   - **للخلفية (.NET 10):** لدينا بالفعل `Npgsql.EntityFrameworkCore.PostgreSQL.NetTopologySuite` (`v10.0.0`، وبداخله `NetTopologySuite` المعيارية!). ولا يُحتاج إلى حزم إضافية ثقيلة في الخلفية إلا إذا لزم قارئ `NetTopologySuite.IO.GeoJSON4STJ` — أو الاعتماد على `PostGIS ST_GeomFromGeoJSON / ST_AsGeoJSON` مباشرة كما هو متبع بنجاح في `PostGisSpatialValidationQuery.cs`.
   - **للواجهة (`AdminWeb`):** عدم استخدام `mapbox/geojsonhint` (مؤرشَف منذ مايو 2024!). إذا احتجنا لاحقاً لتحقق خفيف في المتصفح نلجأ إلى `@placemarkio/check-geojson` (اختياري؛ لأن الاستيراد في التصميم الجديد قادم من الخلفية، والتحقق الرئيسي يجري في `PostGIS`)؛ وإذا أضيف تحليل هندسي سريع في الواجهة فحزمة `@turf/turf` (`v7.5.1`) معيارية (`MIT`). وكل حزمة مستقبلية تخضع لبوابة الموافقة `Rule 07`.
   - **لتحضير بيانات Overture Places مستقبلاً (إن تقرر):** استخدام أداة سطر أوامر/وظيفة خلفية عبر `DuckDB` (`INSTALL httpfs; INSTALL spatial;`) للاستعلام عن `s3://overturemaps-us-west-2/release/.../theme=places/` حسب مربع إحاطة الدولة (`bbox`) دون تحميل تيرابايت كاملة!
3. **الصلاحيات وسجل التدقيق (`Security & Audit`):**
   - العمليات الحساسة (`تشغيل الجلب`، `اعتماد حدود جديدة`، `استعادة إصدار سابق`، `تعديل سجل المصادر`) تُقيّد صراحة بصلاحيات `SuperAdmin` وOperations `Admin` (مع ربط Group-level `.RequireAuthorization()`).
   - كل اعتماد أو استعادة يسجل صفاً في `admin_audit_log` متضمناً: معرف الدفعة، رقم الإصدار السابق والجديد، سبب الاعتماد/التراجع، ومصدر البيانات وترخيصها.
4. **مرونة المستويات المتعددة للدول المستقبلية (`Multi-Country Level Extensibility`):**
   - تبقى `regions` في الإصدار الأول بدعم `L1` و`L2` للحفاظ على استقرار العقود الحالية.
   - في `geo_source_coverage_rules`, يُعرّف المستوى بالرتبة الحقيقية في المصدر (`ADM0..ADM4`) ويُربط بكائن حمولة المستهدف (`target_hamoola_scope`)؛ وإذا ظهرت دولة تتطلب `L3` إداري بمضلعات مستقلة مستقبلاً، يكون التعديل محصوراً في توسيع قيد `chk_regions_level_hierarchy` وإضافة عمود/جدول مسميات المستويات للدولة دون أي إعادة تصميم لمنظومة المصادر والمسودات!

*(ملاحظة إضافية حول رفع الملفات يدوياً: التزاماً بـ `§5`، يركز هذا التصميم على الجلب الآلي الممنهج من المصادر الخارجية، مع بقاء تصميم حوض المسودات `geo_boundary_draft_batches` مرناً لقبول "مسودة مصدر محلي" في مرحلة مستقبلية لاحقة فقط إذا قُرّر دعم رفع الملفات لاحقاً.)*

---

## 12. المخاطر والقيود والاعتماديات (`Risks, Limitations & Dependencies`)

| البند | النوع | الوصف والأثر | خطة التخفيف الموصى بها |
|---|---|---|---|
| **1. عدوى ترخيص `ODbL 1.0`** | خطر قانوني/تجاري | خلط مضلعات أو أماكن `OSM` في جدول المرجع العام مع شحنات/بيانات حمولة قد يفرض التزام `Share-Alike`. | فصل `geo_sources` عبر وسم `has_share_alike`، تفضيل `OCHA CC BY-IGO` و`GeoNames CC BY 4.0` و`Overture Places CDLA 2.0` للإنتاج، وحصر `OSM` للمقارنة البصرية/الاقتراح ما لم تُعزل طبقته قانونياً. |
| **2. تجمّد/انقطاع بوابات خارجية** | اعتمادية خارجية | بوابة `NGA WPI` تحت الصيانة الآن، و`UN/LOCODE` خلف Cloudflare `403`، و`Nominatim` يجهض عند `3.5s`. | تصميم محوّل جلب في الخلفية (`Adapters`) مع تخزين الكود المرجعي محلياً وعزل فشل أي مصدر ثانوي دون تعطيل النظام. |
| **3. غياب `ADM3` لليمن في COD-AB** | فجوة بيانات وطنية | حزمة `OCHA cod-ab-yem` الرسمية تحذف مستوى العُزل لعدم اكتماله في CSO. | إبقاء العُزل والأحياء ضمن `districts` بنقاط اختيارية ومراجعة المشرفين ومقترحات الشاحنين، دون الوعد بمضلعات شاملة غير موجودة. |
| **4. بطء المتصفح مع المضلعات التفصيلية** | خطر أداء UI | ملف اليمن الكامل قد يتجاوز عدة ميجابايت برؤوس كثيفة جداً للجزر والسواحل. | تخزين الهندسة الدقيقة في `PostGIS` فقط، وإرسال نسخة مبسطة عبر `ST_SimplifyPreserveTopology` لمعاينة الخريطة في `AdminWeb`. |
| **5. سقوط المواءمة عند تحديث الاسم** | خطر تكامل بيانات | فقدان `adm1_pcode`/`adm2_pcode` في البذر القديم يصعّب تحديث حدود اليمن آلياً. | خطوة ترحيل/تعبئة أولية لـ `geo_source_entity_mappings` لـ `358` كياناً يمنياً + `20` كياناً سعودياً/إماراتياً من `import_geo_boundaries.py`. |

---

## 13. القرارات التي تحتاج إلى موافقة مالك المشروع (`Decisions Pending Owner Sign-Off`)

1. **اعتماد مصفوفة المصادر الافتراضية لليمن:** هل توافق على اعتماد **`OCHA / HDX COD-AB`** مصدراً أساسياً وحيداً لحدود اليمن (`ADM0/1/2`)، وحصر `geoBoundaries` و`OSM` في دور المقارنة الثانوية (`SecondaryComparison`) لمنع تداخل رخصة `ODbL` وقدم بيانات `2017`؟
2. **سياسة التعامل مع بيانات `ODbL 1.0` (`OSM` / `HOTOSM`):** عند عدم توفر مصدر غير `ODbL` لدولة مستقبلية أو لمرفق مثل **المنافذ البرية اليمنية**، هل تقبل سياسة حمولة بـ **(أ — الموصى به)** استخدام `OSM` كمرجع استكشافي/مقارنة بصرية مع تسجيل إحداثيات وأوصاف محققة إدارياً ومستقلة، أم **(ب)** حفظ مضلعات/بيانات `ODbL` مباشرة مع التزام المنصة بمتطلبات النسبة والمشاركة بالمثل (`ODbL`)؟
3. **جداول المنظومة الجديدة داخل `administration`:** هل تعتمد هيكلة الجداول الأربعة التكميلية:
   `geo_sources` + `geo_source_coverage_rules` + `geo_source_entity_mappings` + `(geo_boundary_draft_batches/items + geo_boundary_revisions)`؟
4. **أولوية معالجة `geo_import_batches` الحالية:** هل نُبقي `geo_import_batches` للمراجع التاريخية المعتمدة ونربطه بـ `source_id`، مع تعبئة `geo_source_entity_mappings` لليمن والسعودية والإمارات كبوابة قبل أول تشغيل آلي للتحديث؟
5. **نطاق مصادر المرافق اللوجستية (`Ports`, `BorderCrossings`, `IndustrialZones`):** هل نعتمد مزيج **`OCHA Ports` + `GeoNames CC BY 4.0` + `Overture Maps Places CDLA 2.0` + `UN/LOCODE`** مع المراجعة اليدوية للمنافذ البرية؟

---

## 14. خطة تنفيذ مرحلية مقترحة بعد الاعتماد (`Proposed Phased Implementation Plan — Not Executed`)

1. **المرحلة الأولى — التأسيس في قاعدة البيانات والبذر المرجعي:**
   - تصميم وإنشاء Migration لـ `geo_sources`، `geo_source_coverage_rules`، `geo_source_entity_mappings`، وجداول المسودات والإصدارات `geo_boundary_draft_batches/items` و`geo_boundary_revisions`.
   - بذر سجل المصادر الرسمي (إدخال `OCHA_HDX`, `GeoBoundaries`, `NaturalEarth`, `GeoNames`, `OverturePlaces`, `OSM_Compare`, وتعليم `GADM` كـ `Blocked` تجارياً).
   - استرجاع وحفظ `P-Codes` و`shapeISO` لـ 380 وحدة قائمة (اليمن/السعودية/الإمارات) في `geo_source_entity_mappings` وإدراج النسخة الأولى الحالية في `geo_boundary_revisions` كـ `Approved (v1)` حتى تكون قابلة للمقارنة والاستعادة من اليوم الأول.
2. **المرحلة الثانية — محرك الجلب والمقارنة في الخلفية (`Hamoola.Modules.Administration`):**
   - بناء موصلات الخلفية (`HDX CKAN Adapter` للـ `cod-ab-yem`، و`GeoBoundaries v6 Adapter`) بدلاً من الجلب عبر المتصفح في `boundaryLookupService.ts`.
   - بناء خدمة المطابقة والمقارنة في `PostGIS` (`pg_trgm + arabic_normalize + ST_SymDifference + IoU + Sibling Overlaps + Impact on Cities/Hubs`).
   - بناء نقاط النهاية الإدارية: إدارة سجل المصادر، بدء جلب مسودة، عرض الفروقات والهندسة المبسطة، اعتماد يدوي بـ `Transaction + rowVersion`، واستعادة إصدار سابق.
   - إضافة اختبارات تكاملية على `PostgreSQL/PostGIS` (`Clean Test DB Gate`).
3. **المرحلة الثالثة — واجهة مركز الخرائط والحدود وسجل المصادر في `AdminWeb`:**
   - إضافة شاشة إدارة المصادر والقواعد لكل دولة ومستوى إداري.
   - تحديث مركز الخرائط والحدود لعرض المسودة مقابل الحدود المعتمدة، وطبقات الفروقات (إضافة/اقتطاع)، وإظهار مقاييس التطابق والترخيص، وإزالة الجلب المباشر والحفظ التلقائي للحدود نهائياً من نوافذ الإنشاء.
4. **المرحلة الرابعة — التوسع إلى مسارات الأماكن والمرافق ودول إضافية:**
   - إضافة موصل استيراد واقتراح مسودات الأماكن/المرافق (`GeoNames YE.zip` + `OCHA Ports` + `Overture Places`) لفرزها ومراجعتها قبل إدخالها لـ `cities`/`logistics_hubs`.
   - فتح التوسع لدول الخليج والمنطقة عبر إضافة قواعد تغطية لها في `geo_source_coverage_rules` (واستيعاب أي مستوى إداري إضافي عند الحاجة).

---

## ملحق الروابط الرسمية وتاريخ التحقق (`2026-12-18`)

- **OCHA / HDX — Yemen Subnational Administrative Boundaries (`cod-ab-yem`):**
  - صفحة الحزمة: https://data.humdata.org/dataset/cod-ab-yem
  - واجهة CKAN API: https://data.humdata.org/api/3/action/package_show?id=cod-ab-yem
  - رخصة CC BY 3.0 IGO: https://creativecommons.org/licenses/by/3.0/igo/
  - دليل تراخيص HDX: https://docs.humdata.org/about/data-licenses
- **geoBoundaries (`wmgeolab/geoBoundaries`):**
  - الموقع الرسمي: https://www.geoboundaries.org/
  - مستودع GitHub: https://github.com/wmgeolab/geoBoundaries
  - واجهة API للتحقق من اليمن: https://www.geoboundaries.org/api/current/gbOpen/YEM/ALL/
- **OpenStreetMap / Geofabrik / HOTOSM:**
  - مستخرج اليمن اليومي (`Geofabrik`): https://download.geofabrik.de/asia/yemen/index.html
  - حدود OSM: https://osm-boundaries.com/
  - وسم المستويات في اليمن: https://wiki.openstreetmap.org/wiki/Tag:boundary%3Dadministrative
  - ترخيص ODbL 1.0: https://opendatacommons.org/licenses/odbl/summary/
  - HOTOSM Yemen Populated Places (HDX): https://data.humdata.org/dataset/hotosm_yem_populated_places
  - HOTOSM Yemen Sea Ports (HDX): https://data.humdata.org/dataset/hotosm_yem_sea_ports
  - OCHA Yemen Airports & Seaports (HDX): https://data.humdata.org/dataset/yemen-airports-and-seaports
- **Overture Maps Foundation:**
  - فهرس STAC (`2026-12-16.0`): https://stac.overturemaps.org/catalog.json
  - المستودعات والوثائق الرسمية على GitHub: https://github.com/OvertureMaps/data | https://github.com/OvertureMaps/schema | https://github.com/OvertureMaps/docs
- **GeoNames / Natural Earth / GADM / UN/LOCODE / NGA WPI:**
  - GeoNames (CC BY 4.0) ومستودع التصدير (`YE.zip`): https://www.geonames.org/about.html | https://download.geonames.org/export/dump/
  - Natural Earth (Public Domain): https://www.naturalearthdata.com/about/terms-of-use/ | https://github.com/nvkelso/natural-earth-vector
  - GADM License (Non-Commercial Only): https://gadm.org/license.html
  - UN/LOCODE (`YE` — Cloudflare 403 أثناء الفحص): https://unece.org/trade/cefact/unlocode-code-list-country-and-territory
  - NGA World Port Index (تحت الصيانة وقت الفحص): https://msi.nga.mil/Publications/WPI
- **أدوات ومكتبات مفتوحة المصدر على GitHub مفحوصة (`2026-12-18`):**
  - `OCHA-DAP/hdx-python-api` (`MIT`, `v6.8.0`): https://github.com/OCHA-DAP/hdx-python-api
  - `mbloch/mapshaper` (`MPL-2.0`, `v0.8.23`): https://github.com/mbloch/mapshaper
  - `Turfjs/turf` (`MIT`, `v7.5.1`): https://github.com/Turfjs/turf
  - `placemark/check-geojson` (`MIT`, `v0.1.14` — بديل `mapbox/geojsonhint` المؤرشف): https://github.com/placemark/check-geojson
  - `NetTopologySuite/NetTopologySuite` (`v2.6.0` في المنظومة العامة / `10.0.0` مع Npgsql): https://github.com/NetTopologySuite/NetTopologySuite
