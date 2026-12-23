# مواصفة الجدول المركزي: `transport_requests.load_items` (`LoadItems`)

> **الحالة:** معتمد (`APPROVED` — تم استكمال قرارات `/grill-me`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md)  
> **جدول الجذر المرتبط:** [01-Loads.md](./01-Loads.md) (`transport_requests.loads`) • [02-LoadLocations.md](./02-LoadLocations.md)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الخاصية | القيمة |
|---|---|
| **الاسم المنطقي (`C# Entity`)** | `LoadItem` |
| **الاسم الفيزيائي (`PostgreSQL`)** | `transport_requests.load_items` |
| **الموديول المالك (`Bounded Context`)** | `TransportRequests` |
| **الدور في الـ `Aggregate`** | كيان تابع لـ `Load` (`Child Entity`, `1:N`) — يوثّق أصناف البضاعة وكمياتها ووحدات التعبئة والأوزان والأبعاد وقابلية التكديس. |
| **تصنيف الجدول** | `Transactional Child Entity` |
| **عدد الأعمدة** | **17 عموداً** (11 عموداً من القاموس الأساسي المعتمد + 6 أعمدة معتمدة: `PickupLocationId`, `DropoffLocationId`, `LengthCm`, `WidthCm`, `HeightCm`, `IsStackable`) |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionary` — عمود لكل صف)

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# / EF Core Type` | `Nullable` | `Default` | من يولده | قابلية التعديل | الخصوصية | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|---|---|
| **1** | `LoadItemId` | `load_item_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | Backend (`UUIDv7`) / DB | `Immutable` | `PublicMarket` | هوية الصنف الرسمية (`PK`) مستقل عن `LocalItemId` في الهاتف. |
| **2** | `LoadId` | `load_id` | `uuid` | `Guid` | `NOT NULL` | — | Backend | `Immutable` | `PublicMarket` | رابط الشحنة (`FK -> transport_requests.loads`). |
| **3** | `ItemOrder` | `item_order` | `integer` | `int` | `NOT NULL` | — | Backend / User | `DraftOrPreAward` | `PublicMarket` | ترتيب الصنف (`>= 1`، `UNIQUE(LoadId, ItemOrder)`). عند حذف صنف لا يُعاد ترقيم بقية الأصناف تلقائياً. |
| **4** | `PickupLocationId` | `pickup_location_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User / Backend | `DraftOrPreAward` | `PublicMarket` | مرجع اختياري لمحطة التحميل في `load_locations` (تترك `NULL` في الرحلات المباشرة `v1` وتُستخدم لـ `Multi-Stop` مستقبلاً). |
| **5** | `DropoffLocationId` | `dropoff_location_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User / Backend | `DraftOrPreAward` | `PublicMarket` | مرجع اختياري لمحطة التفريغ في `load_locations` (تترك `NULL` في `v1` وتُستخدم لـ `Multi-Stop` مستقبلاً). |
| **6** | `ItemDescription` | `item_description` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | اسم/وصف الصنف (مثل: *«حديد تسليح 12 ملم»* أو *«أثاث منزل»*) — **إلزامي عند النشر**. |
| **7** | `Quantity` | `quantity` | `numeric(12,2)` | `decimal?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | الكمية العددية (`> 0`، مثل `100` أو `12.5`) — **إلزامي عند النشر**. |
| **8** | `PackagingUnitId` | `packaging_unit_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | وحدة التعبئة/التغليف (`FK -> administration.packaging_units` مثل كرتون، شوال، طبلية، أو `OTHER`) — **إلزامي عند النشر**. |
| **9** | `CustomPackagingUnitName` | `custom_packaging_unit_name` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | اسم وحدة التعبئة المخصصة؛ يُملأ إجبارياً فقط عند اختيار `OTHER` (`RequiresCustomDescription = true`). |
| **10** | `UnitWeightKg` | `unit_weight_kg` | `numeric(10,3)` | `decimal?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | وزن العبوة الواحدة بالكيلوجرام (`> 0` اختياري؛ وإلزامي في نمط `ItemizedWeightRequired`). |
| **11** | `TotalItemWeightKg` | `total_item_weight_kg` | `numeric(12,2)` | `decimal?` | `NULL` | `NULL` | Backend Calculation | `DraftOrPreAward` | `PublicMarket` | إجمالي وزن الصنف بالكيلوجرام (`Quantity * UnitWeightKg` عندما يتوفر `UnitWeightKg`) ويُجمع إلى `Loads.EstimatedTotalWeightKg` في نمط `ItemizedWeightRequired`. |
| **12** | `LengthCm` | `length_cm` | `numeric(8,2)` | `decimal?` | `NULL` | `NULL` | User (حاسبة الأبعاد) | `DraftOrPreAward` | `PublicMarket` | طول العبوة/الطبلية بالسنتيمتر (`> 0` اختياري؛ يُحفظ مع العرض والارتفاع عند استخدام حاسبة الأبعاد، ومخفي عن الشاحن الفرد). |
| **13** | `WidthCm` | `width_cm` | `numeric(8,2)` | `decimal?` | `NULL` | `NULL` | User (حاسبة الأبعاد) | `DraftOrPreAward` | `PublicMarket` | عرض العبوة بالسنتيمتر (`> 0` مقترن بـ `LengthCm` و`HeightCm`). |
| **14** | `HeightCm` | `height_cm` | `numeric(8,2)` | `decimal?` | `NULL` | `NULL` | User (حاسبة الأبعاد) | `DraftOrPreAward` | `PublicMarket` | ارتفاع العبوة بالسنتيمتر (`> 0` مقترن بـ `LengthCm` و`WidthCm`). |
| **15** | `UnitVolumeCbm` | `unit_volume_cbm` | `numeric(10,4)` | `decimal?` | `NULL` | `NULL` | User / حاسبة الأبعاد | `DraftOrPreAward` | `PublicMarket` | حجم العبوة بالمتر المكعب (`(L * W * H) / 1,000,000` أو إدخال مباشر `> 0`)؛ يُضرب في `Quantity` ويُجمع إلى `Loads.EstimatedTotalVolumeCbm`. |
| **16** | `IsStackable` | `is_stackable` | `boolean` | `bool` | `NOT NULL` | `true` | User / Default | `DraftOrPreAward` | `PublicMarket` | قابلية الرص والتكديس فوق الصنف (`true` افتراضياً؛ `false` للبضائع الحساسة/الزجاجية لتظهر كتنبيه واضح للسائق، ومخفية في واجهة الشاحن الفرد). |
| **17** | `Notes` | `notes` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | ملاحظات خاصة بطريقة رص أو مناولة هذا الصنف (اختياري). |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **المفتاح الأساسي (`PK`):** `pk_load_items` على `load_item_id`.
* **المفاتيح الخارجية (`FKs`):**
  * `fk_load_items_load`: `load_id` ← `transport_requests.loads(load_id)` — **`ON DELETE CASCADE`** *(عند `Hard Delete` لمسودة لم تُنشر)*.
  * `fk_load_items_pickup_location`: `pickup_location_id` ← `transport_requests.load_locations(load_location_id)` — **`ON DELETE SET NULL`**.
  * `fk_load_items_dropoff_location`: `dropoff_location_id` ← `transport_requests.load_locations(load_location_id)` — **`ON DELETE SET NULL`**.
  * `fk_load_items_packaging_unit`: `packaging_unit_id` ← `administration.packaging_units(packaging_unit_id)` — **`ON DELETE RESTRICT`** (`ADR-DB-001`).
* **قيود التفرد (`Unique Constraints`):**
  * `uq_load_items_load_order`: `UNIQUE (load_id, item_order)`.
* **قيود التحقق (`CHECK Constraints`):**
  * `chk_load_items_order`: `item_order >= 1`.
  * `chk_load_items_positive_values`: كل من `quantity`, `unit_weight_kg`, `total_item_weight_kg`, `unit_volume_cbm` إذا لم يكن `NULL` يجب أن يكون `> 0`.
  * `chk_load_items_dimensions_all_or_none`: إما أن تكون `(length_cm, width_cm, height_cm)` كلها `NULL` معاً، أو كلها `NOT NULL` وكلها `> 0`.
  * `chk_load_items_distinct_locations`: `pickup_location_id IS NULL OR dropoff_location_id IS NULL OR pickup_location_id <> dropoff_location_id`.

---

## 4. العلاقات والكاردينالية (`Relationships & Aggregate Boundaries`)

* **`Loads` (`1`) ──▶ `LoadItems` (`N`):** علاقة `Composition` داخل جذر `Load`.
* **`PackagingUnits` (`1`) ──▶ `LoadItems` (`N`):** مرجع كتالوج ثابت بموجب `ADR-DB-001`.
* **`LoadLocations` (`1`) ──▶ `LoadItems` (`N`):** علاقة اختيارية عبر `PickupLocationId` و`DropoffLocationId` مهيأة لرحلات `Multi-Stop` (بحيث يتحقق الباك اند أن المحطة تنتمي إلى نفس `LoadId` وتطابق `LocationType`).

---

## 5. الفهارس (`Indexes`) وأنماط الاستعلام

| اسم الفهرس | الأعمدة والشرط | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `uq_load_items_load_order` | `(load_id, item_order)` | `UNIQUE B-Tree` | جلب أصناف الشحنة مرتبة ومنع تكرار رقم الترتيب |
| `ix_load_items_packaging_unit` | `(packaging_unit_id) WHERE packaging_unit_id IS NOT NULL` | `Partial B-Tree` | تقارير الإدارة وحماية منع الحذف (`ON DELETE RESTRICT`) |
| `ix_load_items_pickup_loc` | `(pickup_location_id) WHERE pickup_location_id IS NOT NULL` | `Partial B-Tree` | تسريع تجميع أصناف كل محطة في الرحلات متعددة التوقفات مستقبلاً |
| `ix_load_items_dropoff_loc` | `(dropoff_location_id) WHERE dropoff_location_id IS NOT NULL` | `Partial B-Tree` | تسريع عرض قائمة التفريغ للسائق عند كل محطة مستقبلاً |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| تفرد `item_order`، إيجابية الأرقام، واكتمال ثلاثية الأبعاد `(L, W, H)` | **PostgreSQL (`UNIQUE` / `CHECK`)** | حماية ذرية داخل القاعدة. |
| اشتراط وجود صنف واحد على الأقل عند النشر (`>= 1 LoadItem`) | **.NET / EF Core (`PH02-F01 Validator`)** | يمنع نشر شحنة بدون وصف صنف وكمية حتى عند استخدام الوزن الإجمالي المباشر. |
| حساب `TotalItemWeightKg`, `UnitVolumeCbm` من الأبعاد، وتجميعها إلى `Loads` | **.NET / EF Core (`Command Handler`)** | يحسب `TotalItemWeightKg = Quantity * UnitWeightKg` و`UnitVolumeCbm = (L*W*H)/1,000,000` (إن أدخلت الأبعاد) ويحدّث مجموع `Loads` ضمن نفس الـ Transaction. |
| قاعدة `OTHER` (`CustomPackagingUnitName`) وتطابق المحطات مع `LoadId` | **.NET / EF Core (`Domain / Application`)** | التحقق من `PackagingUnits.RequiresCustomDescription = true` ومن أن `PickupLocationId` ينتمي لنفس `LoadId` ونوعه `Pickup` (والعكس لـ `DropoffLocationId`). |
| عدم إعادة الترقيم التلقائي عند الحذف | **.NET / EF Core** | عند حذف صنف من المسودة، تبقى أرقام `item_order` للأصناف المتبقية كما هي، وأي صنف جديد يأخذ `MAX(item_order) + 1`. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

> **الرموز:** `R` قراءة • `W` إنشاء/تعديل • `M` **محجوب (`Masked` / مخفي عن الشاحن الفرد)** • `—` غير متاح.

| المرحلة | الحقول | `Shipper App` (فرد/تاجر) | `Shipper Web` (تاجر) | `Partner Web` (`Outbound`) | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|---|
| **PH01: الإنشاء والمسودة** | `ItemDescription`, `Quantity`, `PackagingUnitId`, `CustomPackagingUnitName`, `Notes` | `R/W` (واجهة مبسطة للفرد) | `R/W` | `R/W` | `—` | `R` |
| **PH01: الإنشاء والمسودة** | `LengthCm`, `WidthCm`, `HeightCm`, `UnitVolumeCbm`, `IsStackable` | `M` للفرد / `R/W` للتاجر | `R/W` | `R/W` | `—` | `R` |
| **PH01: الإنشاء والمسودة** | `UnitWeightKg`, `TotalItemWeightKg` | `R/W` (اختياري أو إلزامي حسب نمط الوزن) | `R/W` | `R/W` | `—` | `R` |
| **PH03–PH08: السوق والتنفيذ** | كامل تفاصيل الأصناف وشارة `IsStackable = false` (تُعرض دون أي أسرار تجارية مالية) | `R` (المالك) | `R` (المالك) | `R` (المالك/المنافس) | `R` (لبطاقة السوق والتنفيذ) | `R` |
| **PH09: الإغلاق** | سجل الأصناف النهائي المعتمد في البوليصة | `R` | `R` | `R` | `R` | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

```sql
CREATE TABLE transport_requests.load_items (
    load_item_id                uuid            NOT NULL DEFAULT gen_random_uuid(),
    load_id                     uuid            NOT NULL,
    item_order                  integer         NOT NULL,

    -- Future Multi-Stop Item-to-Stop Mapping (NULL in v1)
    pickup_location_id          uuid            NULL,
    dropoff_location_id         uuid            NULL,

    -- Item & Packaging Identity
    item_description            text            NULL,
    quantity                    numeric(12,2)   NULL,
    packaging_unit_id           uuid            NULL,
    custom_packaging_unit_name  text            NULL,

    -- Weights & Dimensions
    unit_weight_kg              numeric(10,3)   NULL,
    total_item_weight_kg        numeric(12,2)   NULL,
    length_cm                   numeric(8,2)    NULL,
    width_cm                    numeric(8,2)    NULL,
    height_cm                   numeric(8,2)    NULL,
    unit_volume_cbm             numeric(10,4)   NULL,
    is_stackable                boolean         NOT NULL DEFAULT true,
    notes                       text            NULL,

    CONSTRAINT pk_load_items PRIMARY KEY (load_item_id),

    CONSTRAINT fk_load_items_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE CASCADE,
    CONSTRAINT fk_load_items_pickup_location FOREIGN KEY (pickup_location_id)
        REFERENCES transport_requests.load_locations (load_location_id) ON DELETE SET NULL,
    CONSTRAINT fk_load_items_dropoff_location FOREIGN KEY (dropoff_location_id)
        REFERENCES transport_requests.load_locations (load_location_id) ON DELETE SET NULL,
    CONSTRAINT fk_load_items_packaging_unit FOREIGN KEY (packaging_unit_id)
        REFERENCES administration.packaging_units (packaging_unit_id) ON DELETE RESTRICT,

    CONSTRAINT uq_load_items_load_order UNIQUE (load_id, item_order),

    CONSTRAINT chk_load_items_order CHECK (item_order >= 1),
    CONSTRAINT chk_load_items_positive_values CHECK (
        (quantity IS NULL OR quantity > 0) AND
        (unit_weight_kg IS NULL OR unit_weight_kg > 0) AND
        (total_item_weight_kg IS NULL OR total_item_weight_kg > 0) AND
        (unit_volume_cbm IS NULL OR unit_volume_cbm > 0)
    ),
    CONSTRAINT chk_load_items_dimensions_all_or_none CHECK (
        (length_cm IS NULL AND width_cm IS NULL AND height_cm IS NULL)
        OR
        (
            length_cm IS NOT NULL AND width_cm IS NOT NULL AND height_cm IS NOT NULL
            AND length_cm > 0 AND width_cm > 0 AND height_cm > 0
        )
    ),
    CONSTRAINT chk_load_items_distinct_locations CHECK (
        pickup_location_id IS NULL OR dropoff_location_id IS NULL OR pickup_location_id <> dropoff_location_id
    )
);

-- Indexes
CREATE INDEX ix_load_items_packaging_unit
    ON transport_requests.load_items (packaging_unit_id)
    WHERE packaging_unit_id IS NOT NULL;

CREATE INDEX ix_load_items_pickup_loc
    ON transport_requests.load_items (pickup_location_id)
    WHERE pickup_location_id IS NOT NULL;

CREATE INDEX ix_load_items_dropoff_loc
    ON transport_requests.load_items (dropoff_location_id)
    WHERE dropoff_location_id IS NOT NULL;
```
