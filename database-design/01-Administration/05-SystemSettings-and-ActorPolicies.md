# كتالوجات الإدارة — 5: إعدادات النظام وسياسات التسعير والأدوار (`administration`)

> **الحالة:** معتمد (`APPROVED` — متوافق مع تنفيذ `01-init-ph01-and-catalogs.sql` بما يشمل `administration.admin_audit_log`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md) • [04-Publishing-Policies-Catalogs.md](./04-Publishing-Policies-Catalogs.md)  
> **الجداول المشمولة (5 جداول):**  
> 1. جدول إعدادات النظام المصدّرة (`SystemSettings` — `administration.system_settings`)  
> 2. جدول سجل تدقيق تعديلات الإعدادات (`SystemSettingsAuditLog` — `administration.system_settings_audit_log`)  
> 3. جدول سجل التدقيق الإداري الموحد (`AdminAuditLog` — `administration.admin_audit_log`)  
> 4. جدول سياسات نمط التسعير (`PricingModePolicies` — `administration.pricing_mode_policies`)  
> 5. جدول سياسات العمولات والعمليات حسب الدور (`ActorOperationPolicies` — `administration.actor_operation_policies`)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الجدول (`C#` / `PostgreSQL`) | الموديول المالك | نوع الجدول | الدور الوظيفي |
|---|---|---|---|
| `SystemSetting` / `administration.system_settings` | `Administration` | `Versioned Governance Catalog` | يخزن كافة المهل، الحدود القصوى للمحطات والأصناف والمرفقات، ضوابط المزايدة والتمديد والرادار، مهل التراجع والمالية، مع رقم إصدار متزايد يمنع الأثر الرجعي عبر `Settings Snapshot`. |
| `SystemSettingsAuditLog` / `administration.system_settings_audit_log` | `Administration` | `Append-Only Audit Trail` | يوثّق كل تعديل إداري على الإعدادات (القيم السابقة والجديدة، سبب التعديل، ومنفذه ودوره) مع حماية Trigger ضد التعديل والحذف. |
| `PricingModePolicy` / `administration.pricing_mode_policies` | `Administration` | `Policy Catalog` | يتحكم في إظهار وإتاحة خياري التسعير (`OpenBidding`, `FixedPriceInstantBook`) والافتراضي لكل فئة ناشر من `AdminWeb`. |
| `ActorOperationPolicy` / `administration.actor_operation_policies` | `Administration` | `Role Policy & Commission Catalog` | يتحكم بشكل مستقل بنسب العمولة (`0%` في `v1`) وصلاحيات العمليات والأسقف لكل من الأدوار الأربعة (`IndividualShipper`, `CommercialShipper`, `TransportPartner`, `IndependentDriver`). |
| `AdminAuditLog` / `administration.admin_audit_log` | `Administration` | `Unified Append-Only Audit` | يوثق كل إجراء رقابي وإداري ومالي في الحمولات والدورات والقيود والتسويات (`Administration`, `TransportRequests`, `Marketplace`, `Finance`) بدون قابلية تعديل أو حذف. |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionaries`)

### أ) جدول إعدادات النظام المصدّرة (`SystemSettings` — `administration.system_settings`) — 46 عموداً

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `SettingsId` | `settings_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية نسخة الإعدادات (`PK`). |
| **2** | `SettingsVersion` | `settings_version` | `integer` | `int` | `NOT NULL` | — | `Immutable` (`UNIQUE`) | رقم الإصدار التسلسلي (`1, 2, 3...`). |
| **3** | `IsCurrent` | `is_current` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | يشير للنسخة الفعالة حالياً (فهرس فريد يضمن صفاً واحداً فقط `true`). |
| **4** | `EffectiveFromUtc` | `effective_from_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | وقت بدء سريان هذه النسخة للعمليات الجديدة بتوقيت `UTC`. |
| **5** | `MinPickupLeadMinutes` | `min_pickup_lead_minutes` | `integer` | `int` | `NOT NULL` | `30` | `ImmutablePerVersion` | أقل مهلة زمنية بالدقائق قبل موعد التحميل (`>= 0`). |
| **6** | `DefaultIndividualPickupWindowMinutes` | `default_individual_pickup_window_minutes` | `integer` | `int` | `NOT NULL` | `120` | `ImmutablePerVersion` | مدة نافذة التحميل التلقائية للشاحن الفرد (`>= 15`) بدلاً من `+2h` الثابتة. |
| **7** | `MaxPickupAdvanceDays` | `max_pickup_advance_days` | `integer` | `int` | `NOT NULL` | `30` | `ImmutablePerVersion` | أقصى مدى مستقبلي بالأيام لجدولة شحنة فورية (`>= 1`). |
| **8** | `PrePickupCutoffMinutes` | `pre_pickup_cutoff_minutes` | `integer` | `int` | `NOT NULL` | `60` | `ImmutablePerVersion` | هامش الإغلاق الإلزامي للمزايدة والحجز الفوري قبل ساعة التحميل (`>= 0`). |
| **9** | `NoShowGraceMinutes` | `no_show_grace_minutes` | `integer` | `int` | `NOT NULL` | `30` | `ImmutablePerVersion` | مهلة السماح بالدقائق بعد انتهاء نافذة التحميل قبل بلاغ التأخر `No-Show` (`>= 0`). |
| **10** | `MaxActiveDraftsPerOwner` | `max_active_drafts_per_owner` | `integer` | `int` | `NOT NULL` | `20` | `ImmutablePerVersion` | السقف الافتراضي للمسودات النشطة للحساب الواحد (`>= 1`). |
| **11** | `MaxActivePublishedLoadsPerOwner` | `max_active_published_loads_per_owner` | `integer` | `int` | `NOT NULL` | `15` | `ImmutablePerVersion` | السقف الافتراضي للحمولات المنشورة في آنٍ واحد (`>= 1`). |
| **12** | `MaxStopsPerLoad` | `max_stops_per_load` | `integer` | `int` | `NOT NULL` | `10` | `ImmutablePerVersion` | أقصى عدد محطات تحميل/تفريغ للشحنة (`>= 2`). |
| **13** | `AllowMultistopForIndividual` | `allow_multistop_for_individual` | `boolean` | `bool` | `NOT NULL` | `false` | `ImmutablePerVersion` | السماح للشاحن الفرد بتعدد المحطات (`false` في `v1`). |
| **14** | `MaxItemsPerLoad` | `max_items_per_load` | `integer` | `int` | `NOT NULL` | `30` | `ImmutablePerVersion` | أقصى عدد أصناف في الشحنة الواحدة (`>= 1`). |
| **15** | `MaxCargoPhotosPerLoad` | `max_cargo_photos_per_load` | `integer` | `int` | `NOT NULL` | `6` | `ImmutablePerVersion` | أقصى عدد صور بضاعة للشحنة (`>= 1`). |
| **16** | `MaxSupportingDocsPerLoad` | `max_supporting_docs_per_load` | `integer` | `int` | `NOT NULL` | `5` | `ImmutablePerVersion` | أقصى عدد وثائق داعمة للشحنة (`>= 0`). |
| **17** | `MaxCargoPhotoSizeMb` | `max_cargo_photo_size_mb` | `integer` | `int` | `NOT NULL` | `10` | `ImmutablePerVersion` | أقصى حجم لصورة البضاعة بالميجابايت (`1..25`). |
| **18** | `MaxSupportingDocSizeMb` | `max_supporting_doc_size_mb` | `integer` | `int` | `NOT NULL` | `25` | `ImmutablePerVersion` | أقصى حجم للوثيقة الداعمة بالميجابايت (`1..25`). |
| **19** | `MinNetworkPhaseMinutes` | `min_network_phase_minutes` | `integer` | `int` | `NOT NULL` | `15` | `ImmutablePerVersion` | أقل مدة مسموحة لنافذة الشبكة الخاصة (`>= 1`). |
| **20** | `MaxNetworkPhaseMinutes` | `max_network_phase_minutes` | `integer` | `int` | `NOT NULL` | `1440` | `ImmutablePerVersion` | أقصى مدة لنافذة الشبكة الخاصة (`>= min_network_phase_minutes`). |
| **21** | `DefaultNetworkPhaseMinutes` | `default_network_phase_minutes` | `integer` | `int` | `NOT NULL` | `60` | `ImmutablePerVersion` | المدة الافتراضية المقترحة للشبكة الخاصة على شاشة الشريك. |
| **22** | `MinBiddingWindowMinutes` | `min_bidding_window_minutes` | `integer` | `int` | `NOT NULL` | `30` | `ImmutablePerVersion` | أقل مدة مسموحة للمزايدة المفتوحة (`>= 5`). |
| **23** | `MaxBiddingWindowMinutes` | `max_bidding_window_minutes` | `integer` | `int` | `NOT NULL` | `10080` | `ImmutablePerVersion` | أقصى مدة مسموحة للمزايدة المفتوحة (`7` أيام افتراضياً). |
| **24** | `MaxPublishingCyclesPerLoad` | `max_publishing_cycles_per_load` | `integer` | `int` | `NOT NULL` | `10` | `ImmutablePerVersion` | سقف دورات إعادة النشر لنفس الحمولة (`>= 1`). |
| **25** | `DefaultDriverSearchRadiusKm` | `default_driver_search_radius_km` | `integer` | `int` | `NOT NULL` | `50` | `ImmutablePerVersion` | نصف القطر الافتراضي لرادار السائق بالخريطة (`>= 1`). |
| **26** | `MaxDriverSearchRadiusKm` | `max_driver_search_radius_km` | `integer` | `int` | `NOT NULL` | `300` | `ImmutablePerVersion` | أقصى نطاق مسموح لرادار البحث (`>= default`). |
| **27** | `BiddingAntiSnipingThresholdMinutes` | `bidding_anti_sniping_threshold_minutes` | `integer` | `int` | `NOT NULL` | `0` | `ImmutablePerVersion` | نافذة آخر دقائق المزاد التي تفعّل التمديد (`0` = معطّل). |
| **28** | `BiddingAntiSnipingExtendMinutes` | `bidding_anti_sniping_extend_minutes` | `integer` | `int` | `NOT NULL` | `0` | `ImmutablePerVersion` | دقائق التمديد التلقائي عند ورود عرض متأخر (`0` = معطّل). |
| **29** | `BiddingAntiSnipingMaxExtensions` | `bidding_anti_sniping_max_extensions` | `integer` | `int` | `NOT NULL` | `0` | `ImmutablePerVersion` | أقصى عدد مرات تمديد للدورة الواحدة (`0` = معطّل). |
| **30** | `RequirePreHoldOnInstantBookPublish` | `require_pre_hold_on_instant_book_publish` | `boolean` | `bool` | `NOT NULL` | `false` *(baseline seed)* | `ImmutablePerVersion` | إلزام الحجز الاحترازي للرصيد لحظة نشر الحجز الفوري (مضبوط مبدئياً على `false` حتى تفعيل موديول المالية والضمان). |
| **31** | `AllowOpenBiddingWithZeroBalance` | `allow_open_bidding_with_zero_balance` | `boolean` | `bool` | `NOT NULL` | `true` | `ImmutablePerVersion` | السماح بنشر المزايدة المفتوحة برصيد `0` ومنع الترسية فقط حتى الشحن. |
| **32** | `MaxBidRevisionsPerBid` | `max_bid_revisions_per_bid` | `integer` | `int` | `NOT NULL` | `5` | `ImmutablePerVersion` | أقصى عدد تعديلات للعرض الواحد (`0` = غير محدود). |
| **33** | `BidWithdrawCutoffMinutes` | `bid_withdraw_cutoff_minutes` | `integer` | `int` | `NOT NULL` | `0` | `ImmutablePerVersion` | مهلة منع سحب العرض قبل إغلاق المزاد (`0` = مفتوح قبل الترسية). |
| **34** | `MaxPendingBidsPerIndependentDriver` | `max_pending_bids_per_independent_driver` | `integer` | `int` | `NOT NULL` | `5` | `ImmutablePerVersion` | سقف العروض المعلقة للسائق المستقل (`>= 1`). |
| **34b** | `MaxPendingBidsPerTransportPartner` | `max_pending_bids_per_transport_partner` | `integer` | `int` | `NOT NULL` | `50` | `ImmutablePerVersion` | سقف العروض المعلقة الافتراضي لشريك النقل (`>= 1` — أُضيف بالترحيل المحلي المؤقت `17` ضمن `P0-1B`؛ يتبع `DEC-PROD-011`). |
| **35** | `ReversalResponseWindowMinutes` | `reversal_response_window_minutes` | `integer` | `int` | `NOT NULL` | `60` | `ImmutablePerVersion` | مهلة رد الطرف الآخر على طلب التراجع قبل التصعيد للإدارة (`>= 5`). |
| **36** | `FreeReversalHoursBeforePickup` | `free_reversal_hours_before_pickup` | `integer` | `int` | `NOT NULL` | `8` | `ImmutablePerVersion` | نافذة الساعات قبل التحميل التي لا تقترح غرامة مبدئية (`>= 0`). |
| **37** | `LateReversalCompensationRate` | `late_reversal_compensation_rate` | `numeric(5,4)` | `decimal` | `NOT NULL` | `0` | `ImmutablePerVersion` | نسبة التعويض الاسترشادية لـ `SuperAdmin` بعد فوات مهلة الإلغاء الحر (`0..1`). |
| **38** | `TopUpReceiptReviewSlaMinutes` | `topup_receipt_review_sla_minutes` | `integer` | `int` | `NOT NULL` | `120` | `ImmutablePerVersion` | المهلة المستهدفة لمراجعة إيصالات الشحن من `FinanceAdmin` (`>= 5`). |
| **39** | `PayoutReviewSlaMinutes` | `payout_review_sla_minutes` | `integer` | `int` | `NOT NULL` | `120` | `ImmutablePerVersion` | المهلة المستهدفة لمراجعة واعتماد طلبات السحب من `FinanceAdmin` (`>= 5`). |
| **40** | `SettlementAutoConfirmHours` | `settlement_auto_confirm_hours` | `integer` | `int` | `NOT NULL` | `48` | `ImmutablePerVersion` | مهلة تأكيد التسليم التلقائي لفتح التسوية (`>= 1`). |
| **41** | `DisputeClaimWindowHours` | `dispute_claim_window_hours` | `integer` | `int` | `NOT NULL` | `72` | `ImmutablePerVersion` | مهلة المطالبة/الاعتراض المالي بعد الإجراء (`>= 1`). |
| **42** | `SagaMaxAutoRetries` | `saga_max_auto_retries` | `integer` | `int` | `NOT NULL` | `5` | `ImmutablePerVersion` | عدد محاولات الاسترداد الآلي لـ `Saga` قبل التصعيد اليدوي (`>= 1`). |
| **43–46** | `ChangeReason` / `CreatedByActorUserId` / `CreatedByRole` / `CreatedAtUtc` | `change_reason`, `created_by_actor_user_id`, `created_by_role`, `created_at_utc` | `text`, `uuid`, `text`, `timestamptz` | `string`, `Guid`, `string`, `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | بيانات التدقيق: سبب التعديل، المنفذ، دوره (`SuperAdmin`/`FinanceAdmin`/`Admin`/`SystemSeed`)، والوقت *(4 أعمدة في DDL؛ إجمالي أعمدة الجدول = **46 عموداً**)*. |

---

### ب) جدول سجل تدقيق الإعدادات (`SystemSettingsAuditLog` — `administration.system_settings_audit_log`) — 10 أعمدة

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `AuditId` | `audit_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | المفتاح الأساسي للسجل (`PK`). |
| **2** | `SettingsVersion` | `settings_version` | `integer` | `int` | `NOT NULL` | — | رقم الإصدار المرجعي (`FK -> administration.system_settings(settings_version)`). |
| **3** | `PreviousSettingsVersion` | `previous_settings_version` | `integer` | `int?` | `NULL` | `NULL` | رقم الإصدار السابق (`NULL` عند الإصدار الأول `v1`). |
| **4** | `ChangedFields` | `changed_fields` | `text[]` | `string[]` | `NOT NULL` | — | قائمة أسماء الحقول المعدلة (`cardinality >= 1`). |
| **5** | `PreviousSnapshotJson` | `previous_snapshot_json` | `jsonb` | `string` | `NOT NULL` | `'{}'::jsonb` | لقطة القيم قبل التعديل. |
| **6** | `NewSnapshotJson` | `new_snapshot_json` | `jsonb` | `string` | `NOT NULL` | — | لقطة القيم الجديدة الكاملة. |
| **7** | `ChangeReason` | `change_reason` | `text` | `string` | `NOT NULL` | — | تعليل التعديل الإلزامي. |
| **8** | `ChangedByActorUserId` | `changed_by_actor_user_id` | `uuid` | `Guid` | `NOT NULL` | — | معرّف الأدمن المنفذ. |
| **9** | `ChangedByRole` | `changed_by_role` | `text` | `string` | `NOT NULL` | — | دور المنفذ: `SuperAdmin`, `FinanceAdmin`, `Admin`, `SystemSeed`. |
| **10** | `ChangedAtUtc` | `changed_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | وقت الحفظ بتوقيت `UTC`. |

---

### ج) جدول سياسات نمط التسعير (`PricingModePolicies` — `administration.pricing_mode_policies`) — 17 عموداً

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|
| **1** | `PricingModeCode` | `pricing_mode_code` | `text` | `string` | `NOT NULL` | — | الكود المعتمد (`PK`): `OpenBidding` أو `FixedPriceInstantBook`. |
| **2** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | الاسم الظاهر بالعربية. |
| **3** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | الاسم الظاهر بالإنجليزية. |
| **4** | `DescriptionAr` | `description_ar` | `text` | `string?` | `NULL` | `NULL` | وصف مختصر بالعربية. |
| **5** | `DescriptionEn` | `description_en` | `text` | `string?` | `NULL` | `NULL` | وصف مختصر بالإنجليزية. |
| **6** | `AllowedForIndividualShipper` | `allowed_for_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `true` | هل يظهر للشاحن الفرد؟ |
| **7** | `IsDefaultForIndividualShipper` | `is_default_for_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | الافتراضي للشاحن الفرد؟ |
| **8** | `AllowedForCommercialShipper` | `allowed_for_commercial_shipper` | `boolean` | `bool` | `NOT NULL` | `true` | هل يظهر للشاحن التجاري؟ |
| **9** | `IsDefaultForCommercialShipper` | `is_default_for_commercial_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | الافتراضي للشاحن التجاري؟ |
| **10** | `AllowedForOutboundPartner` | `allowed_for_outbound_partner` | `boolean` | `bool` | `NOT NULL` | `true` | هل يظهر لشريك النقل في `Outbound`؟ |
| **11** | `IsDefaultForOutboundPartner` | `is_default_for_outbound_partner` | `boolean` | `bool` | `NOT NULL` | `false` | الافتراضي لشريك النقل في `Outbound`؟ |
| **12** | `IconKey` | `icon_key` | `text` | `string?` | `NULL` | `NULL` | مفتاح الأيقونة. |
| **13** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | ترتيب العرض. |
| **14** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | التفعيل العام للخيار. |
| **15** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | تاريخ الإنشاء بتوقيت `UTC`. |
| **16** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | تاريخ التحديث بتوقيت `UTC`. |
| **17** | `UpdatedByAdminUserId` | `updated_by_admin_user_id` | `uuid` | `Guid?` | `NULL` | `NULL` | معرّف الأدمن المعدِّل. |

---

### د) جدول سياسات العمولات والعمليات حسب الدور (`ActorOperationPolicies` — `administration.actor_operation_policies`) — 18 عموداً

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|
| **1** | `ActorRoleCode` | `actor_role_code` | `text` | `string` | `NOT NULL` | — | الدور المالي/التشغيلي (`PK`): `IndividualShipper`, `CommercialShipper`, `TransportPartner`, `IndependentDriver`. |
| **2** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | اسم الفئة بالعربية. |
| **3** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | اسم الفئة بالإنجليزية. |
| **4** | `OwnerCommissionRate` | `owner_commission_rate` | `numeric(5,4)` | `decimal` | `NOT NULL` | `0` | نسبة العمولة كطالب نقل (`0.0000` افتراضياً في `v1`). |
| **5** | `ProviderCommissionRate` | `provider_commission_rate` | `numeric(5,4)` | `decimal` | `NOT NULL` | `0` | نسبة العمولة كناقل منفّذ (`0.0000` افتراضياً في `v1`). |
| **6** | `CanCreateAndPublishLoads` | `can_create_and_publish_loads` | `boolean` | `bool` | `NOT NULL` | `false` | صلاحية إنشاء ونشر الحمولات (`false` دائماً لـ `IndependentDriver`). |
| **7** | `CanUsePrivateNetwork` | `can_use_private_network` | `boolean` | `bool` | `NOT NULL` | `false` | صلاحية النشر في الشبكة الخاصة (`true` لـ `TransportPartner` فقط). |
| **8** | `CanPlaceBids` | `can_place_bids` | `boolean` | `bool` | `NOT NULL` | `false` | صلاحية تقديم عروض المزايدة (`TransportPartner`, `IndependentDriver`). |
| **9** | `CanInstantBook` | `can_instant_book` | `boolean` | `bool` | `NOT NULL` | `false` | صلاحية تنفيذ الحجز الفوري كناقل (`TransportPartner`, `IndependentDriver`). |
| **10** | `CanRequestReversal` | `can_request_reversal` | `boolean` | `bool` | `NOT NULL` | `true` | صلاحية رفع طلب تراجع عن الترسية. |
| **11** | `CanTopUpWallet` | `can_topup_wallet` | `boolean` | `bool` | `NOT NULL` | `true` | صلاحية شحن المحفظة الداخلية. |
| **12** | `CanWithdrawPayout` | `can_withdraw_payout` | `boolean` | `bool` | `NOT NULL` | `true` | صلاحية طلب السحب لحساب خارجي موثق. |
| **13** | `MaxPublishedLoadsOverride` | `max_published_loads_override` | `integer` | `int?` | `NULL` | `NULL` | تجاوز السقف العام للحمولات المنشورة لهذا الدور (`>= 1` إن حُدد). |
| **14a** | `MaxPendingBidsMode` | `max_pending_bids_mode` | `text` | `string` | `NOT NULL` | `'InheritDefault'` | وضع سقف العروض المعلقة الثلاثي (`InheritDefault` / `CustomLimit` / `Unlimited`) — أُضيف بالترحيل المحلي المؤقت `17` ضمن `P0-1B`؛ يُهاجَر السائق المستقل المبدئي (`5` مع `updated_by_admin_user_id IS NULL`) إلى `InheritDefault`/`NULL` ليتابع إعداد النظام، ولا يُحوَّل أي سجل قديم تلقائياً إلى `Unlimited`. |
| **14** | `MaxPendingBidsOverride` | `max_pending_bids_override` | `integer` | `int?` | `NULL` | `NULL` | تجاوز السقف العام للعروض المعلقة لهذا الدور (`>= 1` فقط عند `CustomLimit`، و`NULL` إلزامياً عند `InheritDefault` أو `Unlimited`). |
| **15** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | التفعيل العام للدور في المنصة. |
| **16** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | وقت الإنشاء بتوقيت `UTC`. |
| **17** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | وقت التحديث بتوقيت `UTC`. |
| **18** | `UpdatedByAdminUserId` | `updated_by_admin_user_id` | `uuid` | `Guid?` | `NULL` | `NULL` | معرّف الأدمن الذي عدّل سياسة الدور. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **`system_settings`:**
  * `uq_system_settings_version`: تفرد `settings_version >= 1`.
  * `uq_system_settings_single_current`: فهرس جزئي `UNIQUE (is_current) WHERE is_current = true` يمنع وجود نسختين فعالتين معاً.
  * قيود `CHECK` لكل المهل والحدود (`max_network_phase_minutes >= min_network_phase_minutes`، `max_bidding_window_minutes >= min_bidding_window_minutes`، `max_cargo_photo_size_mb BETWEEN 1 AND 25`، `late_reversal_compensation_rate BETWEEN 0 AND 1`، إلخ).
* **`system_settings_audit_log`:**
  * `fk_ssal_settings_version`: ربط مع `system_settings(settings_version)` (`ON DELETE RESTRICT`).
  * `trg_system_settings_audit_log_append_only`: Trigger يمنع `UPDATE` و`DELETE` تماماً.
* **`pricing_mode_policies`:**
  * `chk_pmp_code`: `pricing_mode_code IN ('OpenBidding', 'FixedPriceInstantBook')`.
  * `chk_pmp_default_requires_allowed` + فهارس تفرد الافتراضي لكل فئة ناشر.
* **`actor_operation_policies`:**
  * `chk_aop_role_code`: `actor_role_code IN ('IndividualShipper', 'CommercialShipper', 'TransportPartner', 'IndependentDriver')`.
  * `chk_aop_commission_rates`: `owner_commission_rate BETWEEN 0 AND 1 AND provider_commission_rate BETWEEN 0 AND 1`.
  * `chk_aop_role_boundaries`: يمنع إعطاء `can_create_and_publish_loads` أو `can_use_private_network` للسائق المستقل، ويمنع إعطاء `can_use_private_network` أو `can_place_bids` أو `can_instant_book` للشاحن الفرد أو التجاري.
  * `chk_aop_max_pending_bids_mode` و`chk_aop_max_pending_bids_coupling` *(الترحيل المؤقت `17` — `P0-1B`)*: يفرضان القيم الثلاث (`InheritDefault`، `CustomLimit`، `Unlimited`) وربط `max_pending_bids_override` (`NULL` مع `InheritDefault`/`Unlimited`، و`>= 1` مع `CustomLimit`).
* **`system_settings` (`P0-1B`):** `chk_ss_max_pending_bids_partner_positive` يفرض `max_pending_bids_per_transport_partner >= 1`.
* **`marketplace.bids` (`P0-1B`):** الفهرس الجزئي `ix_bids_bidder_pending` على `(bidder_account_id) WHERE bid_status = 'Pending'` لتسريع العدّ داخل قفل `pg_advisory_xact_lock`.

---

## 4. العلاقات والكاردينالية

* **`SystemSettings (settings_version)` ◀── `LoadPublishingCycles (settings_version_snapshot)`:** حفظ رقم النسخة كـ Snapshot غير رجعي.
* **`PricingModePolicies (1)` ──▶ `LoadPublishingCycles (N)`:** عبر `fk_lpc_pricing_mode_policy` (`ON DELETE RESTRICT` وفق `ADR-DB-001`).
* **`ActorOperationPolicies (1)` ──▶ `Marketplace` & `Finance` Guards:** يقرأه الباك إند لحظياً عند النشر والمزايدة والترسية والعمولات، بينما تُحفظ نسب العمولة كلقطة ثابتة في `LoadPublishingCycles` و`LoadAwards`.

---

## 5. الفهارس (`Indexes`)

* `uq_system_settings_version` (`UNIQUE (settings_version)`)
* `uq_system_settings_single_current` (`UNIQUE (is_current) WHERE is_current = true`)
* `ix_ssal_version_time` (`system_settings_audit_log (settings_version, changed_at_utc DESC)`)
* `uq_pmp_default_individual`, `uq_pmp_default_commercial`, `uq_pmp_default_outbound`, `ix_pmp_active_sort`

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| ضمان نسخة واحدة نشطة وسجل تدقيق غير قابل للتعديل وحدود النطاقات | **PostgreSQL (`Partial UNIQUE`, `CHECK`, `Trigger`)** | حماية ذرية ضد وجود نسختي إعدادات نشطتين أو حذف سجل التدقيق. |
| حصر تعديل السياسات وإعدادات النظام بـ **`SuperAdmin` فقط** | **.NET / AdminWeb Policy** | التحقق من دور `SuperAdmin` في السياق الموثوق (`GovernanceAccessGuard`) مع إتاحة قراءة السياسات العامة لـ `ShipperWeb`/`PartnerWeb`، وإدراج صف جديد في `system_settings` + صف في `system_settings_audit_log` ضمن معاملة واحدة ذرية (`Serializable`). |
| تغذية شاشات `AdminWeb` RTL (`Vertical Rail` + `Sticky Save Bar` + `Audit Reason Modal`) وتصدير لقطات `Settings Snapshot` | **.NET API + `AdminWeb`** | قراءة النسخة الفعالة وتخزين لقطتها عند كل `Publish` أو `Award` أو `EscrowOperation`. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

| الاستخدام | `Shipper App` | `Shipper Web` | `Partner Web` | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|
| **تعديل الإعدادات التشغيلية (`Admin` / `SuperAdmin`)** | `—` | `—` | `—` | `—` | `R/W` |
| **تعديل العمولات والمالية (`FinanceAdmin` / `SuperAdmin`)** | `—` | `—` | `—` | `—` | `R/W` |
| **استهلاك السياسات والقيم (`PricingMode`, حدود الرفع، الرادار، العمولات)** | `R` (مترجمة للواجهة) | `R` | `R` | `R` | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

```sql
-- انظر التنفيذ الكامل في: database-design/sql/01-init-ph01-and-catalogs.sql
```
