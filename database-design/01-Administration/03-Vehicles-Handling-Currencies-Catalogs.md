# كتالوجات الإدارة — 3: المركبات وشروط المناولة والعملات (`administration`)

> **الحالة:** معتمد (`APPROVED` — تم استكمال `HandlingRequirements` وإكمال أعمدة `Currencies`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md)  
> **الجداول المشمولة (7 جداول):**  
> 1. جدول أنواع الشاحنات / الرؤوس القاطرة (`TruckTypes` — `administration.truck_types`)  
> 2. جدول أنواع الصناديق / الأبدان (`BodyTypes` — `administration.body_types`)  
> 3. جدول أنواع المقطورات الثقيلة (`TrailerTypes` — `administration.trailer_types`)  
> 4. جدول البطاقات الجاهزة والتوافق الهندسي (`VehiclePresets` — `administration.vehicle_presets`)  
> 5. جدول شروط المناولة والتجهيزات (`HandlingRequirements` — `administration.handling_requirements`)  
> 6. جدول ربط شروط المناولة بأنواع البدن (`HandlingRequirementBodyTypes` — `administration.handling_requirement_body_types`)  
> 7. جدول العملات المرجعي (`Currencies` — `administration.currencies`)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الجدول (`C#` / `PostgreSQL`) | الموديول المالك | نوع الجدول | الدور الوظيفي |
|---|---|---|---|
| `TruckType` / `administration.truck_types` | `Administration` | `Reference Catalog` | فئات الشاحنات والرؤوس القاطرة مع التمييز الهندسي (`Rigid` / `Articulated` / `Custom`) |
| `BodyType` / `administration.body_types` | `Administration` | `Reference Catalog` | أشكال الصندوق المركب (`مسطح`، `مغلق`، `مبرد`، `جوانب`، `قلاب`، `صهريج`) |
| `TrailerType` / `administration.trailer_types` | `Administration` | `Reference Catalog` | المقطورات الثقيلة المسحوبة خلف الرأس القاطر (`Articulated`) مع ربطها بالبدن المكافئ |
| `VehiclePreset` / `administration.vehicle_presets` | `Administration` | `Reference Catalog` | البطاقات الجاهزة المبسّطة (`دينا مسطحة`، `تريلا براد`) لضمان التوافق الهندسي |
| `HandlingRequirement` / `administration.handling_requirements` | `Administration` | `Reference Catalog` | كتالوج شروط المناولة والتجهيزات (`طربال`، `بوابة هيدروليكية`، `سلاسل تثبيت`، `سلامة HSE`...) |
| `HandlingRequirementBodyType` / `administration.handling_requirement_body_types` | `Administration` | `Catalog Mapping` | يحدد أي شروط مناولة تظهر لأي نوع صندوق/بدن (وللمقطورة عبر بدنها المكافئ) |
| `Currency` / `administration.currencies` | `Administration` | `Reference Catalog` | العملات المعتمدة (`YER`, `SAR`, `USD`, `AED`) وفصل صلاحيتها لأجرة النقل مقابل قيمة البضاعة |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionaries`)

### أ) جدول أنواع الشاحنات / الرؤوس القاطرة (`TruckTypes` — `administration.truck_types`) — 14 عموداً
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `TruckTypeId` | `truck_type_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية فئة الشاحنة (`PK`)؛ يُخزن في `Loads.TruckTypeId`. |
| **2** | `Code` | `code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`UNIQUE`) | كود ثابت (`DYNA`, `LORRY`, `SIX_WHEELER`, `TRACTOR_HEAD`, `OTHER`). |
| **3** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم بالعربية (*دينا*، *لوري*، *سكس*، *رأس تريلا*، *أخرى*). |
| **4** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم بالإنجليزية. |
| **5** | `StructuralCategory` | `structural_category` | `text` | `TruckStructuralCategory` | `NOT NULL` | — | `Immutable` | التمييز الهندسي الفاصل: `Rigid` (شاحنة قطعة واحدة)، `Articulated` (رأس قاطر + مقطورة)، `Custom` (`OTHER`). |
| **6** | `RequiresCustomDescription` | `requires_custom_description` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يكون `true` لصف `OTHER` لإلزام المستخدم بكتابة `Loads.CustomTruckSpecification`. |
| **7** | `DefaultMinPayloadTons` | `default_min_payload_tons` | `numeric(8,2)` | `decimal` | `NOT NULL` | `0` | `Mutable` | الحد الأدنى لنطاق الحمولة بالطن للاقتراح الذكي (`>= 0`). |
| **8** | `DefaultMaxPayloadTons` | `default_max_payload_tons` | `numeric(8,2)` | `decimal` | `NOT NULL` | — | `Mutable` | الحد الأقصى لنطاق الحمولة بالطن (`>= DefaultMinPayloadTons`). |
| **9** | `AxleCount` | `axle_count` | `integer` | `int?` | `NULL` | `NULL` | `Mutable` | عدد المحاور (`> 0` عند إدخاله). |
| **10** | `IconKey` | `icon_key` | `text` | `string?` | `NULL` | `NULL` | `Mutable` | مفتاح أيقونة الشاحنة. |
| **11** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **12** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **13** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **14** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |

### ب) جدول أنواع الصناديق / الأبدان (`BodyTypes` — `administration.body_types`) — 10 أعمدة
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `BodyTypeId` | `body_type_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية الصندوق (`PK`)؛ يُخزن في `Loads.BodyTypeId`. |
| **2** | `Code` | `code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`UNIQUE`) | كود ثابت (`FLATBED`, `DRY_BOX`, `REEFER`, `DROPSIDE`, `TIPPER`, `TANKER`). |
| **3** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم بالعربية. |
| **4** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم بالإنجليزية. |
| **5** | `RequiresTemperatureControl` | `requires_temperature_control` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يكون `true` للبراد لربطه بحقول درجة الحرارة في `Loads`. |
| **6** | `IconKey` | `icon_key` | `text` | `string` | `NOT NULL` | — | `Mutable` | مفتاح الأيقونة. |
| **7** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **8** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **9** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **10** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |

### ج) جدول أنواع المقطورات الثقيلة (`TrailerTypes` — `administration.trailer_types`) — 12 عموداً
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `TrailerTypeId` | `trailer_type_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية المقطورة (`PK`)؛ يُخزن في `Loads.TrailerTypeId`. |
| **2** | `Code` | `code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`UNIQUE`) | كود ثابت (`SEMI_FLATBED_40`, `LOWBED`, `CONTAINER_CHASSIS`, `SEMI_REEFER`). |
| **3** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم بالعربية. |
| **4** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم بالإنجليزية. |
| **5** | `EquivalentBodyTypeId` | `equivalent_body_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Mutable` | البدن المكافئ (`FK -> administration.body_types`) لتسهيل الفلترة وتطبيق التبريد وشروط المناولة. |
| **6** | `StandardLengthFeet` | `standard_length_feet` | `numeric(6,2)` | `decimal?` | `NULL` | `NULL` | `Mutable` | الطول القياسي بالقدم (`> 0` عند إدخاله، مثل `40.00`). |
| **7** | `MaxPayloadTons` | `max_payload_tons` | `numeric(8,2)` | `decimal` | `NOT NULL` | — | `Mutable` | الحمولة القصوى بالطن (`> 0`). |
| **8** | `IconKey` | `icon_key` | `text` | `string` | `NOT NULL` | — | `Mutable` | مفتاح الأيقونة. |
| **9** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **10** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **11** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **12** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |

### د) جدول البطاقات الجاهزة والتوافق الهندسي (`VehiclePresets` — `administration.vehicle_presets`) — 11 عموداً
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `PresetId` | `preset_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية البطاقة الجاهزة (`PK`)؛ يُخزن في `Loads.SelectedPresetId`. |
| **2** | `DisplayNameAr` | `display_name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم المبسّط على البطاقة بالعربية (*دينا مسطحة*، *تريلا براد*). |
| **3** | `DisplayNameEn` | `display_name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم المبسّط بالإنجليزية. |
| **4** | `TruckTypeId` | `truck_type_id` | `uuid` | `Guid` | `NOT NULL` | — | `Mutable` | الشاحنة/الرأس القاطر (`FK -> administration.truck_types`). |
| **5** | `BodyTypeId` | `body_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Mutable` | الصندوق (`FK -> administration.body_types`) في المركبات `Rigid`. |
| **6** | `TrailerTypeId` | `trailer_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Mutable` | المقطورة (`FK -> administration.trailer_types`) في المركبات `Articulated`. |
| **7** | `VisibleToIndividualShipper` | `visible_to_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | يفلتر البطاقات الظاهرة للمواطن ويخفي التركيبات الصناعية المعقدة. |
| **8** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **9** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **10** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **11** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |

### هـ) جدول شروط المناولة والتجهيزات (`HandlingRequirements` — `administration.handling_requirements`) — 12 عموداً
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `RequirementId` | `requirement_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية الشرط (`PK`)؛ يُخزن في `LoadHandlingRequirements`. |
| **2** | `Code` | `code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`UNIQUE`) | كود ثابت (`TARPING`, `STRAPS_CHAINS`, `LIFTGATE`, `PRE_COOLING`, `HSE_PPE_KIT`, `CRANE_LOADER`, `ESCORT_VEHICLE`, `OTHER`). |
| **3** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم الشرط بالعربية. |
| **4** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم الشرط بالإنجليزية. |
| **5** | `AppliesToAllVehicles` | `applies_to_all_vehicles` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | إذا كان `true` (مثل `HSE_PPE_KIT`) يظهر لجميع المركبات؛ وإلا يرتبط عبر `handling_requirement_body_types`. |
| **6** | `RequiresCustomDescription` | `requires_custom_description` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يكون `true` لخيار `OTHER` لإلزام كتابة تفاصيل في `Loads.HandlingInstructions`. |
| **7** | `VisibleToIndividualShipper` | `visible_to_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | يتحكم في إظهار الشروط الفنية المعقدة للتاجر وشريك النقل فقط. |
| **8** | `IconKey` | `icon_key` | `text` | `string` | `NOT NULL` | — | `Mutable` | مفتاح الأيقونة. |
| **9** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **10** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **11** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **12** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |

### و) جدول ربط شروط المناولة بأنواع البدن (`HandlingRequirementBodyTypes` — `administration.handling_requirement_body_types`) — 3 أعمدة
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `RequirementId` | `requirement_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` (`PK, FK`) | مرجع الشرط (`FK -> handling_requirements ON DELETE CASCADE`). |
| **2** | `BodyTypeId` | `body_type_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` (`PK, FK`) | مرجع نوع البدن (`FK -> body_types ON DELETE CASCADE`) ويشمل المقطورات عبر `TrailerTypes.EquivalentBodyTypeId`. |
| **3** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الربط بتوقيت `UTC`. |

### ز) جدول العملات المرجعي (`Currencies` — `administration.currencies`) — 14 عموداً
| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `CurrencyCode` | `currency_code` | `char(3)` | `string` | `NOT NULL` | — | `Immutable` (`PK`) | الرمز القياسي `ISO 4217` (`YER`, `SAR`, `USD`, `AED`). |
| **2** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم العملة بالعربية. |
| **3** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | اسم العملة بالإنجليزية. |
| **4** | `SymbolAr` | `symbol_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | الرمز المختصر بالعربية (*ر.ي*، *ر.س*، *$*). |
| **5** | `SymbolEn` | `symbol_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | **(مضاف للاكتمال):** الرمز المختصر بالإنجليزية (`YER`, `SAR`, `$`). |
| **6** | `DecimalPlaces` | `decimal_places` | `smallint` | `short` | `NOT NULL` | `2` | `Mutable` | عدد الخانات العشرية (`0` للريال اليمني و`2` للسعودي والدولار). |
| **7** | `MinFreightAmount` | `min_freight_amount` | `numeric(14,2)` | `decimal` | `NOT NULL` | `1.00` | `Mutable` | الحد الأدنى المسموح لأجرة النقل بهذه العملة (`Price Floor > 0`). |
| **8** | `MinTopUpAmount` | `min_topup_amount` | `numeric(14,2)` | `decimal` | `NOT NULL` | `1.00` | `Mutable` | الحد الأدنى المسموح لشحن المحفظة بهذه العملة (`> 0`). |
| **9** | `IsAllowedForFreight` | `is_allowed_for_freight` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | مسموحة لـ `Loads.LoadCurrency` (أجرة النقل). |
| **10** | `IsAllowedForCargoValue` | `is_allowed_for_cargo_value` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | مسموحة لـ `Loads.DeclaredCargoCurrencyCode` (قيمة البضاعة). |
| **11** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **12** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | حالة التفعيل. |
| **13** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | **(مضاف للاكتمال):** تاريخ الإضافة بتوقيت `UTC`. |
| **14** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | **(مضاف للاكتمال):** تاريخ آخر تعديل بتوقيت `UTC`. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **أحكام `CHECK` الهندسية والتجارية:**
  * `truck_types`: `structural_category IN ('Rigid', 'Articulated', 'Custom')`، و`default_max_payload_tons >= default_min_payload_tons >= 0`.
  * `trailer_types`: `max_payload_tons > 0` و`(standard_length_feet IS NULL OR standard_length_feet > 0)`.
  * `vehicle_presets`: قيد يمنع الفراغ الكلي للتجهيز، بحيث تكون مرتبطة بـ `truck_type_id` دائماً ولا تخلط بين `body_type_id` و`trailer_type_id` معاً بشكل متضارب (تتحقق الإدارة والباك اند من مطابقة `StructuralCategory`).
  * `currencies`: `currency_code ~ '^[A-Z]{3}$'` و`decimal_places BETWEEN 0 AND 4`.
* **منع الحذف الكاسر (`ON DELETE RESTRICT`):** كل مراجع `Loads` و`VehiclePresets` و`TrailerTypes` محمية بـ `ON DELETE RESTRICT`.

---

## 4. العلاقات والكاردينالية

* **`BodyTypes` (`1`) ──▶ `TrailerTypes` (`N` عبر `EquivalentBodyTypeId`)**
* **`TruckTypes` + `BodyTypes` + `TrailerTypes` ──▶ `VehiclePresets`**
* **`HandlingRequirements` (`M`) ◀──▶ `BodyTypes` (`N` عبر `HandlingRequirementBodyTypes`)**
* **`Currencies` (`1`) ──▶ `Loads` (`N`)**

---

## 5. الفهارس (`Indexes`)

| اسم الفهرس | الجدول والأعمدة | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `ix_truck_types_active` | `truck_types (is_active, sort_order)` | `Composite B-Tree` | قائمة الشاحنات النشطة |
| `ix_vehicle_presets_active_ui` | `vehicle_presets (is_active, visible_to_individual_shipper, sort_order)` | `Composite B-Tree` | البطاقات الجاهزة حسب نوع الشاحن |
| `ix_handling_req_active_ui` | `handling_requirements (is_active, visible_to_individual_shipper, applies_to_all_vehicles, sort_order)` | `Composite B-Tree` | فلترة شروط المناولة حسب المركبة والمستخدم |
| `ix_currencies_active_flags` | `currencies (is_active, is_allowed_for_freight, is_allowed_for_cargo_value, sort_order)` | `Composite B-Tree` | قوائم العملات المتاحة للأجرة مقابل قيمة البضاعة |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| تفرد الأكواد ونطاقات الحمولة والعملات والربط المرجعي | **PostgreSQL (`UNIQUE` / `CHECK` / `FK`)** | حماية سلامة الكتالوجات. |
| فلترة شروط المناولة عند اختيار المركبة | **.NET / Backend API** | عند اختيار `BodyTypeId` (أو `TrailerTypeId` ← `EquivalentBodyTypeId`): يُرجع الكتالوج كل شروط `AppliesToAllVehicles = true` + المرتبطة بذلك `BodyTypeId`. |
| التحقق من `RequiresTemperatureControl` وتوافق `StructuralCategory` في `VehiclePresets` و`Loads` | **.NET / EF Core (`Domain / Validator`)** | التأكد عند إنشاء/تعديل `VehiclePreset` أو نشر `Load` أن `Rigid` يأخذ `BodyType` و`Articulated` يأخذ `TrailerType`. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

| الاستخدام | `Shipper App` | `Shipper Web` | `Partner Web` | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|
| **إدارة المركبات والشروط والعملات** | `—` | `—` | `—` | `—` | `R/W` |
| **PH01: اختيار المركبة وشروط المناولة والعملة** | `R` (`VehiclePresets` مفلترة للفرد) | `R` (بطاقات + تركيب مخصص) | `R` (بطاقات + تركيب مخصص) | `—` | `R` |
| **PH03–PH09: عرض المواصفة والعملة في السوق والرحلة** | `R` | `R` | `R` | `R` | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

```sql
-- 1. Truck Types
CREATE TABLE administration.truck_types (
    truck_type_id               uuid            NOT NULL DEFAULT gen_random_uuid(),
    code                        text            NOT NULL,
    name_ar                     text            NOT NULL,
    name_en                     text            NOT NULL,
    structural_category         text            NOT NULL,
    requires_custom_description boolean         NOT NULL DEFAULT false,
    default_min_payload_tons    numeric(8,2)    NOT NULL DEFAULT 0,
    default_max_payload_tons    numeric(8,2)    NOT NULL,
    axle_count                  integer         NULL,
    icon_key                    text            NULL,
    sort_order                  integer         NOT NULL DEFAULT 0,
    is_active                   boolean         NOT NULL DEFAULT true,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_truck_types PRIMARY KEY (truck_type_id),
    CONSTRAINT uq_truck_types_code UNIQUE (code),
    CONSTRAINT chk_truck_types_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_truck_types_structural CHECK (structural_category IN ('Rigid', 'Articulated', 'Custom')),
    CONSTRAINT chk_truck_types_payload_range CHECK (
        default_min_payload_tons >= 0 AND default_max_payload_tons >= default_min_payload_tons
    ),
    CONSTRAINT chk_truck_types_axle_count CHECK (axle_count IS NULL OR axle_count > 0),
    CONSTRAINT chk_truck_types_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> '')
);

CREATE INDEX ix_truck_types_active
    ON administration.truck_types (is_active, sort_order);

-- 2. Body Types
CREATE TABLE administration.body_types (
    body_type_id                    uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    requires_temperature_control    boolean     NOT NULL DEFAULT false,
    icon_key                        text        NOT NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_body_types PRIMARY KEY (body_type_id),
    CONSTRAINT uq_body_types_code UNIQUE (code),
    CONSTRAINT chk_body_types_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_body_types_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

-- 3. Trailer Types
CREATE TABLE administration.trailer_types (
    trailer_type_id             uuid            NOT NULL DEFAULT gen_random_uuid(),
    code                        text            NOT NULL,
    name_ar                     text            NOT NULL,
    name_en                     text            NOT NULL,
    equivalent_body_type_id     uuid            NULL,
    standard_length_feet        numeric(6,2)    NULL,
    max_payload_tons            numeric(8,2)    NOT NULL,
    icon_key                    text            NOT NULL,
    sort_order                  integer         NOT NULL DEFAULT 0,
    is_active                   boolean         NOT NULL DEFAULT true,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_trailer_types PRIMARY KEY (trailer_type_id),
    CONSTRAINT fk_trailer_types_equiv_body FOREIGN KEY (equivalent_body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE RESTRICT,
    CONSTRAINT uq_trailer_types_code UNIQUE (code),
    CONSTRAINT chk_trailer_types_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_trailer_types_dimensions CHECK (
        max_payload_tons > 0 AND (standard_length_feet IS NULL OR standard_length_feet > 0)
    ),
    CONSTRAINT chk_trailer_types_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

-- 4. Vehicle Presets
CREATE TABLE administration.vehicle_presets (
    preset_id                       uuid        NOT NULL DEFAULT gen_random_uuid(),
    display_name_ar                 text        NOT NULL,
    display_name_en                 text        NOT NULL,
    truck_type_id                   uuid        NOT NULL,
    body_type_id                    uuid        NULL,
    trailer_type_id                 uuid        NULL,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_vehicle_presets PRIMARY KEY (preset_id),
    CONSTRAINT fk_vehicle_presets_truck FOREIGN KEY (truck_type_id)
        REFERENCES administration.truck_types (truck_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_vehicle_presets_body FOREIGN KEY (body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_vehicle_presets_trailer FOREIGN KEY (trailer_type_id)
        REFERENCES administration.trailer_types (trailer_type_id) ON DELETE RESTRICT,
    CONSTRAINT chk_vehicle_presets_names_nonempty CHECK (
        btrim(display_name_ar) <> '' AND btrim(display_name_en) <> ''
    )
);

CREATE INDEX ix_vehicle_presets_active_ui
    ON administration.vehicle_presets (is_active, visible_to_individual_shipper, sort_order);

-- 5. Handling Requirements Catalog
CREATE TABLE administration.handling_requirements (
    requirement_id                  uuid        NOT NULL DEFAULT gen_random_uuid(),
    code                            text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    applies_to_all_vehicles         boolean     NOT NULL DEFAULT false,
    requires_custom_description     boolean     NOT NULL DEFAULT false,
    visible_to_individual_shipper   boolean     NOT NULL DEFAULT true,
    icon_key                        text        NOT NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_handling_requirements PRIMARY KEY (requirement_id),
    CONSTRAINT uq_handling_requirements_code UNIQUE (code),
    CONSTRAINT chk_handling_requirements_code_format CHECK (code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_handling_requirements_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(icon_key) <> ''
    )
);

CREATE INDEX ix_handling_req_active_ui
    ON administration.handling_requirements (is_active, visible_to_individual_shipper, applies_to_all_vehicles, sort_order);

-- 6. Handling Requirement to BodyType Mapping
CREATE TABLE administration.handling_requirement_body_types (
    requirement_id  uuid        NOT NULL,
    body_type_id    uuid        NOT NULL,
    created_at_utc  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_handling_req_body_types PRIMARY KEY (requirement_id, body_type_id),
    CONSTRAINT fk_hrbt_requirement FOREIGN KEY (requirement_id)
        REFERENCES administration.handling_requirements (requirement_id) ON DELETE CASCADE,
    CONSTRAINT fk_hrbt_body_type FOREIGN KEY (body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE CASCADE
);

-- 7. Currencies Reference Catalog
CREATE TABLE administration.currencies (
    currency_code               char(3)         NOT NULL,
    name_ar                     text            NOT NULL,
    name_en                     text            NOT NULL,
    symbol_ar                   text            NOT NULL,
    symbol_en                   text            NOT NULL,
    decimal_places              smallint        NOT NULL DEFAULT 2,
    min_freight_amount          numeric(14,2)   NOT NULL DEFAULT 1.00,
    min_topup_amount            numeric(14,2)   NOT NULL DEFAULT 1.00,
    is_allowed_for_freight      boolean         NOT NULL DEFAULT true,
    is_allowed_for_cargo_value  boolean         NOT NULL DEFAULT true,
    sort_order                  integer         NOT NULL DEFAULT 0,
    is_active                   boolean         NOT NULL DEFAULT true,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_currencies PRIMARY KEY (currency_code),
    CONSTRAINT chk_currencies_iso_format CHECK (currency_code ~ '^[A-Z]{3}$'),
    CONSTRAINT chk_currencies_decimals CHECK (decimal_places BETWEEN 0 AND 4),
    CONSTRAINT chk_currencies_min_amounts CHECK (min_freight_amount > 0 AND min_topup_amount > 0),
    CONSTRAINT chk_currencies_names_nonempty CHECK (
        btrim(name_ar) <> '' AND btrim(name_en) <> '' AND btrim(symbol_ar) <> '' AND btrim(symbol_en) <> ''
    )
);

CREATE INDEX ix_currencies_active_flags
    ON administration.currencies (is_active, is_allowed_for_freight, is_allowed_for_cargo_value, sort_order);
```
