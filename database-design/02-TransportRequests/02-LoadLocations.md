# مواصفة الجدول المركزي: `transport_requests.load_locations` (`LoadLocations`)

> **الحالة:** معتمد (`APPROVED` — تم تفكيك الأعمدة المدمجة وحسم قرارات `/grill-me`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md)  
> **جدول الجذر المرتبط:** [01-Loads.md](./01-Loads.md) (`transport_requests.loads`)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الخاصية | القيمة |
|---|---|
| **الاسم المنطقي (`C# Entity`)** | `LoadLocation` |
| **الاسم الفيزيائي (`PostgreSQL`)** | `transport_requests.load_locations` |
| **الموديول المالك (`Bounded Context`)** | `TransportRequests` |
| **الدور في الـ `Aggregate`** | كيان تابع لـ `Load` (`Child Entity`) — يوحّد محطات التحميل والتفريغ ويمثل البنية الموحدة للرحلات المباشرة (`2` محطة) والمتعددة التوقفات (`Multi-Stop`) دون الحاجة لجدول منفصل. |
| **تصنيف الجدول** | `Transactional Child Entity (Geo-Enabled via PostGIS)` |
| **عدد الأعمدة** | **21 عموداً** *(تضم `LogisticsHubId` لربط المرافق اللوجستية العامة + `LocationPoint`, `CoordinatePrecision`, `FacilityName`)* |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionary` — عمود لكل صف)

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# / EF Core Type` | `Nullable` | `Default` | من يولده | قابلية التعديل | الخصوصية | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|---|---|
| **1** | `LoadLocationId` | `load_location_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | Backend (`UUIDv7`) / DB | `Immutable` | `PublicMarket` | هوية المحطة (`PK`) لربطها لاحقاً بـ `TripStops` وسندات `e-POD`. |
| **2** | `LoadId` | `load_id` | `uuid` | `Guid` | `NOT NULL` | — | Backend | `Immutable` | `PublicMarket` | رابط الشحنة (`FK -> transport_requests.loads`). |
| **3** | `LocationType` | `location_type` | `text` | `LoadLocationType` (enum) | `NOT NULL` | — | User / Backend | `DraftOrPreAward` | `PublicMarket` | نوع المحطة: `Pickup` (نقطة تحميل) أو `Dropoff` (نقطة تفريغ). |
| **4** | `SequenceOrder` | `sequence_order` | `integer` | `int` | `NOT NULL` | — | User / Backend | `DraftOrPreAward` | `PublicMarket` | ترتيب المحطة في المسار (`>= 1`، `UNIQUE(LoadId, SequenceOrder)`). للشاحن الفرد محطتان فقط (`1` تحميل ← `2` تفريغ). |
| **5** | `RegionId` | `region_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User / Reverse Geo | `DraftOrPreAward` | `PublicMarket` | المحافظة (`FK -> administration.regions`) — إلزامي عند النشر؛ ثابتة للتسعير الإقليمي وتوجيه السائقين. |
| **6** | `CityId` | `city_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User / Reverse Geo | `DraftOrPreAward` | `PublicMarket` | المدينة/التجمع السكاني (`FK -> administration.cities` أو صف «أخرى» في المحافظة) — اختياري إذا رُبطت المحطة مباشرة بمرفق لوجستي (`LogisticsHubId`). |
| **7** | `LogisticsHubId` | `logistics_hub_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User / Reverse Geo | `DraftOrPreAward` | `PublicMarket` | المرفق اللوجستي العام (`FK -> administration.logistics_hubs` — ميناء، منفذ حدودي، منطقة صناعية)؛ يظهر في بطاقة السوق بينما يبقى `FacilityName` محجوباً لاسم منشأة الحساب الخاصة. |
| **8** | `CustomCityName` | `custom_city_name` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | اسم المدينة/المديرية المخصصة؛ يُملأ إجبارياً فقط عند اختيار صف «مدينة/مديرية أخرى». |
| **9** | `DistrictId` | `district_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User / Reverse Geo | `DraftOrPreAward` | `PublicMarket` | الحي أو العُزلة الفرعية (`FK -> administration.districts`) داخل المدينة (اختياري). |
| **10** | `CustomDistrictName` | `custom_district_name` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | اسم الحي/القرية/المشروع المخصص عند اختيار «حي/منطقة أخرى» أو مدينة مخصصة. |
| **10** | `Latitude` | `latitude` | `numeric(9,6)` | `decimal?` | `NULL` | `NULL` | MapLibre Pin / City Center | `DraftOrPreAward` | `PostEscrow` | خط العرض (`-90` إلى `+90`)؛ إلزامي عند النشر (من الدبوس أو مركز المدينة) ومحجوب عن السائقين حتى `100% Escrow`. |
| **11** | `Longitude` | `longitude` | `numeric(9,6)` | `decimal?` | `NULL` | `NULL` | MapLibre Pin / City Center | `DraftOrPreAward` | `PostEscrow` | خط الطول (`-180` إلى `+180`)؛ إلزامي ومقترن دائماً مع `Latitude` ومحجوب حتى `100% Escrow`. |
| **12** | `LocationPoint` | `location_point` | `geography(Point,4326)` | `NetTopologySuite.Geometries.Point?` | `NULL` | `NULL` | DB Trigger من `(Lon, Lat)` | `SystemDerived` | `PostEscrow` | نقطة **`PostGIS`** لرادار الشحنات القريبة وبحث رحلات العودة (`GIST`)؛ تُحجب إحداثياتها عن العرض قبل الضمان. |
| **13** | `CoordinatePrecision` | `coordinate_precision` | `text` | `CoordinatePrecision?` (enum) | `NULL` | `NULL` | App / Backend | `DraftOrPreAward` | `Internal` | دقة الإحداثيات: `ExactPin` (حرّك المستخدم الدبوس بدقة) أو `CityCenterApprox` (تأكيد مركز المدينة/المديرية تقريبياً). يضبط سلوك السياج الجغرافي لاحقاً. |
| **14** | `FacilityName` | `facility_name` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PostEscrow` | اسم المنشأة/المصنع/المستودع/الميناء (اختياري؛ مفيد للتاجر والبوليصة ومخفي في السوق قبل الضمان). |
| **15** | `AddressLine` | `address_line` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PostEscrow` | العنوان التفصيلي للموقع — **إلزامي عند النشر** ومحجوب تماماً قبل اكتمال الضمان المالي. |
| **16** | `LocationLandmarkNotes` | `location_landmark_notes` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PostEscrow` | معلم بارز أو وصف البوابة (اختياري، مثل *«بوابة المستودع الخلفية مقابل جولة المصباحي»*)، محجوب قبل الضمان. |
| **17** | `WindowStartUtc` | `window_start_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | User / Backend | `DraftOrPreAward` | `PublicMarket` | بداية نافذة الوصول/العمل الخاصة بهذه المحطة (**مصدر الحقيقة الأصلي**، ويُنسخ لأول تحميل إلى `Loads.PickupWindowStartUtc`). |
| **18** | `WindowEndUtc` | `window_end_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | User / Backend | `DraftOrPreAward` | `PublicMarket` | نهاية نافذة الوصول/العمل (`>= WindowStartUtc`)؛ يُنسخ لأول تحميل وآخر تفريغ إلى ملخص `Loads`. |
| **19** | `ContactName` | `contact_name` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PostEscrow` | اسم المسؤول الميداني (أمين المخزن/المستلم) — **إلزامي عند النشر** ومحجوب قبل الضمان المالي. |
| **20** | `ContactPhone` | `contact_phone` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PostEscrow` | جوال المسؤول الميداني (يُفضّل تطبيعه بصيغة دولية `E.164`) — **إلزامي عند النشر** ومحجوب تماماً قبل الضمان المالي. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **المفتاح الأساسي (`PK`):** `pk_load_locations` على `load_location_id`.
* **المفاتيح الخارجية (`FKs`):**
  * `fk_load_locations_load`: `load_id` ← `transport_requests.loads(load_id)` — **`ON DELETE CASCADE`** *(يُنفذ عند `Hard Delete` لمسودة لم تُنشر أبداً)*.
  * `fk_load_locations_region`: `region_id` ← `administration.regions(region_id)` — **`ON DELETE RESTRICT`** (`ADR-DB-001`).
  * `fk_load_locations_city`: `city_id` ← `administration.cities(city_id)` — **`ON DELETE RESTRICT`** (`ADR-DB-001`).
  * `fk_load_locations_logistics_hub`: `logistics_hub_id` ← `administration.logistics_hubs(hub_id)` — **`ON DELETE RESTRICT`** (`ADR-DB-001`).
  * `fk_load_locations_district`: `district_id` ← `administration.districts(district_id)` — **`ON DELETE RESTRICT`** (`ADR-DB-001`).
* **قيود التفرد (`Unique Constraints`):**
  * `uq_load_locations_load_sequence`: `UNIQUE (load_id, sequence_order)`.
* **قيود التحقق (`CHECK Constraints`):**
  * `chk_load_locations_type`: `location_type IN ('Pickup', 'Dropoff')`.
  * `chk_load_locations_sequence`: `sequence_order >= 1`.
  * `chk_load_locations_coord_precision`: `coordinate_precision IS NULL OR coordinate_precision IN ('ExactPin', 'CityCenterApprox')`.
  * `chk_load_locations_lat_lon_pair`: إما أن تكون `(latitude, longitude, coordinate_precision)` كلها `NULL` معاً، أو كلها `NOT NULL` مع تحقق النطاق `latitude BETWEEN -90 AND 90` و`longitude BETWEEN -180 AND 180`.
  * `chk_load_locations_windows`: `window_start_utc IS NULL OR window_end_utc IS NULL OR window_end_utc >= window_start_utc`.

---

## 4. العلاقات والكاردينالية (`Relationships & Aggregate Boundaries`)

* **`Loads` (`1`) ──▶ `LoadLocations` (`N`):** كل شحنة في مسودة أو حالة نشر تملك محطات تحميل وتفريغ مرتبة بـ `SequenceOrder`. لا يُنشأ أو يُعدّل `LoadLocation` منفرداً خارج جذر `Load`.
* **`LoadLocations` (`1`) ──▶ `LoadItems` (`N`):** مرجع اختياري (`PickupLocationId` / `DropoffLocationId`) يبقى `NULL` في الرحلات المباشرة (`v1`) ويُفعّل في `Multi-Stop` لتحديد في أي محطة يُحمَّل أو يُفرَّغ كل صنف.
* **`LoadLocations` (`1`) ──▶ `Execution.TripStops` (`N`):** مرجع منطقي (دون Cross-Schema FK) لنسخ المحطات عند إنشاء الرحلة بعد الترسية والضمان المالي.

---

## 5. الفهارس (`Indexes`) وأنماط الاستعلام

| اسم الفهرس | الأعمدة والشرط | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `uq_load_locations_load_sequence` | `(load_id, sequence_order)` | `UNIQUE B-Tree` | جلب محطات الشحنة مرتبة من نقطة الانطلاق إلى الوصول ومنع تضارب الترتيب |
| `ix_load_locations_city_type` | `(city_id, location_type, load_id) WHERE city_id IS NOT NULL` | `Partial B-Tree` | فلترة الشحنات في السوق حسب مدينة التحميل أو مدينة التفريغ |
| `ix_load_locations_hub_type` | `(logistics_hub_id, location_type, load_id) WHERE logistics_hub_id IS NOT NULL` | `Partial B-Tree` | فلترة الشحنات في السوق حسب المرفق اللوجستي العام |
| `ix_load_locations_region_type` | `(region_id, location_type, load_id) WHERE region_id IS NOT NULL` | `Partial B-Tree` | التسعير الإقليمي والبحث على مستوى المحافظة |
| `ix_load_locations_geog` | `(location_point) WHERE location_point IS NOT NULL` | `Partial GIST (PostGIS)` | رادار السائقين القريبين (`ST_DWithin`) واقتراح رحلات العودة (`Backhaul`) |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| تزامن `location_point` (`PostGIS`) مع `(latitude, longitude)` | **PostgreSQL (`BEFORE INSERT OR UPDATE Trigger`)** | يمنع أي تعارض بين الإحداثيات الرقمية وعمود `PostGIS` مهما كان مصدر التعديل. |
| تفرد ترتيب المحطات والنطاق الجغرافي واقتران `(Lat, Lon, Precision)` | **PostgreSQL (`UNIQUE` / `CHECK`)** | حماية ذرية داخل القاعدة. |
| قواعد جاهزية المحطات عند النشر (`PH02-F01`) | **.NET / EF Core (`Publish Validator`)** | التحقق قبل تغيير `LoadStatus` إلى `Published` من: وجود `>= 2` محطات، أول محطة `Pickup` وآخر محطة `Dropoff`، قصر الشاحن الفرد على `2` محطة فقط، اكتمال `RegionId`, `CityId`, `AddressLine`, `Latitude/Longitude`, `ContactName`, `ContactPhone`، وإلزامية `CustomCityName` عند اختيار صف «أخرى». |
| مزامنة ملخص التواريخ إلى `Loads` وتصفير `route_computed_at_utc` | **.NET / EF Core (`Command Handler`)** | عند أي تعديل في `LoadLocations`: ينسخ `WindowStart/End` لأول `Pickup` وآخر `Dropoff` إلى `Loads` ويصفر `Loads.RouteComputedAtUtc` لإعادة حساب المسار. |
| حجب الموقع الدقيق وجهات الاتصال قبل الضمان (`PostEscrow`) | **.NET / EF Core (`DTO Projections`)** | استعلامات السوق للسائقين قبل `EscrowFunded` تُرجع فقط `Region/City/District` والنوافذ الزمنية وتُسقط `Latitude/Longitude`, `LocationPoint`, `FacilityName`, `AddressLine`, `ContactName`, `ContactPhone`. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

> **الرموز:** `R` قراءة • `W` إنشاء/تعديل • `M` **محجوب (`Masked`)** • `—` غير متاح.

| المرحلة | الحقول | `Shipper App` (فرد/تاجر) | `Shipper Web` (تاجر) | `Partner Web` (`Outbound`) | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|---|
| **PH01: الإنشاء والمسودة** | `LocationType`, `SequenceOrder` | `R/W` (ثابت 2 محطات للفرد) | `R/W` (مهيأ لـ `Multi-Stop`) | `R/W` (مهيأ لـ `Multi-Stop`) | `—` | `R` |
| **PH01: الإنشاء والمسودة** | `Region/City/District/Custom*`, `FacilityName`, `Address`, `Contacts`, `Pin` | `R/W` | `R/W` | `R/W` | `—` | `R` |
| **PH03–PH04: السوق والترسية** | `RegionId`, `CityId`, `CustomCityName`, `DistrictId`, `WindowStart/End` | `R` (المالك) | `R` (المالك) | `R` (المالك/المنافس) | `R` (بطاقة السوق) | `R` |
| **PH03–PH04: قبل الضمان** | `Latitude`, `Longitude`, `LocationPoint`, `FacilityName`, `AddressLine`, `ContactName`, `ContactPhone` | `R` (المالك) | `R` (المالك) | `R` (المالك) | **`M` (محجوب 100%)** | `R` |
| **PH05–PH08: بعد الضمان (`EscrowFunded`)** | الإحداثيات، العنوان، `FacilityName`، وبيانات أمين المخزن | `R` | `R` | `R` | `R` (للسائق المسند/الفائز فقط، مع تنبيه `CoordinatePrecision`) | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

```sql
CREATE TABLE transport_requests.load_locations (
    load_location_id        uuid                    NOT NULL DEFAULT gen_random_uuid(),
    load_id                 uuid                    NOT NULL,
    location_type           text                    NOT NULL,
    sequence_order          integer                 NOT NULL,

    -- Geographic Catalog & Custom Fallbacks
    region_id               uuid                    NULL,
    city_id                 uuid                    NULL,
    logistics_hub_id        uuid                    NULL,
    custom_city_name        text                    NULL,
    district_id             uuid                    NULL,
    custom_district_name    text                    NULL,

    -- Coordinates & PostGIS Point
    latitude                numeric(9,6)            NULL,
    longitude               numeric(9,6)            NULL,
    location_point          geography(Point, 4326)  NULL,
    coordinate_precision    text                    NULL,

    -- Facility & Address Details (Post-Escrow Masked)
    facility_name           text                    NULL,
    address_line            text                    NULL,
    location_landmark_notes text                    NULL,

    -- Station Time Windows (Source of Truth)
    window_start_utc        timestamptz             NULL,
    window_end_utc          timestamptz             NULL,

    -- On-Site Contact (Post-Escrow Masked)
    contact_name            text                    NULL,
    contact_phone           text                    NULL,

    CONSTRAINT pk_load_locations PRIMARY KEY (load_location_id),

    CONSTRAINT fk_load_locations_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE CASCADE,
    CONSTRAINT fk_load_locations_region FOREIGN KEY (region_id)
        REFERENCES administration.regions (region_id) ON DELETE RESTRICT,
    CONSTRAINT fk_load_locations_city FOREIGN KEY (city_id)
        REFERENCES administration.cities (city_id) ON DELETE RESTRICT,
    CONSTRAINT fk_load_locations_logistics_hub FOREIGN KEY (logistics_hub_id)
        REFERENCES administration.logistics_hubs (hub_id) ON DELETE RESTRICT,
    CONSTRAINT fk_load_locations_district FOREIGN KEY (district_id)
        REFERENCES administration.districts (district_id) ON DELETE RESTRICT,

    CONSTRAINT uq_load_locations_load_sequence UNIQUE (load_id, sequence_order),

    CONSTRAINT chk_load_locations_type CHECK (location_type IN ('Pickup', 'Dropoff')),
    CONSTRAINT chk_load_locations_sequence CHECK (sequence_order >= 1),
    CONSTRAINT chk_load_locations_coord_precision CHECK (
        coordinate_precision IS NULL OR coordinate_precision IN ('ExactPin', 'CityCenterApprox')
    ),
    CONSTRAINT chk_load_locations_lat_lon_pair CHECK (
        (latitude IS NULL AND longitude IS NULL AND coordinate_precision IS NULL)
        OR
        (
            latitude IS NOT NULL AND longitude IS NOT NULL AND coordinate_precision IS NOT NULL
            AND latitude BETWEEN -90 AND 90
            AND longitude BETWEEN -180 AND 180
        )
    ),
    CONSTRAINT chk_load_locations_windows CHECK (
        window_start_utc IS NULL OR window_end_utc IS NULL OR window_end_utc >= window_start_utc
    )
);

-- Trigger to keep PostGIS location_point synchronized with (longitude, latitude)
CREATE OR REPLACE FUNCTION transport_requests.fn_sync_load_location_point()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.latitude IS NULL OR NEW.longitude IS NULL THEN
        NEW.location_point := NULL;
    ELSE
        NEW.location_point := ST_SetSRID(
            ST_MakePoint(NEW.longitude::double precision, NEW.latitude::double precision),
            4326
        )::geography;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_load_locations_sync_point
    BEFORE INSERT OR UPDATE OF latitude, longitude ON transport_requests.load_locations
    FOR EACH ROW
    EXECUTE FUNCTION transport_requests.fn_sync_load_location_point();

-- Indexes
CREATE INDEX ix_load_locations_city_type
    ON transport_requests.load_locations (city_id, location_type, load_id)
    WHERE city_id IS NOT NULL;

CREATE INDEX ix_load_locations_hub_type
    ON transport_requests.load_locations (logistics_hub_id, location_type, load_id)
    WHERE logistics_hub_id IS NOT NULL;

CREATE INDEX ix_load_locations_region_type
    ON transport_requests.load_locations (region_id, location_type, load_id)
    WHERE region_id IS NOT NULL;

CREATE INDEX ix_load_locations_geog
    ON transport_requests.load_locations USING GIST (location_point)
    WHERE location_point IS NOT NULL;
```
