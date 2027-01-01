# مواصفة الجدول المركزي: `transport_requests.loads` (`Loads`)

> **الحالة:** معتمد (`APPROVED` — تم استكمال القرارات المعمارية وقرارات `/grill-me`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md)  
> **نطاق الوثيقة:** مواصفة `Database-First` الكاملة لجدول **`Loads`** وجدوليْه المرافقين المستحدثين (`LoadStatusHistory` و`LoadHandlingRequirements`).

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الخاصية | القيمة |
|---|---|
| **الاسم المنطقي (`C# Entity`)** | `Load` |
| **الاسم الفيزيائي (`PostgreSQL`)** | `transport_requests.loads` |
| **الموديول المالك (`Bounded Context`)** | `TransportRequests` |
| **المالك في دورة الحياة** | جذر المسودة والحمولة الموحدة (`Aggregate Root`) لمساري `ShipperLoad` (`ShipperApp` و`ShipperWeb`) و`Outbound` (`PartnerWeb`) |
| **تصنيف الجدول** | `Transactional Aggregate Root` |
| **عدد الأعمدة** | **51 عموداً** (33 عموداً من القاموس الأساسي المعتمد + 18 عموداً معتمداً لتغطية القراءة والتوسع والسلامة والتدقيق) |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionary` — عمود لكل صف)

> **مستويات الخصوصية (`Privacy Tier`):**  
> * `PublicMarket`: يظهر في سوق الشحنات العام بعد النشر (`Published`).  
> * `PostEscrow`: محجوب في السوق ولا يُكشف للسائق/الشريك الفائز إلا بعد اكتمال `100% Escrow Hold`.  
> * `OwnerOnly`: خاص بمنشئ الشحنة والإدارة فقط (محجوب دائماً عن السائقين).  
> * `Internal`: حقول نظامية وتقنية داخلية.

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# / EF Core Type` | `Nullable` | `Default` | من يولده | قابلية التعديل (`Mutability`) | الخصوصية | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|---|---|
| **1** | `LoadId` | `load_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | Backend (`UUIDv7`) / DB | `Immutable` | `PublicMarket` | المفتاح الأساسي التقني (`PK`) يُولد عند أول حفظ رسمي. |
| **2** | `PublicLoadNumber` | `public_load_number` | `text` | `string` | `NOT NULL` | `Sequence` (`HML-...`) | DB Sequence / Backend | `Immutable` | `PublicMarket` | الرقم المقروء الفريد للتواصل والفواتير والدعم (مثل `HML-26-001042`). |
| **3** | `OwnerAccountId` | `owner_account_id` | `uuid` | `Guid` | `NOT NULL` | — | Backend (Auth Context) | `Immutable` | `Internal` | حساب الشاحن (فرد/تجاري) أو شريك النقل في `Outbound`. مرجع منطقي لـ `identity.accounts` (دون `FK` وفق `ADR-DB-001`). |
| **4** | `LoadSource` | `load_source` | `text` | `LoadSource` (enum) | `NOT NULL` | — | Backend | `Immutable` | `Internal` | مصدر الشحنة: `ShipperLoad` (التطبيق/ويب الشاحن) أو `Outbound` (ويب شريك النقل). |
| **5** | `BookingModel` | `booking_model` | `text` | `BookingModel` (enum) | `NOT NULL` | `'Spot'` | Backend / Default | `DraftOnly` | `PublicMarket` | نموذج الحجز: `Spot` (افتراضي في `v1`)، ومهيأ لـ `Contract` مستقبلاً. |
| **6** | `SourceLoadId` | `source_load_id` | `uuid` | `Guid?` | `NULL` | `NULL` | Backend | `Immutable` | `OwnerOnly` | مرجع اختياري (`Self-FK`) إلى حمولة سابقة عند إنشاء شحنة جديدة كـ «تكرار من شحنة سابقة». |
| **7** | `LoadStatus` | `load_status` | `text` | `LoadStatus` (enum) | `NOT NULL` | `'Draft'` | Backend State Machine | `Mutable` (محكوم بالانتقالات) | `PublicMarket` | الحالة الكلية للشحنة وفق الحجز والضمان الفوري (`Draft`, `Published`, `Suspended`, `EscrowFunded`, `InTransit`, `Completed`, `Cancelled`, `Disputed`). |
| **8** | `DraftVersion` | `draft_version` | `integer` | `int` | `NOT NULL` | `1` | Backend / EF Concurrency | `Mutable` (`>= 1`) | `Internal` | عداد النسخة لمنع تعارض التعديل المتزامن بين الهاتف والويب (`[ConcurrencyCheck]`). |
| **9** | `IdempotencyKey` | `idempotency_key` | `text` | `string?` | `NULL` | `NULL` | Client / Backend | `Immutable` | `Internal` | مفتاح منع التكرار عند إعادة إرسال طلب إنشاء المسودة بسبب ضعف شبكة الجوال. |
| **10** | `FirstPublishedAtUtc` | `first_published_at_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | Backend | `SetOnce` (`Immutable` بعد التعيين) | `Internal` | لحظة أول نشر ناجح؛ يثبت حدوث النشر لقفل `PrimaryCargoCategoryId` في أي `Republish` لاحق. |
| **11** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | Backend / DB | `Immutable` | `PublicMarket` | تاريخ أول حفظ رسمي على الخادم بتوقيت `UTC`. |
| **12** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | Backend Interceptor | `Mutable` | `Internal` | تاريخ آخر حفظ أو انتقال حالة ناجح بتوقيت `UTC`. |
| **13** | `IsDeleted` | `is_deleted` | `boolean` | `bool` | `NOT NULL` | `false` | Backend | `Mutable` | `Internal` | الحذف المنطقي (`Soft Delete`): يُستخدم فقط لأي حمولة نُشرت سابقاً (`FirstPublishedAtUtc IS NOT NULL`)؛ أما المسودة التي لم تُنشر أبداً فتحذف فيزيائياً (`Hard Delete`). |
| **14** | `DeletedAtUtc` / `DeletedByActorUserId` / `DeletionReason` | `deleted_at_utc`, `deleted_by_actor_user_id`, `deletion_reason` | `timestamptz`, `uuid`, `text` | `DateTimeOffset?`, `Guid?`, `string?` | `NULL` | `NULL` | Backend | `Mutable` | `Internal` | وقت الحذف المنطقي ومنفذه وسببه بتوقيت `UTC` (مقيد بالتزامن مع `IsDeleted`). |
| **15** | `ShipperReferenceNumber` | `shipper_reference_number` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `OwnerOnly` | مرجع الشاحن الداخلي (مثل رقم الفاتورة `INV-902`)؛ متاح في `ShipperLoad` فقط وممنوع في `Outbound`. |
| **16** | `ExternalClientId` | `external_client_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `OwnerOnly` | مرجع لعميل محفوظ في `partner_clients` في وضع `Outbound` فقط؛ `NULL` للعميل العابر وممنوع في `ShipperLoad`. |
| **17** | `ExternalClientName` | `external_client_name` | `text` | `string?` | `NULL` | `NULL` | Backend Snapshot / User | `DraftOrPreAward` | `OwnerOnly` | اسم عميل مكتب النقل (لقطة تاريخية أو إدخال يدوي في `Outbound`) — إلزامي عند النشر في `Outbound` وممنوع في `ShipperLoad`. |
| **18** | `ExternalClientReference` | `external_client_reference` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `OwnerOnly` | رقم أمر التوريد للعميل الخارجي (مثل `PO-994`) في `Outbound` فقط، محجوب عن السوق والسائقين. |
| **19** | `PrimaryCargoCategoryId` | `primary_cargo_category_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User | `LockedAfterFirstPublish` | `PublicMarket` | التصنيف الرئيسي للبضاعة (`FK -> administration.cargo_categories`) — إلزامي عند النشر، ويُقفل نهائياً بعد `FirstPublishedAtUtc`. |
| **20** | `CustomCargoCategoryName` | `custom_cargo_category_name` | `text` | `string?` | `NULL` | `NULL` | User | `LockedAfterFirstPublish` | `PublicMarket` | اسم التصنيف المخصص؛ يُملأ إجبارياً فقط عند اختيار تصنيف `OTHER` (`RequiresCustomDescription = true`). |
| **21** | `WeightInputMode` | `weight_input_mode` | `text` | `WeightInputMode?` | `NULL` | `NULL` | Backend / User | `DraftOrPreAward` | `Internal` | نمط إدخال الوزن: `ItemizedWeightRequired` (مجموع أوزان الأصناف الموجبة) أو `EstimatedTotalWeightAllowed` (وزن إجمالي مباشر) وفق قرار `Conflict-B`. |
| **22** | `EnteredWeightValue` | `entered_weight_value` | `numeric(12,3)` | `decimal?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `OwnerOnly` | القيمة الرقمية الأصلية للوزن كما أدخلها المستخدم بوحدته المختارة قبل التحويل إلى `KG` لمنع أخطاء التقريب. |
| **23** | `PreferredWeightUnitId` | `preferred_weight_unit_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | وحدة الوزن المفضلة (`FK -> administration.measurement_units` من فئة `Weight`). |
| **24** | `EstimatedTotalWeightKg` | `estimated_total_weight_kg` | `numeric(12,2)` | `decimal?` | `NULL` | `NULL` | Backend Calculation | `DraftOrPreAward` | `PublicMarket` | الوزن الإجمالي المعياري بالكيلوجرام (`> 0` عند النشر) محسوباً من الأصناف أو من `EnteredWeightValue`. |
| **25** | `EstimatedTotalVolumeCbm` | `estimated_total_volume_cbm` | `numeric(10,3)` | `decimal?` | `NULL` | `NULL` | User / Backend | `DraftOrPreAward` | `PublicMarket` | الحجم الإجمالي بالمتر المكعب (`CBM`)؛ يُدخل مباشرة أو يُجمع من الأصناف ومخفي عن الشاحن الفرد. |
| **26** | `PickupWindowStartUtc` | `pickup_window_start_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | Backend Sync from `LoadLocations` | `DraftOrPreAward` | `PublicMarket` | ملخص بداية نافذة التحميل الأولى (`LoadLocations` هو الأصل). إلزامي عند النشر (`>= CreatedAtUtc`). |
| **27** | `PickupWindowEndUtc` | `pickup_window_end_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | Backend Sync from `LoadLocations` | `DraftOrPreAward` | `PublicMarket` | ملخص نهاية نافذة التحميل الأولى (`>= PickupWindowStartUtc`، تلقائياً `+2h` للشاحن الفرد). |
| **28** | `DeliveryDeadlineUtc` | `delivery_deadline_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | Backend Sync from `LoadLocations` | `DraftOrPreAward` | `PublicMarket` | ملخص الموعد المستهدف لآخر محطة تفريغ (`>= PickupWindowStartUtc`). |
| **29** | `EstimatedDistanceKm` | `estimated_distance_km` | `numeric(8,2)` | `decimal?` | `NULL` | `NULL` | Backend (`Valhalla/OSRM`) | `DraftOrPreAward` | `PublicMarket` | المسافة التقديرية للمسار بالكيلومتر (مع بديل Haversine الاحتياطي). |
| **30** | `EstimatedDurationMinutes` | `estimated_duration_minutes` | `integer` | `int?` | `NULL` | `NULL` | Backend (`Valhalla/OSRM`) | `DraftOrPreAward` | `PublicMarket` | المدة التقديرية للرحلة بالدقيقة وفق معامل سرعة الشاحنات الثقيلة (`HGV`). |
| **31** | `RoutePolyline` | `route_polyline` | `text` | `string?` | `NULL` | `NULL` | Backend (`Valhalla/OSRM`) | `DraftOrPreAward` | `PublicMarket` | خط المسار المشفر للعرض المجاني على خرائط `MapLibre`. |
| **32** | `RouteComputedAtUtc` | `route_computed_at_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | Backend | `DraftOrPreAward` | `Internal` | توقيت آخر حساب ناجح للمسار؛ يُصفَّر إلى `NULL` فور تعديل أي محطة في `LoadLocations` لإجبار إعادة الحساب قبل النشر. |
| **33** | `TruckTypeSelectionMode` | `truck_type_selection_mode` | `text` | `TruckSelectionMode` | `NOT NULL` | `'Standard'` | User / Backend | `DraftOrPreAward` | `PublicMarket` | أسلوب اختيار المركبة: `Standard` (من البطاقات الجاهزة — إلزامي للشاحن الفرد) أو `CustomCombination`. |
| **34** | `SelectedPresetId` | `selected_preset_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | البطاقة الجاهزة (`FK -> administration.vehicle_presets`) عند `Standard`؛ و`NULL` في التركيب المخصص. |
| **35** | `TruckTypeId` | `truck_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | Backend Copy / User | `DraftOrPreAward` | `PublicMarket` | فئة الشاحنة أو الرأس القاطر (`FK -> administration.truck_types`) — إلزامي عند النشر. |
| **36** | `CustomTruckSpecification` | `custom_truck_specification` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | مواصفة الشاحنة المخصصة؛ إلزامي عند اختيار نوع شاحنة `OTHER`. |
| **37** | `BodyTypeId` | `body_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | Backend Copy / User | `DraftOrPreAward` | `PublicMarket` | نوع الصندوق (`FK -> administration.body_types`) للشاحنات `Rigid` أو المكافئ. |
| **38** | `TrailerTypeId` | `trailer_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | Backend Copy / User | `DraftOrPreAward` | `PublicMarket` | نوع المقطورة (`FK -> administration.trailer_types`) في `Articulated`؛ دائماً `NULL` ومخفي عن الشاحن الفرد. |
| **39** | `RequiredTempMinC` | `required_temp_min_c` | `numeric(5,2)` | `decimal?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | الحد الأدنى/المستهدف لدرجة الحرارة المئوية (تُطلب فقط عند اختيار بدن `RequiresTemperatureControl = true`). |
| **40** | `RequiredTempMaxC` | `required_temp_max_c` | `numeric(5,2)` | `decimal?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | الحد الأعلى لدرجة الحرارة المئوية (اختياري للنطاق، `>= RequiredTempMinC`). |
| **41** | `TempControlMode` | `temp_control_mode` | `text` | `TempControlMode?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | نمط التبريد: `Continuous` (مستمر) أو `StartStop` (تشغيل/إيقاف)، مشروط بوجود `RequiredTempMinC`. |
| **42** | `RequiresSpecialPermit` | `requires_special_permit` | `boolean` | `bool` | `NOT NULL` | `false` | User / Backend Rule | `DraftOrPreAward` | `PublicMarket` | يشير إلى أن الحمولة تتطلب تصريح عبور أو سلامة خاص (مواد خطرة/مقيدة أو حمولة استثنائية). |
| **43** | `HandlingInstructions` | `handling_instructions` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | تعليمات وشروط المناولة الحرة الخاصة بالحمولة ككل (بالإضافة للشروط القياسية في `LoadHandlingRequirements`). |
| **44** | `DeclaredCargoValue` | `declared_cargo_value` | `numeric(14,2)` | `decimal?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `OwnerOnly` | قيمة البضاعة المصرح بها للتوثيق والبوليصة (ليست أجرة النقل)؛ مخفية عن الشاحن الفرد ومحجوبة تماماً عن السائقين في السوق. |
| **45** | `DeclaredCargoCurrencyCode` | `declared_cargo_currency_code` | `char(3)` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `OwnerOnly` | عملة قيمة البضاعة (`FK -> administration.currencies`) — إلزامية عند إدخال `DeclaredCargoValue`. |
| **46** | `IsNegotiable` | `is_negotiable` | `boolean` | `bool` | `NOT NULL` | `false` | User | `DraftOrPreAward` | `PublicMarket` | `false` = حجز فوري بسعر ثابت؛ `true` = قابلة لتقديم العروض (`OpenBidding`). |
| **47** | `FreightPriceAmount` | `freight_price_amount` | `numeric(12,2)` | `decimal?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | مبلغ أجرة النقل الأساسية (`> 0` عند النشر): نهائي للحجز المباشر أو استرشادي في المزاد. |
| **48** | `LoadCurrency` | `load_currency` | `char(3)` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PublicMarket` | عملة أجرة النقل والرحلة (`FK -> administration.currencies`) — إلزامي عند النشر وتُغلق عليها كافة الخطوات دون مصارفة. |
| **49** | `DraftAudience` | `draft_audience` | `text` | `string?` | `NULL` | `NULL` | User / Active Role Policy | `DraftOrPreAward` | `OwnerOnly` | نطاق النشر المفضل لهذه الحمولة وحدها: `AllProviders` أو `IndependentDriversOnly` أو `TransportPartnersOnly`. يمرر الإنشاء المتعدد قيمة واحدة وتُنسخ إلى كل حمولة مستقلة، ويحافظ التحديث من عميل قديم على القيمة الحالية. يتحقق الخادم من أهلية الدور الحية عند كل نشر/إعادة نشر؛ وعند غياب الاختيار أو عدم أهليته يستخدم افتراضي الدور النشط، ويرفض إذا لم يوجد نطاق مسموح. في `Outbound` يفرض `IndependentDriversOnly` عند الإنشاء والنشر؛ وتبقى القيمة `NULL` للمسودات القديمة حتى أول حفظ/نشر صالح. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **المفتاح الأساسي (`PK`):** `pk_loads` على `load_id`.
* **المفاتيح الخارجية الداخلية (`Internal FKs` داخل `transport_requests`):**
  * `fk_loads_external_client`: `external_client_id` ← `transport_requests.partner_clients(partner_client_id)` — **`ON DELETE RESTRICT`**
  * `fk_loads_source_load`: `source_load_id` ← `transport_requests.loads(load_id)` — **`ON DELETE SET NULL`**
* **المفاتيح الخارجية للكتالوجات (`Cross-Schema FKs` بموجب `ADR-DB-001` — كلها `ON DELETE RESTRICT`):**
  * `primary_cargo_category_id` ← `administration.cargo_categories(cargo_category_id)`
  * `preferred_weight_unit_id` ← `administration.measurement_units(unit_id)`
  * `selected_preset_id` ← `administration.vehicle_presets(preset_id)`
  * `truck_type_id` ← `administration.truck_types(truck_type_id)`
  * `body_type_id` ← `administration.body_types(body_type_id)`
  * `trailer_type_id` ← `administration.trailer_types(trailer_type_id)`
  * `declared_cargo_currency_code` ← `administration.currencies(currency_code)`
  * `load_currency` ← `administration.currencies(currency_code)`
* **المراجع المنطقية المعزولة (`Logical Refs` — بدون `FK`):**
  * `owner_account_id` ← `identity.accounts(account_id)` (يُتحقق منه عبر `IIdentityAccountReader`).
* **قيود التفرد (`Unique & Partial Unique Indexes`):**
  * `uq_loads_public_load_number`: تفرد تام على `public_load_number`.
  * `uq_loads_owner_idempotency`: تفرد جزئي على `(owner_account_id, idempotency_key) WHERE idempotency_key IS NOT NULL`.
* **قيود التحقق (`CHECK Constraints`):**
  * حصر قيم `load_source`, `booking_model`, `load_status`, `weight_input_mode`, `truck_type_selection_mode`, `temp_control_mode`.
  * اتساق `ShipperLoad` مع منع حقول `ExternalClient*`، واتساق `Outbound` مع منع `ShipperReferenceNumber`.
  * إيجابية الأوزان والأحجام والأسعار والمسافات، واتساق نوافذ الوقت، ونطاقات التبريد، وزوج `DeclaredCargoValue / DeclaredCargoCurrencyCode`.
  * اتساق الحذف المنطقي: `is_deleted = false <=> deleted_at_utc IS NULL AND deleted_by_actor_user_id IS NULL`.
  * **قيد جاهزية النشر (`chk_loads_publish_readiness`):** عندما `load_status <> 'Draft'` (باستثناء إلغاء مسودة لم تُنشر بعد: `load_status = 'Cancelled' AND first_published_at_utc IS NULL`)، يجب أن تكون كافة حقول النشر الأساسية غير فارغة ومستوفية للشروط (كشبكة أمان أخيرة في قاعدة البيانات).

---

## 4. العلاقات وحدود الـ `Aggregate` والجداول المرافقة المعتمدة

* **`Loads` (`1`) ──▶ `LoadItems` (`N`):** `ON DELETE CASCADE` (عند `Hard Delete` لمسودة لم تُنشر).
* **`Loads` (`1`) ──▶ `LoadLocations` (`N`):** `ON DELETE CASCADE` (مع تفعيل `PostGIS GEOGRAPHY(Point, 4326)`).
* **`Loads` (`1`) ──▶ `LoadHandlingRequirements` (`N`):** جدول تقاطع جديد معتمد يربط الحمولة بكتالوج `administration.handling_requirements`.
* **`Loads` (`1`) ──▶ `LoadStatusHistory` (`N`):** جدول تدقيق تاريخي غير قابل للتعديل أو الحذف (`Append-Only`) يسجل كل انتقال حالة لـ `LoadStatus` (بسبب التغيير ومنفذه ووقته).
* **`Loads` (`1`) ──▶ `LoadAttachments` (`N`):** *(للمرحلة التالية عند توثيق PH01-F06)* لتخزين صور البضاعة والوثائق الداعمة.
* **`Loads` (`1`) ──▶ `LoadPublishingCycles` (`N`) / `Bids` / `LoadAwards`:** عبر موديول `Marketplace` (`PH02–PH04` — مراجع منطقية أو FKs حسب قرار فصل موديول السوق لاحقاً).

---

## 5. الفهارس (`Indexes`) وأنماط الاستعلام

| اسم الفهرس | الأعمدة والشرط | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `uq_loads_public_load_number` | `(public_load_number)` | `UNIQUE B-Tree` | البحث الفوري برقم الشحنة المقروء `#HML-...` في الإدارة والدعم والفواتير |
| `uq_loads_owner_idempotency` | `(owner_account_id, idempotency_key) WHERE idempotency_key IS NOT NULL` | `Partial UNIQUE` | منع إنشاء مسودات مكررة عند إعادة الإرسال من تطبيق الجوال |
| `ix_loads_owner_status_updated` | `(owner_account_id, load_status, updated_at_utc DESC) WHERE is_deleted = false` | `Partial Composite` | شاشة «شحناتي» ومسودات الشاحن وشريك النقل مرتبة بالأحدث |
| `ix_loads_marketplace_published` | `(load_currency, truck_type_id, pickup_window_start_utc) WHERE load_status = 'Published' AND is_deleted = false` | `Partial Composite` | لوحة السوق المفتوح وتصفية العروض للسائقين والشركاء |
| `ix_loads_shipper_ref` | `(owner_account_id, shipper_reference_number) WHERE shipper_reference_number IS NOT NULL AND is_deleted = false` | `Partial Composite` | بحث الشاحن داخل شحناته برقم فاتورته الداخلي |
| `ix_loads_external_client` | `(external_client_id) WHERE external_client_id IS NOT NULL AND is_deleted = false` | `Partial B-Tree` | كشوفات حساب شريك النقل لعميل محفوظ معين |
| `ix_loads_admin_status_updated` | `(load_status, updated_at_utc DESC) WHERE is_deleted = false` | `Partial Composite` | لوحة الإدارة العالمية (`/operations/loads-marketplace`) لتصفية كل الحمولات بالحالة والأحدث |
| `ix_loads_custom_promotion` | `(updated_at_utc DESC) WHERE (custom_cargo_category_name IS NOT NULL OR custom_truck_specification IS NOT NULL) AND is_deleted = false` | `Partial B-Tree` | اكتشاف القيم المخصصة المعلقة للترقية في الكتالوجات |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| قيم `Enum` والنطاقات والتفرد وجاهزية النشر الأساسية | **PostgreSQL (`CHECK` / `UNIQUE` / `FK`)** | حماية سلامة البيانات على مستوى المحرك مهما كان مصدر الكتابة. |
| منع تعديل أو حذف سجل انتقالات الحالة (`LoadStatusHistory`) | **PostgreSQL (`BEFORE UPDATE OR DELETE Trigger`)** | حماية قانونية ومالية (`Append-Only Audit Trail`). |
| التزامن التفاؤلي عند تعديل المسودة بين الهاتف والويب | **EF Core + PostgreSQL** | عمود `draft_version` (`[ConcurrencyCheck]`)؛ عند التعارض يُعاد `409 Conflict`. |
| قواعد `OTHER` (`RequiresCustomDescription`) وتوافق المركبة والـ `Reefer` | **.NET / EF Core (`Application/Domain`)** | قراءة خصائص الكتالوج عبر العقود، والتحقق من إلزامية `Custom*` و`RequiredTempMinC` عند `RequiresTemperatureControl = true`. |
| قفل `PrimaryCargoCategoryId` بعد أول نشر (`FirstPublishedAtUtc`) | **.NET / EF Core (`Domain Invariant`)** | بمجرد تعيين `FirstPublishedAtUtc`، يرفض الكيان أي تغيير في `PrimaryCargoCategoryId`. |
| مزامنة ملخص التواريخ من `LoadLocations` + إعادة حساب الوزن وحساب المسار | **.NET / EF Core (`Command Handler`)** | تُحسب داخل نفس الـ Transaction؛ وتعديل أي محطة يصفر `route_computed_at_utc`. |
| إخفاء الحقول حسب المنصة والضمان المالي (`Masking`) | **.NET / EF Core (`DTO Projections`)** | استعلامات السوق للسائقين تُسقط الحقول (`Select`) بدون `declared_cargo_value`, `shipper_reference_number`, `external_client_*`. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

> **الرموز:** `R` قراءة • `W` إنشاء/تعديل • `M` **محجوب (`Masked`)** • `—` غير متاح في هذه المنصة/المرحلة.

| المرحلة | مجموعة الحقول / السلوك | `Shipper App` (فرد/تاجر) | `Shipper Web` (تاجر) | `Partner Web` (`Outbound` / شريك) | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|---|
| **PH01: الإنشاء والمسودة** | بيانات الشحنة الأساسية والوزن والموعد | `R/W` (مبسط للفرد، `+2h` تلقائياً) | `R/W` (كامل للتاجر) | `R/W` (`Outbound`) | `—` | `R` |
| **PH01: الإنشاء والمسودة** | `TrailerTypeId`, `EstimatedTotalVolumeCbm`, `DeclaredCargoValue` | `M` للفرد (`NULL`) / `R/W` للتاجر | `R/W` | `R/W` | `—` | `R` |
| **PH01: الإنشاء والمسودة** | `ExternalClientId/Name/Reference` | `M` (ممنوع في `ShipperLoad`) | `M` (ممنوع في `ShipperLoad`) | `R/W` (`Outbound` فقط) | `—` | `R` |
| **PH01: الحذف** | حذف المسودة (فيزيائي قبل أول نشر / منطقي بعده) | `W` (حذف مسودته) | `W` (حذف مسودته) | `W` (حذف مسودته) | `—` | `R` (سجل المنشور سابقاً) |
| **PH02: التحقق والنشر** | التحقق + تعيين `FirstPublishedAtUtc` + قفل التصنيف | `W` (أمر النشر) | `W` (أمر النشر) | `W` (أمر النشر) | `—` | `R` (إدارة التعليق/التنبيه) |
| **PH03: السوق والعروض** | عرض بطاقة الشحنة والوزن والمسار والتبريد وشروط المناولة | `R` (شحنته) | `R` (شحنته) | `R` (شحنته / وكمنافس في سوق الشركاء) | `R` (بطاقة السوق) | `R` |
| **PH03–PH04: قبل الضمان** | `DeclaredCargoValue`, `ShipperReferenceNumber`, `ExternalClient*` | `R` (للمالك فقط) | `R` (للمالك فقط) | `R` (للمالك فقط) | **`M` دائماً** | `R` |
| **PH05–PH08: بعد الضمان** | `LoadStatus` (`EscrowFunded` ← `InTransit` ← `Completed`) | `R` | `R` | `R` | `R` (وتحديث التنفيذ عبر `Trips`) | `R/W` (في النزاعات والتعليق) |
| **PH09: الإغلاق والتدقيق** | `LoadStatusHistory` + السجلات المقفلة/المحذوفة منطقياً | `R` (ملخص الحالة) | `R` (ملخص الحالة) | `R` (ملخص الحالة) | `R` (سجل رحلته) | `R` (التدقيق الكامل) |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي الكامل

> **ملاحظة تنفيذية:** الجداول التالية تفترض وجود `administration.*` و`transport_requests.partner_clients` وإضافة `postgis` في قاعدة البيانات.

```sql
-- 1. Schema & Extensions
CREATE SCHEMA IF NOT EXISTS transport_requests;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS postgis;

-- Sequence for human-readable PublicLoadNumber (e.g., HML-26-001042)
CREATE SEQUENCE IF NOT EXISTS transport_requests.seq_public_load_number
    AS BIGINT
    START WITH 1001
    INCREMENT BY 1;

-- 2. Main Aggregate Root Table: transport_requests.loads
CREATE TABLE transport_requests.loads (
    -- Identity & Ownership
    load_id                     uuid            NOT NULL DEFAULT gen_random_uuid(),
    public_load_number          text            NOT NULL DEFAULT (
                                    'HML-' || to_char(now() AT TIME ZONE 'UTC', 'YY') || '-' ||
                                    lpad(nextval('transport_requests.seq_public_load_number')::text, 6, '0')
                                ),
    owner_account_id            uuid            NOT NULL,
    load_source                 text            NOT NULL,
    booking_model               text            NOT NULL DEFAULT 'Spot',
    source_load_id              uuid            NULL,
    load_status                 text            NOT NULL DEFAULT 'Draft',
    draft_version               integer         NOT NULL DEFAULT 1,
    idempotency_key             text            NULL,
    first_published_at_utc      timestamptz     NULL,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz     NOT NULL DEFAULT now(),
    is_deleted                  boolean         NOT NULL DEFAULT false,
    deleted_at_utc              timestamptz     NULL,
    deleted_by_actor_user_id    uuid            NULL,
    deletion_reason             text            NULL,

    -- Shipper & Outbound Client References
    shipper_reference_number    text            NULL,
    external_client_id          uuid            NULL,
    external_client_name        text            NULL,
    external_client_reference   text            NULL,

    -- Cargo, Weight & Volume
    primary_cargo_category_id   uuid            NULL,
    custom_cargo_category_name  text            NULL,
    weight_input_mode           text            NULL,
    entered_weight_value        numeric(12,3)   NULL,
    preferred_weight_unit_id    uuid            NULL,
    estimated_total_weight_kg   numeric(12,2)   NULL,
    estimated_total_volume_cbm  numeric(10,3)   NULL,

    -- Time Windows & Computed Route Summary
    pickup_window_start_utc     timestamptz     NULL,
    pickup_window_end_utc       timestamptz     NULL,
    delivery_deadline_utc       timestamptz     NULL,
    estimated_distance_km       numeric(8,2)    NULL,
    estimated_duration_minutes  integer         NULL,
    route_polyline              text            NULL,
    route_computed_at_utc       timestamptz     NULL,

    -- Vehicle Configuration & Heavy-Haul Conditions
    truck_type_selection_mode   text            NOT NULL DEFAULT 'Standard',
    selected_preset_id          uuid            NULL,
    truck_type_id               uuid            NULL,
    custom_truck_specification  text            NULL,
    body_type_id                uuid            NULL,
    trailer_type_id             uuid            NULL,
    required_temp_min_c         numeric(5,2)    NULL,
    required_temp_max_c         numeric(5,2)    NULL,
    temp_control_mode           text            NULL,
    requires_special_permit     boolean         NOT NULL DEFAULT false,
    handling_instructions       text            NULL,

    -- Valuation & Freight Pricing
    declared_cargo_value        numeric(14,2)   NULL,
    declared_cargo_currency_code char(3)        NULL,
    is_negotiable               boolean         NOT NULL DEFAULT false,
    freight_price_amount        numeric(12,2)   NULL,
    load_currency               char(3)         NULL,
    draft_audience              text            NULL,

    -- Primary Key
    CONSTRAINT pk_loads PRIMARY KEY (load_id),

    -- Internal Foreign Keys
    CONSTRAINT fk_loads_external_client FOREIGN KEY (external_client_id)
        REFERENCES transport_requests.partner_clients (partner_client_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_source_load FOREIGN KEY (source_load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE SET NULL,

    -- Approved Cross-Schema Foreign Keys to Static Reference Catalogs (ADR-DB-001)
    CONSTRAINT fk_loads_cargo_category FOREIGN KEY (primary_cargo_category_id)
        REFERENCES administration.cargo_categories (cargo_category_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_weight_unit FOREIGN KEY (preferred_weight_unit_id)
        REFERENCES administration.measurement_units (unit_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_vehicle_preset FOREIGN KEY (selected_preset_id)
        REFERENCES administration.vehicle_presets (preset_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_truck_type FOREIGN KEY (truck_type_id)
        REFERENCES administration.truck_types (truck_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_body_type FOREIGN KEY (body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_trailer_type FOREIGN KEY (trailer_type_id)
        REFERENCES administration.trailer_types (trailer_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_declared_currency FOREIGN KEY (declared_cargo_currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_loads_load_currency FOREIGN KEY (load_currency)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,

    -- Closed Domain Enum Checks
    CONSTRAINT chk_loads_source CHECK (load_source IN ('ShipperLoad', 'Outbound')),
    CONSTRAINT chk_loads_booking_model CHECK (booking_model IN ('Spot', 'Contract')),
    CONSTRAINT chk_loads_status CHECK (load_status IN (
        'Draft', 'Published', 'Suspended',
        'EscrowFunded', 'InTransit', 'Completed', 'Cancelled', 'Disputed'
    )),
    CONSTRAINT chk_loads_weight_input_mode CHECK (
        weight_input_mode IS NULL OR weight_input_mode IN ('ItemizedWeightRequired', 'EstimatedTotalWeightAllowed')
    ),
    CONSTRAINT chk_loads_truck_selection_mode CHECK (
        truck_type_selection_mode IN ('Standard', 'CustomCombination')
    ),
    CONSTRAINT chk_loads_temp_control_mode CHECK (
        temp_control_mode IS NULL OR temp_control_mode IN ('Continuous', 'StartStop')
    ),
    CONSTRAINT chk_loads_draft_audience CHECK (
        draft_audience IS NULL OR draft_audience IN (
            'AllProviders', 'IndependentDriversOnly', 'TransportPartnersOnly'
        )
    ),

    -- Structural & Business Invariant Checks
    CONSTRAINT chk_loads_draft_version CHECK (draft_version >= 1),
    CONSTRAINT chk_loads_soft_delete_consistency CHECK (
        (is_deleted = false AND deleted_at_utc IS NULL AND deleted_by_actor_user_id IS NULL) OR
        (is_deleted = true  AND deleted_at_utc IS NOT NULL AND deleted_by_actor_user_id IS NOT NULL)
    ),
    CONSTRAINT chk_loads_source_field_isolation CHECK (
        (load_source = 'ShipperLoad' AND external_client_id IS NULL AND external_client_name IS NULL AND external_client_reference IS NULL)
        OR
        (load_source = 'Outbound' AND shipper_reference_number IS NULL)
    ),
    CONSTRAINT chk_loads_positive_metrics CHECK (
        (entered_weight_value IS NULL OR entered_weight_value > 0) AND
        (estimated_total_weight_kg IS NULL OR estimated_total_weight_kg > 0) AND
        (estimated_total_volume_cbm IS NULL OR estimated_total_volume_cbm > 0) AND
        (estimated_distance_km IS NULL OR estimated_distance_km >= 0) AND
        (estimated_duration_minutes IS NULL OR estimated_duration_minutes >= 0) AND
        (declared_cargo_value IS NULL OR declared_cargo_value >= 0) AND
        (freight_price_amount IS NULL OR freight_price_amount > 0)
    ),
    CONSTRAINT chk_loads_time_windows CHECK (
        (pickup_window_start_utc IS NULL OR pickup_window_end_utc IS NULL OR pickup_window_end_utc >= pickup_window_start_utc) AND
        (pickup_window_start_utc IS NULL OR delivery_deadline_utc IS NULL OR delivery_deadline_utc >= pickup_window_start_utc)
    ),
    CONSTRAINT chk_loads_temp_consistency CHECK (
        (required_temp_min_c IS NULL AND required_temp_max_c IS NULL AND temp_control_mode IS NULL)
        OR
        (required_temp_min_c IS NOT NULL AND temp_control_mode IS NOT NULL AND (required_temp_max_c IS NULL OR required_temp_max_c >= required_temp_min_c))
    ),
    CONSTRAINT chk_loads_declared_cargo_currency CHECK (
        declared_cargo_value IS NULL OR declared_cargo_currency_code IS NOT NULL
    ),
    CONSTRAINT chk_loads_publish_readiness CHECK (
        load_status = 'Draft'
        OR (load_status = 'Cancelled' AND first_published_at_utc IS NULL)
        OR (
            first_published_at_utc IS NOT NULL
            AND primary_cargo_category_id IS NOT NULL
            AND weight_input_mode IS NOT NULL
            AND estimated_total_weight_kg IS NOT NULL AND estimated_total_weight_kg > 0
            AND pickup_window_start_utc IS NOT NULL
            AND pickup_window_end_utc IS NOT NULL
            AND load_currency IS NOT NULL
            AND (load_source <> 'Outbound' OR (external_client_name IS NOT NULL AND btrim(external_client_name) <> ''))
            AND (
                is_negotiable = true
                OR (
                    freight_price_amount IS NOT NULL AND freight_price_amount > 0
                    AND truck_type_id IS NOT NULL
                    AND (body_type_id IS NOT NULL OR trailer_type_id IS NOT NULL OR custom_truck_specification IS NOT NULL)
                )
            )
        )
    )
);

-- Indexes for transport_requests.loads
CREATE UNIQUE INDEX uq_loads_public_load_number
    ON transport_requests.loads (public_load_number);

CREATE UNIQUE INDEX uq_loads_owner_idempotency
    ON transport_requests.loads (owner_account_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

CREATE INDEX ix_loads_owner_status_updated
    ON transport_requests.loads (owner_account_id, load_status, updated_at_utc DESC)
    WHERE is_deleted = false;

CREATE INDEX ix_loads_marketplace_published
    ON transport_requests.loads (load_currency, truck_type_id, pickup_window_start_utc)
    WHERE load_status = 'Published' AND is_deleted = false;

CREATE INDEX ix_loads_shipper_ref
    ON transport_requests.loads (owner_account_id, shipper_reference_number)
    WHERE shipper_reference_number IS NOT NULL AND is_deleted = false;

CREATE INDEX ix_loads_external_client
    ON transport_requests.loads (external_client_id)
    WHERE external_client_id IS NOT NULL AND is_deleted = false;

CREATE INDEX ix_loads_admin_status_updated
    ON transport_requests.loads (load_status, updated_at_utc DESC)
    WHERE is_deleted = false;

CREATE INDEX ix_loads_custom_promotion
    ON transport_requests.loads (updated_at_utc DESC)
    WHERE (custom_cargo_category_name IS NOT NULL OR custom_truck_specification IS NOT NULL)
      AND is_deleted = false;

-- 3. Companion Table: Append-Only Status Audit History
CREATE TABLE transport_requests.load_status_history (
    history_id                  uuid        NOT NULL DEFAULT gen_random_uuid(),
    load_id                     uuid        NOT NULL,
    from_status                 text        NULL,
    to_status                   text        NOT NULL,
    changed_by_account_id       uuid        NULL,
    changed_by_actor_user_id    uuid        NULL,
    actor_role                  text        NOT NULL,
    reason_code                 text        NULL,
    reason_notes                text        NULL,
    occurred_at_utc             timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_load_status_history PRIMARY KEY (history_id),
    CONSTRAINT fk_load_status_history_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE RESTRICT,
    CONSTRAINT chk_load_status_history_from CHECK (from_status IS NULL OR from_status IN (
        'Draft', 'Published', 'Suspended',
        'EscrowFunded', 'InTransit', 'Completed', 'Cancelled', 'Disputed'
    )),
    CONSTRAINT chk_load_status_history_to CHECK (to_status IN (
        'Draft', 'Published', 'Suspended',
        'EscrowFunded', 'InTransit', 'Completed', 'Cancelled', 'Disputed'
    )),
    CONSTRAINT chk_load_status_history_actor_role CHECK (actor_role IN (
        'ShipperOwner', 'PartnerDispatcher', 'Driver', 'Admin', 'FinanceAdmin', 'SuperAdmin', 'System'
    )),
    CONSTRAINT chk_load_status_history_actor_identity CHECK (
        changed_by_account_id IS NOT NULL
        OR changed_by_actor_user_id IS NOT NULL
        OR actor_role = 'System'
    )
);

CREATE INDEX ix_load_status_history_load_time
    ON transport_requests.load_status_history (load_id, occurred_at_utc DESC);

-- Append-Only Protection Trigger
CREATE OR REPLACE FUNCTION transport_requests.fn_prevent_mutation_append_only()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Table %.% is append-only; % operations are forbidden.',
        TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP;
END;
$$;

CREATE TRIGGER trg_load_status_history_append_only
    BEFORE UPDATE OR DELETE ON transport_requests.load_status_history
    FOR EACH ROW
    EXECUTE FUNCTION transport_requests.fn_prevent_mutation_append_only();

-- 4. Companion Table: Load Selected Handling Requirements
-- (References administration.handling_requirements approved in ADR-DB-001)
CREATE TABLE transport_requests.load_handling_requirements (
    load_id             uuid        NOT NULL,
    requirement_id      uuid        NOT NULL,
    is_mandatory        boolean     NOT NULL DEFAULT true,
    created_at_utc      timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_load_handling_requirements PRIMARY KEY (load_id, requirement_id),
    CONSTRAINT fk_lhr_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE CASCADE,
    CONSTRAINT fk_lhr_requirement FOREIGN KEY (requirement_id)
        REFERENCES administration.handling_requirements (requirement_id) ON DELETE RESTRICT
);
```

> **تنبيه معماري دقيق حول سياسة الحذف في `load_status_history`:**  
> لاحظ أن `fk_load_status_history_load` يستخدم `ON DELETE RESTRICT` عمداً: إذا كانت المسودة لم تُنشر أبداً (`first_published_at_utc IS NULL`) وأردت `Hard Delete` لها، يجب إما ألا تُسجَّل حالات `Draft` في `load_status_history` أصلاً (بل يبدأ التسجيل من أول انتقال فعلي إلى `Published`، وهو الأنظف!)، أو استخدام `ON DELETE CASCADE` للسجل التاريخي لمسودة غير منشورة. **المعتمد هندسياً في هذا القالب:** يبدأ التسجيل في `load_status_history` من لحظة أول نشر (`Draft -> Published` وما بعده)، وبذلك يظل `Hard Delete` للمسودات التي لم تُنشر متاحاً وسليماً دون أي تعارض مع `ON DELETE RESTRICT`!
