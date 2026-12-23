# كتالوجات الإدارة — 2: البضائع ووحدات القياس والتعبئة والوثائق (`administration`)

> **الحالة:** معتمد (`APPROVED` — مع إضافة `IsPhotoRequired` لتصنيفات البضائع وجدول أنواع الوثائق `DocumentTypes`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md)  
> **الجداول المشمولة (4 جداول):**  
> 1. جدول تصنيفات البضائع (`CargoCategories` — `administration.cargo_categories`)  
> 2. جدول وحدات قياس الوزن والحجم (`MeasurementUnits` — `administration.measurement_units`)  
> 3. جدول وحدات التعبئة / التغليف (`PackagingUnits` — `administration.packaging_units`)  
> 4. جدول أنواع الوثائق الداعمة (`DocumentTypes` — `administration.document_types`)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الجدول (`C#` / `PostgreSQL`) | الموديول المالك | نوع الجدول | الدور الوظيفي |
|---|---|---|---|
| `CargoCategory` / `administration.cargo_categories` | `Administration` | `Reference Catalog` | التصنيفات الرئيسية للبضائع مع التحكم الديناميكي في ظهورها للفرد، القيود الخطرة، وإلزامية الصور (`IsPhotoRequired`) |
| `MeasurementUnit` / `administration.measurement_units` | `Administration` | `Reference Catalog` | وحدات قياس الوزن والحجم ومعاملات التحويل إلى الوحدات القياسية (`KG` و`CBM`) |
| `PackagingUnit` / `administration.packaging_units` | `Administration` | `Reference Catalog` | وحدات التعبئة والتغليف للأصناف (`LoadItems`) مع دعم خيار «أخرى» |
| `DocumentType` / `administration.document_types` | `Administration` | `Reference Catalog` | أنواع الوثائق الداعمة التشغيلية (إذن صرف، إذن تسليم حاوية، تصريح ميناء، بيان جمركي...) لـ `LoadAttachments` |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionaries`)

### أ) جدول تصنيفات البضائع (`CargoCategories` — `administration.cargo_categories`) — 13 عموداً
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `CargoCategoryId` | `cargo_category_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية تصنيف البضاعة (`PK`)؛ يُخزن في `Loads.PrimaryCargoCategoryId`. |
| **2** | `Code` | `code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`UNIQUE`) | كود ثابت (`FOOD`, `CONSTRUCTION`, `FURNITURE`, `AGRICULTURE`, `CHEMICALS`, `OTHER`). |
| **3** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم التصنيف بالعربية. |
| **4** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم التصنيف بالإنجليزية. |
| **5** | `VisibleToIndividualShipper` | `visible_to_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | يظهر التصنيفات المألوفة للمواطن ويحصر التصنيفات الصناعية/الكيميائية على التجاري وشريك النقل. |
| **6** | `RequiresCustomDescription` | `requires_custom_description` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يكون `true` لصف `OTHER` لإلزام المستخدم بكتابة `Loads.CustomCargoCategoryName`. |
| **7** | `IsRestrictedOrHazardous` | `is_restricted_or_hazardous` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يفعّل قيود التراخيص والسلامة للمواد الخطرة أو الحساسة. |
| **8** | `IsPhotoRequired` | `is_photo_required` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | **(مضاف من كتاب دورة الحياة `PH01-F06` السطر 638):** مصدر الحقيقة الوحيد لإلزامية وجود صورة بضاعة عند النشر. |
| **9** | `IconKey` | `icon_key` | `text` | `string` | `NOT NULL` | — | `Mutable` | مفتاح الأيقونة المخصصة في واجهات التطبيق والويب. |
| **10** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض (الأدمن يديره دون تعديل الكود). |
| **11** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **12** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **13** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |

### ب) جدول وحدات قياس الوزن والحجم (`MeasurementUnits` — `administration.measurement_units`) — 13 عموداً
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `UnitId` | `unit_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية الوحدة (`PK`)؛ يُخزن في `Loads.PreferredWeightUnitId`. |
| **2** | `Code` | `code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`UNIQUE`) | كود ثابت (`KG`, `TON`, `CBM`, `LITER`). |
| **3** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم الوحدة بالعربية. |
| **4** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم الوحدة بالإنجليزية. |
| **5** | `SymbolAr` | `symbol_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | الرمز بالعربية (*كجم*، *طن*، *م³*، *لتر*). |
| **6** | `SymbolEn` | `symbol_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | الرمز بالإنجليزية (`kg`, `t`, `m³`, `L`). |
| **7** | `UnitCategory` | `unit_category` | `text` | `MeasurementUnitCategory` | `NOT NULL` | — | `Immutable` | فئة الوحدة: `Weight` أو `Volume`. |
| **8** | `ConversionFactorToBase` | `conversion_factor_to_base` | `numeric(14,6)` | `decimal` | `NOT NULL` | — | `Mutable` | معامل التحويل إلى الوحدة القياسية (`KG` أو `CBM`): `TON = 1000.000000`, `KG = 1.000000`, `LITER = 0.001000` (`> 0`). |
| **9** | `VisibleToIndividualShipper` | `visible_to_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | يتيح `KG/TON` للجميع، ويحصر `CBM` على التجاري وشريك النقل. |
| **10** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **11** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **12** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **13** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |

### ج) جدول وحدات التعبئة / التغليف (`PackagingUnits` — `administration.packaging_units`) — 11 عموداً
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `PackagingUnitId` | `packaging_unit_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية وحدة التعبئة (`PK`)؛ يُخزن في `LoadItems.PackagingUnitId`. |
| **2** | `Code` | `code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`UNIQUE`) | كود ثابت (`CARTON`, `BAG`, `PALLET`, `PIECE`, `BUNDLE`, `BARREL`, `CRATE`, `OTHER`). |
| **3** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم العبوة بالعربية. |
| **4** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم العبوة بالإنجليزية. |
| **5** | `RequiresCustomDescription` | `requires_custom_description` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يكون `true` لخيار `OTHER` لإلزام المستخدم بكتابة `LoadItems.CustomPackagingUnitName`. |
| **6** | `VisibleToIndividualShipper` | `visible_to_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | يظهر العبوات اليومية للمواطن ويحصر الطبلية والبرميل على التجاري وشريك النقل. |
| **7** | `IconKey` | `icon_key` | `text` | `string` | `NOT NULL` | — | `Mutable` | مفتاح الأيقونة. |
| **8** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **9** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **10** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **11** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |

### د) جدول أنواع الوثائق الداعمة (`DocumentTypes` — `administration.document_types`) — 10 أعمدة
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `DocumentTypeId` | `document_type_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية نوع الوثيقة (`PK`)؛ يُخزن في `LoadAttachments.DocumentTypeId`. |
| **2** | `Code` | `code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`UNIQUE`) | كود ثابت (`DISPATCH_ORDER`, `DELIVERY_ORDER`, `GATE_PASS`, `PACKING_LIST`, `CUSTOMS_DECLARATION`, `TRANSIT_PERMIT`, `OPERATIONAL_INVOICE`, `OTHER`). |
| **3** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم الوثيقة بالعربية. |
| **4** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم الوثيقة بالإنجليزية. |
| **5** | `RequiresCustomDescription` | `requires_custom_description` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يكون `true` لخيار `OTHER` لإلزام المستخدم بكتابة `LoadAttachments.CustomDocumentTypeName`. |
| **6** | `VisibleToIndividualShipper` | `visible_to_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | يتحكم في إظهار الوثائق المتقدمة (مثل البيان الجمركي وإذن تسليم الحاوية) للتاجر وشريك النقل فقط. |
| **7** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **8** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **9** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **10** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **تفرد الأكواد (`UNIQUE`):** `code` فريد في كل من الجداول الأربعة (وبصيغة أحرف كبيرة ثابتة `code ~ '^[A-Z0-9_]+$'`).
* **قيود `CHECK`:**
  * في `measurement_units`: `unit_category IN ('Weight', 'Volume')` و`conversion_factor_to_base > 0`.
  * منع الفراغ في الأسماء والرموز (`btrim(...) <> ''`).
* **حماية الارتباطات (`ON DELETE RESTRICT`):** ترتبط جداول `TransportRequests` بهذه الكتالوجات عبر `ADR-DB-001` بـ `ON DELETE RESTRICT` لمنع حذف أي عنصر مستخدم تاريخياً.

---

## 4. العلاقات وحدود الـ `Aggregate`

* **`CargoCategories` ──▶ `Loads.PrimaryCargoCategoryId`**
* **`MeasurementUnits` ──▶ `Loads.PreferredWeightUnitId`**
* **`PackagingUnits` ──▶ `LoadItems.PackagingUnitId`**
* **`DocumentTypes` ──▶ `LoadAttachments.DocumentTypeId`**

---

## 5. الفهارس (`Indexes`)

| اسم الفهرس | الجدول والأعمدة | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `ix_cargo_categories_active_ui` | `cargo_categories (is_active, visible_to_individual_shipper, sort_order)` | `Composite B-Tree` | فلترة التصنيفات النشطة حسب نوع حساب الشاحن |
| `ix_measurement_units_active_ui` | `measurement_units (is_active, unit_category, visible_to_individual_shipper, sort_order)` | `Composite B-Tree` | جلب وحدات الوزن أو الحجم المتاحة للمستخدم |
| `ix_packaging_units_active_ui` | `packaging_units (is_active, visible_to_individual_shipper, sort_order)` | `Composite B-Tree` | جلب وحدات التعبئة المتاحة حسب نوع الشاحن |
| `ix_document_types_active_ui` | `document_types (is_active, visible_to_individual_shipper, sort_order)` | `Composite B-Tree` | قائمة أنواع الوثائق الداعمة عند الرفع |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| تفرد الأكواد وصحة المعاملات (`> 0`) ومنع حذف السجلات المستخدمة | **PostgreSQL (`UNIQUE` / `CHECK` / `FK RESTRICT`)** | حماية مرجعية صارمة. |
| فحص `IsPhotoRequired` عند النشر وقواعد `RequiresCustomDescription` (`OTHER`) | **.NET / EF Core (`PH02-F01` / `Command Handlers`)** | قراءة خصائص الصف في الكتالوج عند الإنشاء والنشر، مع تحديث `catalog_versions` تلقائياً عند تعديل الإدارة لأي صف. |
| ترويج الإدخالات المخصصة المتكررة (`Custom*`) إلى كتالوج رسمي | **.NET (`AdminWeb`)** | استعراض العبارات الأكثر تكراراً وإضافتها كصف رسمي مع رفع `catalog_versions.current_version`. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

| الاستخدام | `Shipper App` | `Shipper Web` | `Partner Web` | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|
| **إدارة الكتالوجات وتفعيل `IsPhotoRequired`** | `—` | `—` | `—` | `—` | `R/W` |
| **PH01: اختيار التصنيف والوحدة والتعبئة ونوع الوثيقة** | `R` (مفلترة بـ `VisibleToIndividualShipper` للفرد) | `R` (كاملة) | `R` (كاملة) | `—` | `R` |
| **PH02–PH09: عرض مسمى التصنيف والوحدة والوثيقة** | `R` | `R` | `R` | `R` (مسميات البضاعة والوحدات؛ ونوع الوثيقة فقط بعد الضمان) | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

```sql
-- 1. Cargo Categories
CREATE TABLE administration.cargo_categories (
    cargo_category_id               uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    requires_custom_description     boolean     NOT NULL DEFAULT false,
    is_restricted_or_hazardous      boolean     NOT NULL DEFAULT false,
    is_photo_required               boolean     NOT NULL DEFAULT false,
    icon_key                        text        NOT NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_cargo_categories PRIMARY KEY (cargo_category_id),
    CONSTRAINT uq_cargo_categories_code UNIQUE (code),
    CONSTRAINT chk_cargo_categories_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_cargo_categories_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

CREATE INDEX ix_cargo_categories_active_ui
    ON administration.cargo_categories (is_active, visible_to_individual_shipper, sort_order);

-- 2. Measurement Units
CREATE TABLE administration.measurement_units (
    unit_id                         uuid            NOT NULL DEFAULT gen_random_uuid(),
    code                            text            NOT NULL,
    name_ar                         text            NOT NULL,
    name_en                         text            NOT NULL,
    symbol_ar                       text            NOT NULL,
    symbol_en                       text            NOT NULL,
    unit_category                   text            NOT NULL,
    conversion_factor_to_base       numeric(14,6)   NOT NULL,
    visible_to_individual_shipper   boolean         NOT NULL DEFAULT true,
    sort_order                      integer         NOT NULL DEFAULT 0,
    is_active                       boolean         NOT NULL DEFAULT true,
    created_at_utc                  timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_measurement_units PRIMARY KEY (unit_id),
    CONSTRAINT uq_measurement_units_code UNIQUE (code),
    CONSTRAINT chk_measurement_units_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_measurement_units_category CHECK (unit_category IN ('Weight', 'Volume')),
    CONSTRAINT chk_measurement_units_factor_positive CHECK (conversion_factor_to_base > 0),
    CONSTRAINT chk_measurement_units_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(symbol_ar) <> '' AND btrim(symbol_en) <> ''
    )
);

CREATE INDEX ix_measurement_units_active_ui
    ON administration.measurement_units (is_active, unit_category, visible_to_individual_shipper, sort_order);

-- 3. Packaging Units
CREATE TABLE administration.packaging_units (
    packaging_unit_id               uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    requires_custom_description     boolean     NOT NULL DEFAULT false,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    icon_key                        text        NOT NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_packaging_units PRIMARY KEY (packaging_unit_id),
    CONSTRAINT uq_packaging_units_code UNIQUE (code),
    CONSTRAINT chk_packaging_units_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_packaging_units_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

CREATE INDEX ix_packaging_units_active_ui
    ON administration.packaging_units (is_active, visible_to_individual_shipper, sort_order);

-- 4. Document Types
CREATE TABLE administration.document_types (
    document_type_id                uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    requires_custom_description     boolean     NOT NULL DEFAULT false,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_document_types PRIMARY KEY (document_type_id),
    CONSTRAINT uq_document_types_code UNIQUE (code),
    CONSTRAINT chk_document_types_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_document_types_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> ''
    )
);

CREATE INDEX ix_document_types_active_ui
    ON administration.document_types (is_active, visible_to_individual_shipper, sort_order);
```
