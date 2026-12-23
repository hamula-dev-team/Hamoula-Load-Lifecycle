# مواصفة جدولَيْ العروض وسجل مراجعاتها: `Bids` و`BidRevisionHistory` (`marketplace`)

> **الحالة:** معتمد (`APPROVED` — تم حسم `Conflict-D` وقرارات `/grill-me` ومواءمة `PH03-FEAT-002` و`§5.10` و`CONF-06`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md) • [01-LoadPublishingCycles-and-Snapshots.md](./01-LoadPublishingCycles-and-Snapshots.md)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الخاصية | جدول العروض (`Bids`) | جدول سجل مراجعات العروض (`BidRevisionHistory`) |
|---|---|---|
| **الاسم المنطقي (`C# Entity`)** | `Bid` | `BidRevisionHistory` |
| **الاسم الفيزيائي (`PostgreSQL`)** | `marketplace.bids` | `marketplace.bid_revision_history` |
| **الموديول المالك** | `Marketplace` | `Marketplace` |
| **الدور في الـ `Aggregate`** | كيان العروض التنافسية في نمط **`OpenBidding` فقط** (بينما الحجز الفوري `FixedPriceInstantBook` يذهب مباشرة لجدول الترسية `LoadAwards`) | سجل تدقيق تاريخي غير قابل للتعديل (`Append-Only`) يحفظ كل نسخة سابقة من العرض عند التعديل الناجح |
| **تصنيف الجدول** | `Transactional Entity` | `Append-Only Audit Trail` |
| **عدد الأعمدة** | **28 عموداً** *(تشمل `moderation_reason` لاستبعاد العروض المخالفة)* | **14 عموداً** |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionaries`)

### أ) جدول العروض (`Bids` — `marketplace.bids`) — 28 عموداً

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|
| **1** | `BidId` | `bid_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | `Immutable` (`PK`) | هوية العرض الرسمية (`PK`). |
| **2** | `PublishingCycleId` | `publishing_cycle_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | رابط دورة النشر (`FK -> marketplace.load_publishing_cycles`)؛ يعزل عروض كل دورة عن الدورات الأخرى. |
| **3** | `LoadId` | `load_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | مرجع منطقي للحمولة لتسريع استعلامات التدقيق والتقارير (ثابت). |
| **4** | `BidderAccountId` | `bidder_account_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | حساب مقدم العرض: السائق المستقل أو حساب مكتب/شريك النقل (مرجع منطقي لـ `identity.accounts`). |
| **5** | `SubmittedByActorUserId` | `submitted_by_actor_user_id` | `uuid` | `Guid` | `NOT NULL` | — | `Immutable` | المستخدم الفعلي الذي قدّم العرض (المالك في `v1`، ومهيأ لموظف مكتب النقل المفوض في `v2`). |
| **6** | `BidderType` | `bidder_type` | `text` | `BidderType` (enum) | `NOT NULL` | — | `Immutable` | نوع مقدم العرض: `IndependentDriver` أو `TransportPartner` (`FleetDriver` ممنوع من دخول السوق). |
| **7** | `SubmittedInPhase` | `submitted_in_phase` | `text` | `DistributionPhase` | `NOT NULL` | — | `Immutable` | المرحلة التي قُدّم فيها العرض: `PrivateNetwork` أو `OpenMarketplace` (لعرض شارة الشبكة للمالك في `CONF-02`). |
| **8** | `IsNetworkMemberAtSubmission` | `is_network_member_at_submission` | `boolean` | `bool` | `NOT NULL` | `false` | `Immutable` | لقطة تثبت عضوية السائق في شبكة المالك لحظة التقديم. |
| **9** | `BidStatus` | `bid_status` | `text` | `BidStatus` (enum) | `NOT NULL` | `'Pending'` | `Mutable` | الحالة: `Pending`, `Accepted`, `Withdrawn`, `Rejected`, `NotSelected`, `ExpiredOrClosed`, `DisqualifiedByAdmin`. |
| **10** | `BidVersion` | `bid_version` | `integer` | `int` | `NOT NULL` | `1` | `Mutable` (`>= 1`) | رقم نسخة العرض (`[ConcurrencyCheck]`)؛ يزداد مع كل تعديل لمنع قبول الشاحن لنسخة قديمة (`409 Conflict`). |
| **11** | `OfferedAmount` | `offered_amount` | `numeric(12,2)` | `decimal` | `NOT NULL` | — | `MutableWhilePending` | المبلغ المعروض (`> 0`)؛ قابل للتعديل ما دام العرض `Pending` والدورة مفتوحة. |
| **12** | `LoadCurrency` | `load_currency` | `char(3)` | `string` | `NOT NULL` | — | `Immutable` | عملة العرض (`FK -> administration.currencies`)؛ تطابق عملة دورة النشر ولا تتغير أبداً. |
| **13** | `ProposedVehicleId` | `proposed_vehicle_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Immutable` | مركبة السائق المستقل المختارة (`CONF-06`) — **إلزامية لـ `IndependentDriver` و`NULL` لـ `TransportPartner`** (مرجع منطقي لـ `transport_resources.vehicles`). |
| **14** | `ProposedTruckTypeId` | `proposed_truck_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `MutableWhenLoadUnspecified` | فئة الشاحنة المقترحة (`FK -> administration.truck_types`)؛ قابلة للتعديل فقط إذا كانت الحمولة منشورة بخيار «غير محدد / يقترحه الناقل». |
| **15** | `ProposedBodyTypeId` | `proposed_body_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `MutableWhenLoadUnspecified` | نوع البدن المقترح (`FK -> administration.body_types`). |
| **16** | `ProposedTrailerTypeId` | `proposed_trailer_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `MutableWhenLoadUnspecified` | نوع المقطورة المقترحة (`FK -> administration.trailer_types`). |
| **17** | `ProposedVehicleSummary` | `proposed_vehicle_summary` | `text` | `string?` | `NULL` | `NULL` | `MutableWhenLoadUnspecified` | ملخص وصفي للمركبة أو مواصفة الشاحنة للعرض السريع على الشاحن. |
| **18** | `DriverNotes` | `driver_notes` | `text` | `string?` | `NULL` | `NULL` | `MutableWhilePending` | ملاحظات مقدم العرض وشروطه التشغيلية (تظهر للشاحن وتُراجع عند التعديل). |
| **19** | `IsEdited` | `is_edited` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يصبح `true` عند أول تعديل ناجح للعرض ليظهر للشاحن شارة «مُعدّل» (دون كشف السجل السابق). |
| **20** | `LastRevisedAtUtc` | `last_revised_at_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | `Mutable` | وقت آخر تعديل ناجح بتوقيت `UTC` (يظهر للشاحن بجانب شارة «مُعدّل»). |
| **21** | `WithdrawnAtUtc` | `withdrawn_at_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | `SetOnce` | وقت سحب العرض من مقدم العرض. |
| **22** | `WithdrawalReason` | `withdrawal_reason` | `text` | `string?` | `NULL` | `NULL` | `SetOnce` | سبب السحب (اختياري). |
| **23** | `DecidedAtUtc` / `ModerationReason` | `decided_at_utc`, `moderation_reason` | `timestamptz`, `text` | `DateTimeOffset?`, `string?` | `NULL` | `NULL` | `SetOnce` | وقت حسم العرض (`Accepted` / `Rejected` / `DisqualifiedByAdmin`) مع سبب الاستبعاد الإلزامي عند `DisqualifiedByAdmin`. |
| **24** | `DecidedByActorUserId` | `decided_by_actor_user_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `SetOnce` | معرّف من حسم العرض (الشاحن أو النظام عند الإغلاق/فوز عرض آخر). |
| **25** | `IdempotencyKey` | `idempotency_key` | `text` | `string?` | `NULL` | `NULL` | `Immutable` | مفتاح منع تكرار إرسال نفس العرض عند انقطاع الشبكة. |
| **26** | `CreatedAtUtc` / `UpdatedAtUtc` | `created_at_utc`, `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` / `Mutable` | طوابع الإنشاء والتحديث بتوقيت `UTC` *(عمودان منفصلان في DDL؛ المجموع الفعلي = **27 عموداً**)*. |

---

### ب) جدول سجل مراجعات العروض (`BidRevisionHistory` — `marketplace.bid_revision_history`) — 14 عموداً

> **قاعدة الرؤية والأمان (`§5.10`):** يُحفظ في قاعدة البيانات ويكون متاحاً **لصاحب العرض نفسه ولـ `Admin` و`SuperAdmin` فقط**، **ويُحجب تماماً عن الشاحن** (يرى الشاحن أحدث نسخة على `Bids` فقط مع شارة «مُعدّل»).

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|
| **1** | `RevisionId` | `revision_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | هوية سجل المراجعة (`PK`). |
| **2** | `BidId` | `bid_id` | `uuid` | `Guid` | `NOT NULL` | — | رابط العرض (`FK -> marketplace.bids` — `ON DELETE RESTRICT`). |
| **3** | `PublishingCycleId` | `publishing_cycle_id` | `uuid` | `Guid` | `NOT NULL` | — | مرجع دورة النشر لتسريع استعلامات التدقيق والنزاعات. |
| **4** | `RevisionNumber` | `revision_number` | `integer` | `int` | `NOT NULL` | — | رقم المراجعة التسلسلي على العرض (`1, 2, 3...`, `UNIQUE(BidId, RevisionNumber)`). |
| **5** | `PreviousVersion` | `previous_version` | `integer` | `int` | `NOT NULL` | — | رقم `BidVersion` قبل التعديل (`>= 1`). |
| **6** | `NewVersion` | `new_version` | `integer` | `int` | `NOT NULL` | — | رقم `BidVersion` بعد التعديل (`= PreviousVersion + 1`). |
| **7** | `PreviousAmount` | `previous_amount` | `numeric(12,2)` | `decimal` | `NOT NULL` | — | السعر قبل التعديل (`> 0`). |
| **8** | `NewAmount` | `new_amount` | `numeric(12,2)` | `decimal` | `NOT NULL` | — | السعر بعد التعديل (`> 0`). |
| **9** | `ChangedFields` | `changed_fields` | `text[]` | `string[]` | `NOT NULL` | — | قائمة أسماء الحقول التي تغيرت في هذه المراجعة (مثل `{'OfferedAmount', 'DriverNotes'}`). |
| **10** | `PreviousSnapshotJson` | `previous_snapshot_json` | `jsonb` | `string` | `NOT NULL` | — | لقطة القيم السابقة الكاملة قبل الاستبدال. |
| **11** | `NewSnapshotJson` | `new_snapshot_json` | `jsonb` | `string` | `NOT NULL` | — | لقطة القيم الجديدة الكاملة بعد التعديل. |
| **12** | `ChangeReason` | `change_reason` | `text` | `string?` | `NULL` | `NULL` | سبب التعديل الاختياري إن أدخله مقدم العرض. |
| **13** | `RevisedByActorUserId` | `revised_by_actor_user_id` | `uuid` | `Guid` | `NOT NULL` | — | المستخدم الذي نفّذ التعديل. |
| **14** | `RevisedAtUtc` | `revised_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | وقت التعديل بتوقيت `UTC`. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **منع أكثر من عرض نشط لنفس الناقل في الدورة (`uq_bids_active_pending_per_bidder`):**
  `UNIQUE (publishing_cycle_id, bidder_account_id) WHERE bid_status = 'Pending'`.
* **قاعدة المركبة وفق نوع المزايد (`CONF-06`):**
  `IndependentDriver` يُلزم بـ `proposed_vehicle_id IS NOT NULL`، بينما `TransportPartner` تكون له `proposed_vehicle_id IS NULL`.
* **عزل سجل المراجعات (`Append-Only Trigger`):**
  `trg_bid_revision_history_append_only` يمنع أي `UPDATE` أو `DELETE` على `bid_revision_history`.
* **المفاتيح الخارجية للكتالوجات (`ADR-DB-001`):** ربط `load_currency`, `proposed_truck_type_id`, `proposed_body_type_id`, `proposed_trailer_type_id` بـ `administration.*` عبر `ON DELETE RESTRICT`.

---

## 4. العلاقات والكاردينالية

* **`LoadPublishingCycles` (`1`) ──▶ `Bids` (`N`):** علاقة `ON DELETE RESTRICT`.
* **`Bids` (`1`) ──▶ `BidRevisionHistory` (`N`):** علاقة `ON DELETE RESTRICT` (`Append-Only`).
* **`Bids` (`0..1`) ──▶ `LoadAwards` (`1`):** في `OpenBidding` تشير الترسية إلى `WinningBidId` (بينما في `FixedPriceInstantBook` يكون `WinningBidId = NULL`).

---

## 5. الفهارس (`Indexes`) وأنماط الاستعلام

| اسم الفهرس | الجدول والأعمدة | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `uq_bids_active_pending_per_bidder` | `bids (publishing_cycle_id, bidder_account_id) WHERE bid_status = 'Pending'` | `Partial UNIQUE` | منع تقديم أكثر من عرض معلق واحد من نفس السائق/المكتب على الدورة نفسها |
| `uq_bids_bidder_idempotency` | `bids (bidder_account_id, idempotency_key) WHERE idempotency_key IS NOT NULL` | `Partial UNIQUE` | منع تكرار العرض عند انقطاع الشبكة |
| `ix_bids_cycle_status_amount` | `bids (publishing_cycle_id, bid_status, offered_amount ASC, created_at_utc ASC)` | `Composite B-Tree` | شاشة الشاحن لمقارنة العروض المعلقة مرتبة من الأقل سعراً |
| `ix_bids_bidder_history` | `bids (bidder_account_id, bid_status, created_at_utc DESC)` | `Composite B-Tree` | شاشة «عروضي» في تطبيق السائق وبوابة شريك النقل |
| `uq_bid_rev_bid_number` | `bid_revision_history (bid_id, revision_number)` | `UNIQUE B-Tree` | تسلسل مراجعات العرض واستعراض التاريخ الكامل للإدارة والمزايد |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| منع تعدد العروض `Pending`، قفل المراجعات `Append-Only`، و`BidVersion` | **PostgreSQL (`Partial UNIQUE`, `Trigger`, `ConcurrencyCheck`)** | حماية ذرية ضد التعديل المتزامن أو قبول نسخة قديمة من العرض. |
| التحقق من فتح الدورة وموعد الانتهاء وتطابق العملة وخلو `LoadHolds` | **.NET / EF Core (`SubmitBid / ReviseBid / AcceptBid`)** | قفل صف الدورة (`CycleVersion` / `FOR UPDATE`)، التحقق من `cycle_status = 'Published'` و`(bidding_deadline_utc IS NULL OR bidding_deadline_utc > now())`، ومنع العرض من مالك الحمولة على حمولته، ومنع تعديل نوع الشاحنة إذا كان محدداً في اللقطة. |
| حجب `BidRevisionHistory` عن الشاحن، وحجب عروض الشبكة عن متنافسي السوق (`CONF-02`) | **.NET / API Projections** | الشاحن يرى فقط `IsEdited` و`LastRevisedAtUtc` على `Bids`؛ ومتنافسو السوق لا يرون عروض غيرهم مطلقاً. |
| حسم `Conflict-D` في `Loads` | **تحديث `01-Loads.md` و`01-init-ph01-and-catalogs.sql`** | في `FixedPriceInstantBook` (`IsNegotiable = false`) إلزام `TruckType` + (`BodyType` أو `TrailerType` ما عدا `OTHER`) + السعر؛ وفي `OpenBidding` (`IsNegotiable = true`) مرونة ترك `TruckType` والميزانية اختياريين. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

> **الرموز:** `R` قراءة • `W` تقديم/تعديل/سحب/قرار • `M` **محجوب (`Masked`)** • `—` غير متاح.

| المرحلة | البيانات | `Shipper App` | `Shipper Web` | `Partner Web` | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|---|
| **PH03: تقديم وتعديل وسحب العرض** | سجل `Bids` | `R` (يرى عروض دورته؛ **آخر نسخة فقط** + شارة «مُعدّل») | `R` (يرى عروض دورته؛ **آخر نسخة فقط** + شارة «مُعدّل») | `R/W` (يرى عروض حمولته في `Outbound`؛ ويقدّم/يعدّل/يسحب باسم المكتب في `Inbound`) | `R/W` (للسائق المستقل فقط؛ **`M` لسائق الأسطول**) | `R` |
| **PH03: سجل مراجعات العرض** | `BidRevisionHistory` | **`M` (محجوب عن الشاحن)** | **`M` (محجوب عن الشاحن)** | `R` (لعروضه المقدمة باسمه فقط؛ **`M` لعروض السائقين على حمولاته**) | `R` (لعروضه هو فقط؛ **`M` لسائق الأسطول**) | `R` (تدقيق كامل) |
| **PH04: قبول أو رفض عرض أو استبعاد عرض مخالف** | تحديث `BidStatus` + `BidVersion` + `ModerationReason` | `W` (قبول/رفض) | `W` (قبول/رفض) | `W` (`Outbound` فقط) | `R` (نتيجة عرضه) | `R/W` (`DisqualifiedByAdmin` للعروض المخالفة عبر `Admin`/`SuperAdmin`) |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

```sql
-- 1. Bids Table (OpenBidding Only)
CREATE TABLE marketplace.bids (
    bid_id                              uuid            NOT NULL DEFAULT gen_random_uuid(),
    publishing_cycle_id                 uuid            NOT NULL,
    load_id                             uuid            NOT NULL,
    bidder_account_id                   uuid            NOT NULL,
    submitted_by_actor_user_id          uuid            NOT NULL,
    bidder_type                         text            NOT NULL,
    submitted_in_phase                  text            NOT NULL,
    is_network_member_at_submission     boolean         NOT NULL DEFAULT false,

    bid_status                          text            NOT NULL DEFAULT 'Pending',
    bid_version                         integer         NOT NULL DEFAULT 1,
    offered_amount                      numeric(12,2)   NOT NULL,
    load_currency                       char(3)         NOT NULL,

    proposed_vehicle_id                 uuid            NULL,
    proposed_truck_type_id              uuid            NULL,
    proposed_body_type_id               uuid            NULL,
    proposed_trailer_type_id            uuid            NULL,
    proposed_vehicle_summary            text            NULL,
    driver_notes                        text            NULL,

    is_edited                           boolean         NOT NULL DEFAULT false,
    last_revised_at_utc                 timestamptz     NULL,
    withdrawn_at_utc                    timestamptz     NULL,
    withdrawal_reason                   text            NULL,
    decided_at_utc                      timestamptz     NULL,
    decided_by_actor_user_id            uuid            NULL,
    moderation_reason                   text            NULL,
    idempotency_key                     text            NULL,
    created_at_utc                      timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_bids PRIMARY KEY (bid_id),
    CONSTRAINT fk_bids_cycle FOREIGN KEY (publishing_cycle_id)
        REFERENCES marketplace.load_publishing_cycles (publishing_cycle_id) ON DELETE RESTRICT,

    -- Cross-Schema FKs to Static Administration Catalogs (ADR-DB-001)
    CONSTRAINT fk_bids_currency FOREIGN KEY (load_currency)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_bids_truck_type FOREIGN KEY (proposed_truck_type_id)
        REFERENCES administration.truck_types (truck_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_bids_body_type FOREIGN KEY (proposed_body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_bids_trailer_type FOREIGN KEY (proposed_trailer_type_id)
        REFERENCES administration.trailer_types (trailer_type_id) ON DELETE RESTRICT,

    CONSTRAINT chk_bids_bidder_type CHECK (bidder_type IN ('IndependentDriver', 'TransportPartner')),
    CONSTRAINT chk_bids_submitted_phase CHECK (submitted_in_phase IN ('PrivateNetwork', 'OpenMarketplace')),
    CONSTRAINT chk_bids_status CHECK (bid_status IN (
        'Pending', 'Accepted', 'Withdrawn', 'Rejected', 'NotSelected', 'ExpiredOrClosed', 'DisqualifiedByAdmin'
    )),
    CONSTRAINT chk_bids_status_metadata CHECK (
        (bid_status <> 'Withdrawn' OR withdrawn_at_utc IS NOT NULL)
        AND
        (bid_status NOT IN ('Accepted', 'Rejected') OR decided_at_utc IS NOT NULL)
        AND
        (bid_status <> 'DisqualifiedByAdmin' OR (
            decided_at_utc IS NOT NULL
            AND decided_by_actor_user_id IS NOT NULL
            AND btrim(COALESCE(moderation_reason, '')) <> ''
        ))
    ),
    CONSTRAINT chk_bids_version CHECK (bid_version >= 1),
    CONSTRAINT chk_bids_amount_positive CHECK (offered_amount > 0),
    CONSTRAINT chk_bids_vehicle_by_bidder_type CHECK (
        (bidder_type = 'IndependentDriver' AND proposed_vehicle_id IS NOT NULL)
        OR
        (bidder_type = 'TransportPartner' AND proposed_vehicle_id IS NULL)
    ),
    CONSTRAINT chk_bids_edit_consistency CHECK (
        (is_edited = false AND last_revised_at_utc IS NULL) OR
        (is_edited = true  AND last_revised_at_utc IS NOT NULL)
    )
);

CREATE UNIQUE INDEX uq_bids_active_pending_per_bidder
    ON marketplace.bids (publishing_cycle_id, bidder_account_id)
    WHERE bid_status = 'Pending';

CREATE UNIQUE INDEX uq_bids_bidder_idempotency
    ON marketplace.bids (bidder_account_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

CREATE INDEX ix_bids_cycle_status_amount
    ON marketplace.bids (publishing_cycle_id, bid_status, offered_amount ASC, created_at_utc ASC);

CREATE INDEX ix_bids_bidder_history
    ON marketplace.bids (bidder_account_id, bid_status, created_at_utc DESC);

-- 2. Bid Revision History (Append-Only Audit Trail)
CREATE TABLE marketplace.bid_revision_history (
    revision_id                 uuid            NOT NULL DEFAULT gen_random_uuid(),
    bid_id                      uuid            NOT NULL,
    publishing_cycle_id         uuid            NOT NULL,
    revision_number             integer         NOT NULL,
    previous_version            integer         NOT NULL,
    new_version                 integer         NOT NULL,
    previous_amount             numeric(12,2)   NOT NULL,
    new_amount                  numeric(12,2)   NOT NULL,
    changed_fields              text[]          NOT NULL,
    previous_snapshot_json      jsonb           NOT NULL,
    new_snapshot_json           jsonb           NOT NULL,
    change_reason               text            NULL,
    revised_by_actor_user_id    uuid            NOT NULL,
    revised_at_utc              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_bid_revision_history PRIMARY KEY (revision_id),
    CONSTRAINT fk_bid_rev_bid FOREIGN KEY (bid_id)
        REFERENCES marketplace.bids (bid_id) ON DELETE RESTRICT,
    CONSTRAINT uq_bid_rev_bid_number UNIQUE (bid_id, revision_number),

    CONSTRAINT chk_bid_rev_number CHECK (revision_number >= 1),
    CONSTRAINT chk_bid_rev_versions CHECK (previous_version >= 1 AND new_version = previous_version + 1),
    CONSTRAINT chk_bid_rev_amounts CHECK (previous_amount > 0 AND new_amount > 0),
    CONSTRAINT chk_bid_rev_changed_fields CHECK (cardinality(changed_fields) >= 1)
);

CREATE OR REPLACE FUNCTION marketplace.fn_prevent_bid_revision_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Table %.% is append-only; % operations are forbidden.',
        TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP;
END;
$$;

CREATE TRIGGER trg_bid_revision_history_append_only
    BEFORE UPDATE OR DELETE ON marketplace.bid_revision_history
    FOR EACH ROW
    EXECUTE FUNCTION marketplace.fn_prevent_bid_revision_mutation();
```
