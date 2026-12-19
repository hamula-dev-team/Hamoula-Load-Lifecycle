# مواصفة جداول الترسية وإلغاء الترسية والنزاعات: `LoadAwards` و`LoadReversalRequests` و`LoadDisputes` (`marketplace`)

> **الحالة:** معتمد (`APPROVED` — متوافق مع الحجز والضمان الفوري `ActiveEscrowFunded` دون انتظار سداد `PendingEscrow`، ومع دمج طابور النزاعات `LoadDisputes` في `03-init-marketplace.sql`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md) • [01-LoadPublishingCycles-and-Snapshots.md](./01-LoadPublishingCycles-and-Snapshots.md) • [02-Bids-and-RevisionHistory.md](./02-Bids-and-RevisionHistory.md)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الخاصية | الترسية (`LoadAwards`) | طلبات إلغاء الترسية (`LoadReversalRequests`) | النزاعات ومراجعة الترسية (`LoadDisputes`) |
|---|---|---|---|
| **الاسم المنطقي (`C#`)** | `LoadAward` | `LoadReversalRequest` | `LoadDispute` |
| **الاسم الفيزيائي** | `marketplace.load_awards` | `marketplace.load_reversal_requests` | `marketplace.load_disputes` |
| **الموديول المالك** | `Marketplace` (`PH04`) | `Marketplace` (`PH04` / `§5.24`) | `Marketplace` (`PH04–PH07`) |
| **الدور الوظيفي** | سجل الترسية الموحد بعد الحجز الفوري للضمان (`ActiveEscrowFunded`)؛ يربط العرض/الحجز الفوري بـ `EscrowOperationId`. | يدير طلبات الفسخ المسببة بعد `ActiveEscrowFunded`، مهلة الرد، التجهيز الإداري (`Admin`)، والقرار المالي الحصري لـ `SuperAdmin` المرتبط بـ `EscrowDisposition`. | جدول موحد لنزاعات صحة الترسية والتنفيذ والتسليم (`AwardValidity`, `ExecutionException`, `DeliveryProof`, `FinancialClaim`): يحقق `Admin` ويوصي، ويحسم `SuperAdmin` مالياً. |
| **عدد الأعمدة** | **31 عموداً** | **35 عموداً** | **29 عموداً** |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionaries`)

### أ) جدول الترسية والالتزام التشغيلي (`LoadAwards` — `marketplace.load_awards`) — 31 عموداً

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|
| **1** | `AwardId` | `award_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية سجل الترسية الرسمية (`PK`). |
| **2** | `LoadId` | `load_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | مرجع الحمولة المنطقي في `transport_requests.loads`. |
| **3** | `PublishingCycleId` | `publishing_cycle_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | رابط دورة النشر (`FK -> marketplace.load_publishing_cycles`). |
| **4** | `AwardSource` | `award_source` | `text` | `AwardSource` (enum) | `NOT NULL` | — | `Immutable` | مصدر الترسية: `BidAcceptance` (قبول عرض) أو `InstantBook` (حجز فوري). |
| **5** | `WinningBidId` | `winning_bid_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Immutable` | رابط العرض الفائز (`FK -> marketplace.bids`)؛ إلزامي مع `BidAcceptance` و`NULL` مع `InstantBook`. |
| **6** | `OwnerAccountId` | `owner_account_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | المالك المالي للحمولة ومصدر محفظة الضمان (الشاحن أو شريك النقل في `Outbound`). |
| **7** | `AwardedByActorUserId` | `awarded_by_actor_user_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | المستخدم الفعلي المنفذ لقرار الترسية أو تأكيد الحجز الفوري. |
| **8** | `WinningProviderAccountId` | `winning_provider_account_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | حساب مقدم الخدمة الفائز (`IndependentDriver` أو `TransportPartner`). |
| **9** | `WinningProviderType` | `winning_provider_type` | `text` | `BidderType` (enum) | `NOT NULL` | — | `Immutable` | نوع الفائز: `IndependentDriver` أو `TransportPartner`. |
| **10** | `WinningVehicleId` | `winning_vehicle_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Immutable` | المركبة المختارة وقت العرض/الحجز (`CONF-06`) — إلزامية لـ `IndependentDriver` و`NULL` لـ `TransportPartner`. |
| **11** | `AwardStatus` | `award_status` | `text` | `AwardStatus` (enum) | `NOT NULL` | `'ActiveEscrowFunded'` | `Mutable` | حالات الترسية الممولة مباشرة في `v1`: `ActiveEscrowFunded`, `CancelledByReversal`, `Completed`. |
| **12** | `AgreedFreightAmount` | `agreed_freight_amount` | `numeric(12,2)` | `decimal` | `NOT NULL` | — | `Immutable` | قيمة الأجرة النهائية المعتمدة (`> 0`). |
| **13** | `LoadCurrency` | `load_currency` | `char(3)` | `string` | `NOT NULL` | — | `Immutable` | عملة الترسية (`FK -> administration.currencies`) مطابقة للدورة. |
| **14** | `SettingsVersionSnapshot` | `settings_version_snapshot` | `integer` | `int` | `NOT NULL` | `1` | `Immutable` | رقم نسخة `SystemSettings` المطبّق على الترسية. |
| **15** | `OwnerCommissionRateSnapshot` | `owner_commission_rate_snapshot` | `numeric(5,4)` | `decimal` | `NOT NULL` | `0` | `Immutable` | نسبة عمولة المالك الملتقطة لحظة النشر/الترسية (`0%` في `v1`). |
| **16** | `OwnerFeeAmount` | `owner_fee_amount` | `numeric(12,2)` | `decimal` | `NOT NULL` | `0` | `Immutable` | مبلغ عمولة المالك المضافة فوق الأجرة (`>= 0`). |
| **17** | `TotalOwnerEscrowAmount` | `total_owner_escrow_amount` | `numeric(12,2)` | `decimal` | `NOT NULL` | — | `Immutable` | إجمالي المبلغ المحجوز من محفظة المالك (`AgreedFreightAmount + OwnerFeeAmount`). |
| **18** | `ProviderCommissionRateSnapshot` | `provider_commission_rate_snapshot` | `numeric(5,4)` | `decimal` | `NOT NULL` | `0` | `Immutable` | نسبة عمولة الناقل الملتقطة (`0%` افتراضياً في `v1`). |
| **19** | `EstimatedProviderCommissionAmount` | `estimated_provider_commission_amount` | `numeric(12,2)` | `decimal` | `NOT NULL` | `0` | `Immutable` | مبلغ عمولة الناقل المحسوب (`>= 0`). |
| **20** | `EstimatedNetPayoutAmount` | `estimated_net_payout_amount` | `numeric(12,2)` | `decimal` | `NOT NULL` | — | `Immutable` | صافي المستحق المتوقع للناقل (`AgreedFreightAmount - EstimatedProviderCommissionAmount > 0`). |
| **21** | `EscrowOperationId` | `escrow_operation_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | مرجع منطقي إلزامي إلى `finance.escrow_operations` للضمان المفعّل فور الترسية. |
| **22** | `EscrowFundedAtUtc` | `escrow_funded_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | لحظة تأكيد `100% Escrow Hold` (`Ledger Commit`) بالتزامن مع الترسية. |
| **21** | `OperationalCommitmentSnapshotJson` | `operational_commitment_snapshot_json` | `jsonb` | `string` | `NOT NULL` | — | `Immutable` | لقطة شروط الحمولة والالتزام التشغيلي المرجعي في `v1` (`§5.15 ب`). |
| **22** | `AwardedAtUtc` | `awarded_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | لحظة تثبيت الترسية بتوقيت `UTC`. |
| **23** | `ExpiredOrCancelledAtUtc` / `CancelledByAdminUserId` / `CancellationReason` / `ReversalRequestId` | `expired_or_cancelled_at_utc`, `cancelled_by_admin_user_id`, `cancellation_reason`, `reversal_request_id` | `timestamptz / uuid / text / uuid` | `...` | `NULL` | `NULL` | `SetOnce` | وقت الإلغاء بقرار `SuperAdmin`، ومنفذه، وسببه، ومعرف طلب إلغاء الترسية المرتبط (بدون `PaymentTimeout`). |
| **24** | `CompletedAtUtc` | `completed_at_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | `SetOnce` | وقت إغلاق الترسية بإتمام التسوية والرحلة. |
| **25** | `IdempotencyKey` | `idempotency_key` | `text` | `string?` | `NULL` | `NULL` | `Immutable` | مفتاح منع تكرار الترسية أو الحجز الفوري. |
| **26** | `AwardVersion` | `award_version` | `integer` | `int` | `NOT NULL` | `1` | `Mutable` (`>= 1`) | عداد النسخة للتزامن التفاؤلي عند التحول من `ActiveEscrowFunded` إلى `CancelledByReversal` أو `Completed`. |
| **27** | `CreatedAtUtc` / `UpdatedAtUtc` | `created_at_utc`, `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` / `Mutable` | طوابع الإنشاء والتحديث بتوقيت `UTC` *(عمودان منفصلان في DDL؛ المجموع الفعلي = **28 عموداً**)*. |

---

### ب) جدول طلبات إلغاء الترسية (`LoadReversalRequests` — `marketplace.load_reversal_requests`) — 35 عموداً *(شاملاً حقول الفرز الإداري لـ `Admin` والربط مع `EscrowDispositionOperationId`)*

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|
| **1** | `ReversalRequestId` | `reversal_request_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية طلب التراجع (`PK`). |
| **2** | `AwardId` | `award_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | رابط الترسية (`FK -> marketplace.load_awards`). |
| **3** | `LoadId` | `load_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | مرجع الحمولة المنطقي لتسريع الاستعلامات الإدارية. |
| **4** | `RequestedByAccountId` | `requested_by_account_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | حساب مقدم الطلب (مالك الحمولة أو الناقل الفائز). |
| **5** | `RequestedByActorUserId` | `requested_by_actor_user_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | المستخدم الفعلي مقدم الطلب. |
| **6** | `RequestedByRole` | `requested_by_role` | `text` | `ReversalRequesterRole` | `NOT NULL` | — | `Immutable` | صفة مقدم الطلب: `LoadOwner` أو `WinningProvider`. |
| **7** | `CounterpartyAccountId` | `counterparty_account_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | حساب الطرف الآخر الذي يُخطَر للموافقة أو الرفض. |
| **8** | `AwardStatusAtRequest` | `award_status_at_request` | `text` | `string` | `NOT NULL` | — | `Immutable` | حالة الترسية لحظة تقديم الطلب: `ActiveEscrowFunded` حصراً. |
| **9** | `ReasonCode` | `reason_code` | `text` | `string` | `NOT NULL` | — | `Immutable` | كود سبب التراجع الإلزامي (مثل `CARGO_DELAY`, `TRUCK_BREAKDOWN`, `MUTUAL_CHANGE`). |
| **10** | `ReasonDetails` | `reason_details` | `text` | `string` | `NOT NULL` | — | `Immutable` | النص التوضيحي الإلزامي لسبب التراجع (`btrim <> ''`). |
| **11** | `RequestStatus` | `request_status` | `text` | `ReversalRequestStatus` | `NOT NULL` | `'PendingCounterpartyResponse'` | `Mutable` | الحالات: `PendingCounterpartyResponse`, `MutuallyAgreedPendingAdmin`, `RejectedByCounterparty`, `EscalatedToAdminOnTimeout`, `DisputedToAdmin`, `ApprovedCancelledBySuperAdmin`, `RejectedBySuperAdmin`. |
| **12** | `ResponseWindowMinutesSnapshot` | `response_window_minutes_snapshot` | `integer` | `int` | `NOT NULL` | — | `Immutable` | مهلة رد الطرف الآخر بالدقائق الملتقطة من `SystemSettings`. |
| **13** | `ResponseDeadlineUtc` | `response_deadline_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | — | `Immutable` | آخر موعد لرد الطرف الآخر؛ عند انقضائه يصعّد الطلب تلقائياً للإدارة (`EscalatedToAdminOnTimeout`). |
| **14** | `CounterpartyRespondedAtUtc` | `counterparty_responded_at_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | `SetOnce` | وقت رد الطرف الآخر. |
| **15** | `CounterpartyRespondedByActorUserId` | `counterparty_responded_by_actor_user_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `SetOnce` | معرّف من رد من الطرف الآخر. |
| **16** | `CounterpartyResponseNotes` | `counterparty_response_notes` | `text` | `string?` | `NULL` | `NULL` | `SetOnce` | ملاحظات الطرف الآخر عند الموافقة أو الرفض. |
| **17** | `AdminReviewedAtUtc` | `admin_reviewed_at_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | `SetOnce` | وقت حسم الطلب من `SuperAdmin`. |
| **18** | `ReviewedBySuperAdminUserId` | `reviewed_by_super_admin_user_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `SetOnce` | معرّف `SuperAdmin` الحصري الذي اعتمد أو رفض الإلغاء النهائي (`§5.24`). |
| **19** | `AdminDecisionNotes` | `admin_decision_notes` | `text` | `string?` | `NULL` | `NULL` | `SetOnce` | تعليل القرار الإداري ومنع التهرب من العمولة. |
| **20** | `FinancialDecisionType` | `financial_decision_type` | `text` | `ReversalFinancialDecision?` | `NULL` | `NULL` | `SetOnce` | الأثر المالي المعتمد: `NoFinancialImpact`, `FullRefundToOwner`, `PartialCompensationToProvider`, `PenaltyAppliedToRequester`, `CommissionProtectionApplied`. |
| **21** | `CompensationAmount` | `compensation_amount` | `numeric(12,2)` | `decimal?` | `NULL` | `NULL` | `SetOnce` | مبلغ التعويض المحتسب لأحد الطرفين (إن وُجد، `>= 0`). |
| **22** | `CancellationFeeAmount` | `cancellation_fee_amount` | `numeric(12,2)` | `decimal?` | `NULL` | `NULL` | `SetOnce` | رسم الإلغاء الإداري أو حماية العمولة (إن طُبّق، `>= 0`). |
| **23** | `DecisionCurrency` | `decision_currency` | `char(3)` | `string?` | `NULL` | `NULL` | `SetOnce` | عملة القرار المالي (`FK -> administration.currencies`)؛ إلزامية عند وجود مبلغ مالي. |
| **24** | `PostReversalLoadOutcome` | `post_reversal_load_outcome` | `text` | `PostReversalLoadOutcome?` | `NULL` | `NULL` | `SetOnce` | مآل الحمولة بعد اعتماد `SuperAdmin` للإلغاء: `CancelledPermanently` أو `EligibleForRepublish`. |
| **25** | `RequestVersion` | `request_version` | `integer` | `int` | `NOT NULL` | `1` | `Mutable` (`>= 1`) | عداد التزامن التفاؤلي. |
| **26** | `CreatedAtUtc` / `UpdatedAtUtc` | `created_at_utc`, `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` / `Mutable` | طوابع الإنشاء والتحديث بتوقيت `UTC` *(عمودان منفصلان في DDL؛ المجموع الفعلي = **27 عموداً**)*. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **منع الترسية المزدوجة ذرياً (`uq_load_awards_active_per_load` & `uq_load_awards_active_per_cycle`):**
  فهارس فريدة جزئية تمنع تماماً وجود أكثر من ترسية بحالة `ActiveEscrowFunded` لنفس الحمولة أو لنفس الدورة.
* **قاعدة الحجز الفوري مقابل قبول العرض:** `award_source = 'BidAcceptance'` يُلزم بوجود `winning_bid_id`، و`'InstantBook'` يُلزم بكون `winning_bid_id IS NULL`.
* **منع أكثر من طلب تراجع نشط للترسية (`uq_lrr_active_per_award`):**
  فهرس فريد جزئي على `load_reversal_requests (award_id)` للحالات النشطة (`PendingCounterpartyResponse`, `MutuallyAgreedPendingAdmin`, `EscalatedToAdminOnTimeout`, `DisputedToAdmin`).
* **العملة والعمولة:** اتساق `EstimatedNetPayoutAmount = AgreedFreightAmount - EstimatedCommissionAmount`، وتلازم `DecisionCurrency` عند وجود `CompensationAmount` أو `CancellationFeeAmount`.

---

## 4. العلاقات والكاردينالية

* **`LoadPublishingCycles` (`1`) ──▶ `LoadAwards` (`0..N` تاريخياً، وبحد أقصى `1` نشطة)**
* **`Bids` (`0..1`) ──▶ `LoadAwards` (`0..1`)**
* **`LoadAwards` (`1`) ──▶ `LoadReversalRequests` (`0..N` تاريخياً، وبحد أقصى `1` نشطة)**
* **`LoadAwards` (`1`) ──▶ `Finance.EscrowOperations` (`0..1`)** *(مرجع منطقي عبر `EscrowOperationId`)*

---

## 5. الفهارس (`Indexes`) وأنماط الاستعلام

| اسم الفهرس | الجدول والأعمدة | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `uq_load_awards_active_per_load` | `load_awards (load_id) WHERE award_status = 'ActiveEscrowFunded'` | `Partial UNIQUE` | خط الدفاع الأخير ضد الترسية المزدوجة عند سباق الحجز الفوري |
| `uq_load_awards_active_per_cycle` | `load_awards (publishing_cycle_id) WHERE award_status = 'ActiveEscrowFunded'` | `Partial UNIQUE` | منع ترسية دورتين أو عرضين داخل الدورة نفسها |
| `ix_lrr_admin_review_queue` | `load_reversal_requests (request_status, updated_at_utc ASC) WHERE request_status IN ('MutuallyAgreedPendingAdmin','EscalatedToAdminOnTimeout','DisputedToAdmin')` | `Partial Composite` | طابور طلبات إلغاء الترسية الجاهزة لفحص `Admin` وحسم `SuperAdmin` |
| `ix_ld_admin_queue` | `load_disputes (dispute_status, created_at_utc ASC)` | `Composite B-Tree` | طابور النزاعات ومراجعة صحة الترسية في `/operations/loads-marketplace` |
| `ix_load_awards_provider_active` | `load_awards (winning_provider_account_id, award_status, awarded_at_utc DESC)` | `Composite B-Tree` | عرض الحمولات المرساة للفائز (`DriverApp` / `PartnerWeb`) |
| `uq_lrr_active_per_award` | `load_reversal_requests (award_id) WHERE request_status IN (...)` | `Partial UNIQUE` | فرض قاعدة «طلب تراجع نشط واحد كحد أقصى لكل ترسية» |
| `ix_lrr_response_deadline` | `load_reversal_requests (response_deadline_utc) WHERE request_status = 'PendingCounterpartyResponse'` | `Partial B-Tree` | مجدول التصعيد التلقائي للإدارة عند عدم رد الطرف الآخر |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| منع الترسية المزدوجة ومنع تعدد طلبات التراجع أو النزاعات النشطة | **PostgreSQL (`Partial UNIQUE` + `AwardVersion`)** | يضمن فشل أي حجز متزامن ثانٍ بـ `Unique/Concurrency` وإرجاع `409 Conflict` دون أي أثر مالي. |
| المعاملة الذرية للترسية والضمان الفوري (`PH04-FEAT-001`) | **.NET / EF Core (`AwardingCommandHandler` + `Finance`)** | حجز الضمان الفوري `100%` (أو ترقية `PublishPreHold` في الحجز الفوري) وإصدار القيد داخل معاملة موحدة؛ ثم إنشاء `LoadAward` بحالة `ActiveEscrowFunded` وتحديث `Loads.LoadStatus = 'EscrowFunded'` و`CycleStatus = 'Awarded'` ذرياً. |
| التحقيق الإداري vs الحسم السيادي للنزاعات (`LoadDisputes`) | **.NET (`Role Guards`)** | يحقق `Admin` ويضيف `recommended_outcome` فقط؛ ولا يصدر التسوية و`EscrowDispositionOperations` إلا `SuperAdmin` مع منع المراجعة الذاتية. |
| حصرية `SuperAdmin` في الإلغاء النهائي للتراجع | **.NET (`Authorization + Domain Guard`)** | لا يتغير `AwardStatus` إلى `CancelledByReversal` إلا بأمر من مستخدم يملك صلاحية `SuperAdmin`، وتبقى الرحلة مستمرة أثناء انتظار الطلب ما لم يصدر `Admin Hold`. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

> **الرموز:** `R` قراءة • `W` إنشاء/قرار • `M` **محجوب (`Masked`)** • `—` غير متاح.

| المرحلة | البيانات | `Shipper App` | `Shipper Web` | `Partner Web` | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|---|
| **PH04: الترسية والحجز الفوري** | `LoadAwards` (`ActiveEscrowFunded`, `NetPayout`, `EscrowOperationId`) | `R/W` (ترسية فورية) | `R/W` | `R/W` (`Outbound` / وفائز `Inbound`) | `R` (السائق المستقل الفائز؛ **`M` لسائق الأسطول**) | `R` |
| **PH04–PH07: طلب إلغاء الترسية** | `LoadReversalRequests` (تقديم/رد) | `R/W` | `R/W` | `R/W` | `R/W` (السائق المستقل الفائز فقط) | `R` (+ تجهيز من `Admin`) |
| **حسم الإلغاء والنزاعات والأثر المالي** | قرار `SuperAdmin` (`LoadReversalRequests` & `LoadDisputes` -> `EscrowDisposition`) | `R` (نتيجة القرار) | `R` (نتيجة القرار) | `R` (نتيجة القرار) | `R` (نتيجة القرار) | `R/W` (`Admin` توصية فقط؛ **`SuperAdmin` قرار مالي حصري**) |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

> **المرجع الفيزيائي المعتمد والحي:** تم تجميع الجداول الثلاثة (`marketplace.load_awards`، `marketplace.load_reversal_requests`، و`marketplace.load_disputes`) بالكامل في: [`database-design/sql/03-init-marketplace.sql`](../sql/03-init-marketplace.sql).

```sql
-- انظر التنفيذ الموحّد الكامل والمحدّث في: database-design/sql/03-init-marketplace.sql
```
