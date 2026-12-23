# مواصفة جدولَيْ دورة النشر ولقطة النشر: `LoadPublishingCycles` و`LoadPublishingSnapshots` (`marketplace`)

> **الحالة:** معتمد (`APPROVED` — تم حسم قرارات `/grill-me` ومواءمة قواعد `PH02–PH03` و`CONF-01` و`CONF-02`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md)  
> **الموديول المالك:** `Marketplace` (`marketplace` Schema) — معزول عن `transport_requests` دون `Cross-Schema FK` بين الموديولين التشغيليين.

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الخاصية | جدول دورات النشر (`LoadPublishingCycles`) | جدول لقطات النشر (`LoadPublishingSnapshots`) |
|---|---|---|
| **الاسم المنطقي (`C# Entity`)** | `LoadPublishingCycle` | `LoadPublishingSnapshot` |
| **الاسم الفيزيائي (`PostgreSQL`)** | `marketplace.load_publishing_cycles` | `marketplace.load_publishing_snapshots` |
| **الموديول المالك** | `Marketplace` | `Marketplace` |
| **الدور في الـ `Aggregate`** | جذر دورة المنافسة (`Aggregate Root`)؛ يدير الحالة والجمهور ونطاق التوزيع وموعد الإغلاق | لقطة مجمدة غير قابلة للتعديل (`1:1 Immutable Snapshot`) تخدم قراءة السوق السريعة وتحفظ شروط الدورة تاريخياً |
| **تصنيف الجدول** | `Transactional Aggregate Root` | `Immutable Snapshot (Append-Only)` |
| **عدد الأعمدة** | **38 عموداً** *(تشمل تمديد `Anti-Sniping` وتدقيق التعليق والإغلاق الإداري)* | **38 عموداً** *(تشمل `OriginLogisticsHubId` و`DestinationLogisticsHubId`)* |
| **جدول مرافق** | **`marketplace.load_holds`** (`17 عموداً`) — سجل أسباب التعليق والتجميد المتزامنة (`Operational` / `Financial` / `Compliance_CR`) دون طمس بعضها | — |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionaries`)

### أ) جدول دورات النشر (`LoadPublishingCycles` — `marketplace.load_publishing_cycles`) — 38 عموداً + جدول القيود `LoadHolds` (17 عموداً)

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|
| **1** | `PublishingCycleId` | `publishing_cycle_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | المعرّف الرسمي لدورة النشر (`PK`). |
| **2** | `LoadId` | `load_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | مرجع منطقي للحمولة في `transport_requests.loads` (دون `Cross-Schema FK`). |
| **3** | `OwnerAccountId` | `owner_account_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | الحساب المالك للحمولة (شاحن أو شريك نقل في `Outbound` — ثابت لا يتغير). |
| **4** | `PublishedByActorUserId` | `published_by_actor_user_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | معرّف المستخدم الفعلي الذي نفّذ النشر (المالك في `v1`، ومهيأ للموظف المفوض في `v2`). |
| **5** | `CycleNumber` | `cycle_number` | `integer` | `int` | `NOT NULL` | — | `Immutable` | الرقم التسلسلي للدورة على نفس الحمولة (`1, 2, 3...`, `UNIQUE(LoadId, CycleNumber)`). |
| **6** | `CycleVersion` | `cycle_version` | `integer` | `int` | `NOT NULL` | `1` | `Mutable` (`>= 1`) | عداد النسخة للتزامن التفاؤلي والقفل الذري عند الترسية أو الإغلاق أو التعليق (`[ConcurrencyCheck]`). |
| **7** | `CycleStatus` | `cycle_status` | `text` | `PublishingCycleStatus` | `NOT NULL` | `'Published'` | `Mutable` | حالة الدورة: `Published`, `Suspended`, `Awarded`, `BiddingExpired`, `BiddingClosed`, `ClosedByMaterialEdit`, `ClosedByAdmin`. |
| **8** | `PricingMode` | `pricing_mode` | `text` | `LoadPricingMode` | `NOT NULL` | — | `Immutable` | نمط التسعير في هذه الدورة فقط: `OpenBidding` أو `FixedPriceInstantBook` (ثابت طوال الدورة). |
| **9** | `Audience` | `audience` | `text` | `LoadAudience` | `NOT NULL` | — | `Immutable` | الجمهور المستهدف (`CONF-01`): `AllProviders`, `IndependentDriversOnly`, `TransportPartnersOnly`. |
| **10** | `DistributionScope` | `distribution_scope` | `text` | `DistributionScope` | `NOT NULL` | — | `Immutable` | خطة التوزيع: `OpenMarketplaceOnly`, `PrivateNetworkOnly`, `NetworkThenMarketplace`. |
| **11** | `CurrentDistributionPhase` | `current_distribution_phase` | `text` | `DistributionPhase` | `NOT NULL` | — | `Mutable` (مرة واحدة) | مرحلة التوزيع الحالية: `PrivateNetwork` أو `OpenMarketplace` (تتحول داخل نفس الدورة في `CONF-02`). |
| **12** | `NetworkOwnerAccountId` | `network_owner_account_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Immutable` | حساب صاحب شبكة السائقين المستهدفة عند اختيار `PrivateNetworkOnly` أو `NetworkThenMarketplace`. |
| **13** | `NetworkPhaseDurationMinutes` | `network_phase_duration_minutes` | `integer` | `int?` | `NULL` | `NULL` | `Immutable` | مدة نافذة الشبكة الخاصة بالدقائق قبل التحول إلى السوق المفتوح (`> 0` في `NetworkThenMarketplace`). |
| **14** | `NetworkPhaseDeadlineUtc` | `network_phase_deadline_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | `Immutable` | وقت انتهاء نافذة الشبكة الخاصة؛ بعده تصبح الحمولة متاحة للسوق فوراً حتى قبل عمل المجدول. |
| **15** | `TransitionedToOpenMarketAtUtc` | `transitioned_to_open_market_at_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | `SetOnce` | وقت تثبيت التحول الفعلي من الشبكة الخاصة إلى السوق المفتوح بتوقيت `UTC`. |
| **16** | `OriginalBiddingDeadlineUtc` / `BiddingDeadlineUtc` / `BiddingExtensionCount` | `original_bidding_deadline_utc`, `bidding_deadline_utc`, `bidding_extension_count` | `timestamptz`, `timestamptz`, `integer` | `DateTimeOffset?`, `DateTimeOffset?`, `int` | `NULL` / `0` | `Mutable (Anti-Sniping)` | موعد الإغلاق الأصلي والحالي وعدد تمديدات `Anti-Sniping` المضبوطة من `SystemSettings` (إلزامي `bidding_deadline_utc` في `OpenBidding`). |
| **17** | `PublishedAtUtc` | `published_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | وقت فتح دورة النشر بتوقيت `UTC`. |
| **18–23** | حقول التعليق والاستئناف والإغلاق الإداري | `suspended_at_utc`, `suspended_by_actor_user_id`, `suspension_reason_code`, `suspension_notes`, `resumed_at_utc`, `resumed_by_actor_user_id`, `resume_notes`, `closed_at_utc`, `closed_by_actor_user_id`, `closed_by_actor_role`, `close_reason_code`, `close_notes` | `timestamptz / uuid / text` | `...` | `NULL` | `NULL` | `Mutable / SetOnce` | طوابع ومنفذو وأسباب التعليق والاستئناف والإغلاق، مع إلزام `ClosedByActorRole IN ('Admin', 'FinanceAdmin', 'SuperAdmin')` عند `ClosedByAdmin` (تُسندها سجلات القيود المستقلة في `marketplace.load_holds`). |
| **24** | `IdempotencyKey` | `idempotency_key` | `text` | `string?` | `NULL` | `NULL` | `Immutable` | مفتاح منع تكرار إنشاء دورة نشر جديدة عند إعادة إرسال طلب النشر. |
| **25** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ إنشاء السجل بتوقيت `UTC`. |
| **26** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تحديث بتوقيت `UTC`. |
| **27** | `SettingsVersionSnapshot` | `settings_version_snapshot` | `integer` | `int` | `NOT NULL` | `1` | `Immutable` | رقم نسخة `SystemSettings` الملتقط لحظة النشر لمنع الأثر الرجعي. |
| **28** | `OwnerCommissionRateSnapshot` | `owner_commission_rate_snapshot` | `numeric(5,4)` | `decimal` | `NOT NULL` | `0` | `Immutable` | نسبة عمولة المالك الملتقطة عند النشر من `ActorOperationPolicies`. |
| **29** | `ProviderCommissionRateSnapshot` | `provider_commission_rate_snapshot` | `numeric(5,4)` | `decimal` | `NOT NULL` | `0` | `Immutable` | نسبة عمولة الناقل الملتقطة عند النشر. |
| **30** | `PreHoldOperationId` | `pre_hold_operation_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Immutable` | مرجع منطقي إلى `finance.escrow_operations` لحجز النشر الاحترازي في `FixedPriceInstantBook` (و`NULL` في `OpenBidding`). |

---

### ب) جدول لقطات النشر (`LoadPublishingSnapshots` — `marketplace.load_publishing_snapshots`) — 38 عموداً

*(بالإضافة إلى جدول **`marketplace.load_holds`** — 17 عموداً لحفظ التجميد التشغيلي `Operational` لـ `Admin`، والتجميد المالي `Financial` لـ `FinanceAdmin`، وتعليق السجل التجاري `Compliance_CR` من نظام الحسابات دون تصادم؛ والسكريبت الفيزيائي الكامل موجود في [03-init-marketplace.sql](../sql/03-init-marketplace.sql)).*

> **قاعدة أمان حرجة (`Data Masking`):** يُمنع منعاً باتاً تخزين أي بيانات محجوبة قبل الضمان (`ContactPhone`, `ContactName`, `AddressLine`, `LocationLandmarkNotes`, `SupportingDocuments`, `DeclaredCargoValue`, `ShipperReferenceNumber`, `ExternalClientName/Reference`) أو إحداثيات محطات التفريغ الدقيقة داخل هذا الجدول!

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | الخطوط والبحث / الدور الوظيفي |
|---:|---|---|---|---|---|---|
| **1** | `PublishingCycleId` | `publishing_cycle_id` | `uuid` | `Guid` | `NOT NULL` | المفتاح الأساسي والربط `1:1` مع `load_publishing_cycles` (`PK, FK`). |
| **2** | `LoadId` | `load_id` | `uuid` | `Guid` | `NOT NULL` | معرّف الحمولة المنطقي. |
| **3** | `PublicLoadNumber` | `public_load_number` | `text` | `string` | `NOT NULL` | الرقم المقروء `#HML-...` للعرض في بطاقة السوق. |
| **4** | `LoadSource` | `load_source` | `text` | `string` | `NOT NULL` | `ShipperLoad` أو `Outbound`. |
| **5** | `BookingModel` | `booking_model` | `text` | `string` | `NOT NULL` | `Spot` أو `Contract`. |
| **6** | `PrimaryCargoCategoryId` | `primary_cargo_category_id` | `uuid` | `Guid` | `NOT NULL` | مرجع التصنيف (`FK -> administration.cargo_categories` وفق `ADR-DB-001`). |
| **7** | `CustomCargoCategoryName` | `custom_cargo_category_name` | `text` | `string?` | `NULL` | اسم التصنيف المخصص لـ `OTHER` وقت النشر. |
| **8** | `EstimatedTotalWeightKg` | `estimated_total_weight_kg` | `numeric(12,2)` | `decimal` | `NOT NULL` | الوزن المعتمد بالكيلوجرام (`> 0`) للفلترة بسعة الشاحنة. |
| **9** | `EstimatedTotalVolumeCbm` | `estimated_total_volume_cbm` | `numeric(10,3)` | `decimal?` | `NULL` | الحجم التقديري بالمتر المكعب. |
| **10** | `TruckTypeSelectionMode` | `truck_type_selection_mode` | `text` | `string` | `NOT NULL` | `Standard` أو `CustomCombination`. |
| **11** | `TruckTypeId` | `truck_type_id` | `uuid` | `Guid?` | `NULL` | فئة الشاحنة المطلوبة (`FK -> administration.truck_types`؛ يمكن أن تكون `NULL` فقط في `OpenBidding` عند خيار «يقترحه الناقل» وفق السطر 640). |
| **12** | `CustomTruckSpecification` | `custom_truck_specification` | `text` | `string?` | `NULL` | مواصفة الشاحنة المخصصة عند `OTHER`. |
| **13** | `BodyTypeId` | `body_type_id` | `uuid` | `Guid?` | `NULL` | نوع البدن (`FK -> administration.body_types`). |
| **14** | `TrailerTypeId` | `trailer_type_id` | `uuid` | `Guid?` | `NULL` | نوع المقطورة (`FK -> administration.trailer_types`). |
| **15** | `RequiredTempMinC` | `required_temp_min_c` | `numeric(5,2)` | `decimal?` | `NULL` | الحد الأدنى لدرجة التبريد المطلوبة. |
| **16** | `RequiredTempMaxC` | `required_temp_max_c` | `numeric(5,2)` | `decimal?` | `NULL` | الحد الأعلى لدرجة التبريد المطلوبة. |
| **17** | `TempControlMode` | `temp_control_mode` | `text` | `string?` | `NULL` | `Continuous` أو `StartStop`. |
| **18** | `RequiresSpecialPermit` | `requires_special_permit` | `boolean` | `bool` | `NOT NULL` | علم يتطلب تصريح مرور/سلامة. |
| **19** | `FreightPriceAmount` | `freight_price_amount` | `numeric(12,2)` | `decimal?` | `NULL` | السعر الثابت في الحجز الفوري (`> 0` إجباري) أو الميزانية الاسترشادية في المزايدة. |
| **20** | `LoadCurrency` | `load_currency` | `char(3)` | `string` | `NOT NULL` | العملة المغلقة للدورة (`FK -> administration.currencies`). |
| **21** | `OriginRegionId` | `origin_region_id` | `uuid` | `Guid` | `NOT NULL` | محافظة الانطلاق (`FK -> administration.regions`). |
| **22** | `OriginCityId` | `origin_city_id` | `uuid` | `Guid?` | `NULL` | مدينة الانطلاق (`FK -> administration.cities`؛ اختيارية عند التحديد المباشر عبر `OriginLogisticsHubId`). |
| **23** | `OriginLogisticsHubId` | `origin_logistics_hub_id` | `uuid` | `Guid?` | `NULL` | مرفق الانطلاق اللوجستي العام (`FK -> administration.logistics_hubs`؛ أحد `OriginCityId` أو `OriginLogisticsHubId` إلزامي). |
| **24** | `OriginDistrictId` | `origin_district_id` | `uuid` | `Guid?` | `NULL` | مديرية/حي الانطلاق (`FK -> administration.districts`). |
| **25** | `OriginSearchPoint` | `origin_search_point` | `geography(Point,4326)` | `Point` | `NOT NULL` | **نقطة بحث جغرافية (`PostGIS`) للرادار فقط** (مركز المدينة/المرفق، وليس دبوس المستودع السري!). |
| **26** | `DestinationRegionId` | `destination_region_id` | `uuid` | `Guid` | `NOT NULL` | محافظة الوصول (`FK -> administration.regions`). |
| **27** | `DestinationCityId` | `destination_city_id` | `uuid` | `Guid?` | `NULL` | مدينة الوصول (`FK -> administration.cities`؛ اختيارية عند التحديد عبر `DestinationLogisticsHubId`). |
| **28** | `DestinationLogisticsHubId` | `destination_logistics_hub_id` | `uuid` | `Guid?` | `NULL` | مرفق الوصول اللوجستي العام (`FK -> administration.logistics_hubs`؛ أحد `DestinationCityId` أو `DestinationLogisticsHubId` إلزامي). |
| **29** | `DestinationDistrictId` | `destination_district_id` | `uuid` | `Guid?` | `NULL` | مديرية/حي الوصول (`FK -> administration.districts`). |
| **30** | `StopCount` | `stop_count` | `integer` | `int` | `NOT NULL` | عدد المحطات (`>= 2`). |
| **31** | `PickupWindowStartUtc` | `pickup_window_start_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | بداية نافذة التحميل. |
| **32** | `PickupWindowEndUtc` | `pickup_window_end_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | نهاية نافذة التحميل. |
| **33** | `DeliveryDeadlineUtc` | `delivery_deadline_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | الموعد المستهدف للتسليم. |
| **34** | `EstimatedDistanceKm` | `estimated_distance_km` | `numeric(8,2)` | `decimal?` | `NULL` | المسافة التقريبية بالكيلومتر. |
| **35** | `EstimatedDurationMinutes` | `estimated_duration_minutes` | `integer` | `int?` | `NULL` | المدة التقديرية بالدقيقة. |
| **36** | `RoutePolyline` | `route_polyline` | `text` | `string?` | `NULL` | خط المسار التقريبي للعرض على الخريطة في السوق. |
| **37** | `SnapshotPayload` | `snapshot_payload` | `jsonb` | `string` (JSON) | `NOT NULL` | حزمة `jsonb` مجمدة تحوي ملخص الأصناف العام، شروط المناولة، أسماء المدن/المرافق والروابط الإدارية وقت النشر، ومفاتيح صور البضاعة العامة فقط. |
| **38** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | وقت تجميد اللقطة بتوقيت `UTC` (المجموع الفعلي = **38 عموداً**). |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **منع تعدد الدورات النشطة لنفس الحمولة (`uq_lpc_active_per_load`):**
  فهرس فريد جزئي على `load_publishing_cycles (load_id) WHERE cycle_status IN ('Published', 'Suspended')`.
* **تسلسل الدورات (`uq_lpc_load_cycle_number`):** `UNIQUE (load_id, cycle_number)`.
* **حماية ثبات اللقطة (`trg_load_publishing_snapshots_immutable`):** `BEFORE UPDATE OR DELETE Trigger` يمنع أي تعديل أو حذف في `load_publishing_snapshots`.
* **المفاتيح الخارجية للكتالوجات (`ADR-DB-001`) والاتساق الجغرافي:** مراجع التصنيف، الشاحنة، العملة، المحافظات، المدن، والمرافق اللوجستية في `load_publishing_snapshots` مرتبطة بـ `administration.*` عبر `ON DELETE RESTRICT`، مع قيود `chk_lps_origin_location_ref` و`chk_lps_dest_location_ref` لضمان وجود مدينة أو مرفق لوجستي على الأقل لكل من الانطلاق والوصول.
* **اتساق خطة التوزيع والمواعيد:** في `load_publishing_cycles` قيود `CHECK` تضمن وجود `NetworkOwnerAccountId` و`NetworkPhaseDeadlineUtc` في `NetworkThenMarketplace`، ووجود `BiddingDeadlineUtc` في `OpenBidding`.

---

## 4. العلاقات والكاردينالية

* **`LoadPublishingCycles` (`1`) ──▶ `LoadPublishingSnapshots` (`1`):** علاقة `1:1` إلزامية ذرية عند النشر (`ON DELETE RESTRICT`).
* **`LoadPublishingCycles` (`1`) ──▶ `Bids` (`N`):** كل عرض في الدورة التالية يُربط بـ `PublishingCycleId` لعزل دورات المزايدة بالكامل.
* **`LoadPublishingCycles` (`1`) ──▶ `LoadAwards` (`0..1`):** عند نجاح الترسية، تُغلق الدورة إلى `Awarded` وتُنشأ الترسية.

---

## 5. الفهارس (`Indexes`) وأنماط الاستعلام

| اسم الفهرس | الجدول والأعمدة | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `uq_lpc_active_per_load` | `load_publishing_cycles (load_id) WHERE cycle_status IN ('Published', 'Suspended')` | `Partial UNIQUE` | ضمان عدم وجود دورتين مفتوحتين أو معلقتين لنفس الشحنة |
| `uq_lpc_load_cycle_number` | `load_publishing_cycles (load_id, cycle_number)` | `UNIQUE B-Tree` | تسلسل الدورات وحماية الترتيب |
| `ix_lpc_active_board` | `load_publishing_cycles (cycle_status, audience, current_distribution_phase, bidding_deadline_utc)` | `Composite B-Tree` | تصفية الدورات المفتوحة ووظيفة إغلاق المزايدات المنتهية |
| `ix_lpc_network_transition` | `load_publishing_cycles (network_phase_deadline_utc) WHERE cycle_status = 'Published' AND distribution_scope = 'NetworkThenMarketplace' AND current_distribution_phase = 'PrivateNetwork'` | `Partial B-Tree` | التقاط الدورات التي حان وقت انتقالها للسوق المفتوح |
| `ix_lps_market_filter` | `load_publishing_snapshots (origin_city_id, destination_city_id, load_currency, truck_type_id, pickup_window_start_utc) WHERE origin_city_id IS NOT NULL AND destination_city_id IS NOT NULL` | `Partial B-Tree` | البحث السريع بالمدن في السوق المفتوح بدون أي `JOIN` مع `transport_requests` |
| `ix_lps_hub_market_filter` | `load_publishing_snapshots (origin_logistics_hub_id, destination_logistics_hub_id, load_currency, truck_type_id, pickup_window_start_utc) WHERE origin_logistics_hub_id IS NOT NULL OR destination_logistics_hub_id IS NOT NULL` | `Partial B-Tree` | الفلترة السريعة بالمرافق اللوجستية (الموانئ والمنافذ والمناطق الصناعية) |
| `ix_lps_region_market_filter` | `load_publishing_snapshots (origin_region_id, destination_region_id, load_currency, truck_type_id, pickup_window_start_utc)` | `Composite B-Tree` | الفلترة على مستوى الإقليم (شاملاً الأب والأبناء والمرافق غير التابعة لمدينة) |

### عقد بحث السوق حسب التاريخ والنطاق الجغرافي

- يطابق `pickupDate` نافذة التحميل إذا تداخلت نافذة UTC المخزنة مع اليوم التقويمي المحلي `[00:00, 00:00 لليوم التالي)` في منطقة نقطة التحميل. تُحل المنطقة من `logistics_hubs.time_zone_id` أولاً ثم `cities.time_zone_id` للمدينة المرتبطة بالمرفق أو المدينة المرجعية.
- تستبعد نتائج فلتر التاريخ التي لا تملك منطقة IANA مُدارة. لا تُملأ المناطق الزمنية تلقائياً؛ إدارة القيم مسؤولية كتالوج الإدارة.
- يرسل العميل `radiusCityId` وواحداً من `radiusKm = 25, 50, 100, 250, 500`. يحل الخادم مركز المدينة العامة الموثقة إلى نقطة البحث؛ لا يقبل عقد HTTP إحداثيات يرسلها الناقل ولا يعرض نقطة أصل الحمولة الدقيقة.
| `ix_lps_origin_geog` | `load_publishing_snapshots USING GIST (origin_search_point)` | `GIST (PostGIS)` | رادار السائقين القريبين على بطاقات السوق |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| منع فتح دورتين نشطتين، تجميد اللقطة، وتزامن `CycleVersion` | **PostgreSQL (`Partial UNIQUE`, `Trigger`, `ConcurrencyCheck`)** | حماية ذرية ضد السباق المتزامن (`Race Conditions`). |
| بوابة النشر الثلاثية (`CanPublish / Fail-Closed` + `LoadHolds` + تفعيل الكتالوج) | **.NET / EF Core (`PublishLoadHandler`)** | التحقق قبل فتح الـ Transaction، ثم إنشاء `LoadPublishingCycle` + `LoadPublishingSnapshot` + تحديث `Loads` + كتابة `Outbox` في معاملة واحدة. |
| فرض قاعدة عدم التعديل بعد انتهاء الوقت (`BiddingDeadlineUtc <= now()`) | **.NET / EF Core + SQL Predicate** | في كل استعلام سوق أو تقديم/قبول عرض، يُشترط `cycle_status = 'Published' AND (bidding_deadline_utc IS NULL OR bidding_deadline_utc > now())` حتى قبل تشغيل المجدول. |
| التحول التلقائي من `PrivateNetwork` إلى `OpenMarketplace` (`CONF-02`) | **.NET (`Query + Background Sweeper`)** | الاستعلام يفتح الشحنة للسوق فور تجاوز `network_phase_deadline_utc <= now()`، والمجدول يثبت `CurrentDistributionPhase = 'OpenMarketplace'` و`TransitionedToOpenMarketAtUtc`. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

> **الرموز:** `R` قراءة • `W` إنشاء/تحكم • `M` **محجوب (`Masked`)** • `—` غير متاح.

| المرحلة | البيانات | `Shipper App` | `Shipper Web` | `Partner Web` | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|---|
| **PH02: النشر والتعليق** | إنشاء دورة نشر + اختيار الجمهور/النطاق (حسب الفئة) + الإغلاق اليدوي | `R/W` (فرد: `AllProviders` تلقائياً) | `R/W` (تاجر: خيارات الجمهور) | `R/W` (`Outbound`: `IndependentDriversOnly` + الشبكة) | `—` | `R/W` (`LoadHold` / إغلاق إداري) |
| **PH03: السوق المفتوح والشبكة** | قراءة بطاقة السوق (`LoadPublishingSnapshots`) | `R` (دورته) | `R` (دورته) | `R` (كمنافس في `AllProviders`/`TransportPartnersOnly`) | `R` (للسائق المستقل المؤهل فقط؛ **`M` لسائق الأسطول**) | `R` |
| **PH03–PH09: الأرشيف** | سجل الدورات السابقة (`CycleNumber = 1, 2...`) | `R` | `R` | `R` | `R` (الدورة التي شارك فيها فقط) | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

> **المرجع الفيزيائي المعتمد والحي:** تم نقل التجميع النهائي والكامل لجداول `marketplace.load_publishing_cycles` و`marketplace.load_publishing_snapshots` و`marketplace.load_holds` إلى السكريبت الموحد: [`database-design/sql/03-init-marketplace.sql`](../sql/03-init-marketplace.sql).

```sql
-- انظر التنفيذ الموحّد الكامل والمحدّث في: database-design/sql/03-init-marketplace.sql
```
