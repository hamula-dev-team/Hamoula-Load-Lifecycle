# DB-PH04-001 — التصميم الفيزيائي لجدول LoadAwards

> **تحديث مرجعي (`v1 Implementation Decision — 2026-12-22`):** تم اعتماد نموذج **الترسية المموّلة فورياً (`Instant-Funded Unified Awarding` — `ActiveEscrowFunded` / `EscrowFunded` بدون `PaymentTimeout` أو `PendingEscrow`)** كمرجع تنفيذي وحيد للإصدار `v1`. المرجع الفيزيائي المعتمد والفعلي للـ DDL وEF Core هو [`database-design/03-Marketplace-Awarding/03-LoadAwards-and-Reversals.md`](../../database-design/03-Marketplace-Awarding/03-LoadAwards-and-Reversals.md) و[`database-design/sql/03-init-marketplace.sql`](../../database-design/sql/03-init-marketplace.sql). يظل هذا المستند محفوظاً كمرجع تاريخي للتصميم المبدئي فقط.

- **المرحلة:** PH04 — الترسية الموحدة وتثبيت الالتزامات التشغيلية وإدارة التراجع.
- **الكيان المنطقي:** LoadAward.
- **اسم الجدول المقترح:** LoadAwards.
- **المالك:** OffersAgreements.
- **الحالة:** APPROVED — التصميم معتمد من مالك المنتج.
- **عدد الأعمدة:** 20 عموداً.
- **المنصة المستهدفة:** PostgreSQL مع ASP.NET Core وEF Core وNpgsql.
- **قيد معماري:** هذا مستند تصميم فقط؛ لا DDL ولا EF Core Migrations ولا تقسيم PostgreSQL Schemas قبل اكتمال PH09 والمراجعة التكاملية.

## 1. الغرض وحدود المسؤولية

يمثل LoadAwards السجل الدائم لكل عملية ترسية ناجحة لحمولة ضمن دورة نشر محددة، سواء نتجت عن قبول عرض OpenBidding أو عن FixedPriceInstantBook. يحفظ السجل حقيقة الترسية التاريخية وبيانات الالتزام التجاري الأساسية، ولا يعاد تدويره عند انتهاء الترسية أو التراجع عنها.

وفق DEC-BE-001 §5.15 و§5.16:
- تثبت الترسية أولاً في PH04 بحالة Awarded.
- تبقى الترسية Awarded أثناء انتظار اكتمال 100% Escrow Hold؛ ولا تنشأ حالة PendingEscrow في AwardStatus أو Loads.Status أو PublishingCycle.Status.
- يبدأ DeadlineAtUtc عند تثبيت الترسية ويكون موعداً مرجعياً ثابتاً.
- لا يبدأ Assignment في PH06 قبل تأكيد 100% Escrow Hold وLedger Commit.
- إذا انتهت المهلة دون Ledger Commit، تتحول الترسية إلى PaymentExpired وفق BR-125.
- التراجع بعد Awarded لا يتم بإلغاء أحادي؛ بل عبر LoadReversalRequests ومسار §5.24، وعند اعتماد الإلغاء النهائي تتحول الترسية إلى Reversed.

لا ينشئ هذا الجدول Agreement مستقلاً في v1، ولا يملك محافظ أو أرصدة أو Ledger أو Escrow operations؛ هذه البيانات مسؤولية PH05/Finance.

## 2. الأعمدة المعتمدة — 20 عموداً

| # | العمود | PostgreSQL Type | Nullability | الغرض والقواعد |
|---:|---|---|---|---|
| 1 | LoadAwardId | uuid | NOT NULL | PK؛ معرف مستقل لكل ترسية تاريخية |
| 2 | LoadId | uuid | NOT NULL | مرجع منطقي إلى الحمولة في transport_requests |
| 3 | PublishingCycleId | uuid | NOT NULL | مرجع منطقي إلى دورة النشر التي أنتجت الترسية |
| 4 | AwardSource | text | NOT NULL | OpenBidding أو FixedPriceInstantBook |
| 5 | WinningProviderAccountId | uuid | NOT NULL | مرجع منطقي إلى حساب مقدم الخدمة الفائز |
| 6 | WinningBidId | uuid | NULL | FK داخلي إلى Bids؛ مطلوب في OpenBidding وNULL في FixedPriceInstantBook |
| 7 | SelectedTruckId | uuid | NULL | مرجع منطقي إلى TransportResources للمركبة الفعلية التي اختارها IndependentDriver؛ NULL لـTransportPartner |
| 8 | ApprovedPrice | numeric(20,4) | NOT NULL | السعر النهائي المعتمد لحظة الترسية؛ أكبر من صفر |
| 9 | CurrencyCode | text | NOT NULL | رمز العملة المثبت وقت الترسية؛ لا يعتمد على إعدادات متغيرة لاحقاً |
| 10 | AwardStatus | text | NOT NULL | Awarded أو PaymentExpired أو Reversed |
| 11 | AwardedAtUtc | timestamptz | NOT NULL | وقت تثبيت الترسية UTC؛ تاريخ أصلي لا يعاد كتابته |
| 12 | DeadlineAtUtc | timestamptz | NOT NULL | الموعد النهائي الثابت لإتمام الضمان، ويجب أن يكون بعد AwardedAtUtc |
| 13 | PaymentExpiredAtUtc | timestamptz | NULL | وقت تطبيق PaymentTimeout عند الانتقال إلى PaymentExpired |
| 14 | ReversedAtUtc | timestamptz | NULL | وقت اعتماد الإلغاء النهائي عند الانتقال إلى Reversed |
| 15 | ReversalRequestId | uuid | NULL | مرجع منطقي إلى LoadReversalRequests؛ لا FK حتى اعتماد DB-PH04-002 |
| 16 | AwardInitiatedByActorUserId | uuid | NOT NULL | مرجع منطقي إلى المستخدم الذي نفذ بدء الترسية؛ يستخرج من سياق المصادقة الموثوق |
| 17 | AwardStatusChangedAtUtc | timestamptz | NOT NULL | وقت آخر انتقال لحالة الترسية؛ يساوي AwardedAtUtc عند الإنشاء |
| 18 | CreatedAtUtc | timestamptz | NOT NULL | وقت إنشاء السجل؛ UTC |
| 19 | UpdatedAtUtc | timestamptz | NOT NULL | وقت آخر تحديث ناجح؛ UTC |
| 20 | ConcurrencyVersion | integer | NOT NULL | يبدأ من 1 ويزيد مع كل تحديث ناجح لحماية التزامن المتفائل |

### 2.1 قواعد القيم والملكية

1. ينشأ سجل واحد فقط لكل ترسية ناجحة؛ لا ينشأ سجل عند محاولة ترسية فاشلة.
2. AwardSource = OpenBidding يقتضي WinningBidId غير NULL.
3. AwardSource = FixedPriceInstantBook يقتضي WinningBidId = NULL.
4. SelectedTruckId هو معرف المركبة الفعلية، وليس TruckTypeId أو BodyTypeId أو TrailerTypeId.
5. في OpenBidding ينسخ SelectedTruckId من Bids الفائز دون إعادة اختيار؛ وفي FixedPriceInstantBook يحفظ الاختيار الذي تم التحقق منه ضمن مسار الحجز.
6. IndependentDriver يحدد مركبته عند العرض/الحجز وفق BR-151؛ إذا كانت له مركبة مؤهلة واحدة يحددها Backend تلقائياً، وإذا تعددت يختار واحدة. TransportPartner يترك SelectedTruckId NULL ويؤجل اختيار المركبة إلى PH06 وفق BR-150.
7. ApprovedPrice وCurrencyCode قيمتان تاريخيتان؛ لا يعاد اشتقاقهما من Bid أو Load بعد الترسية.
8. DeadlineAtUtc قيمة ثابتة تثبت عند الترسية من إعداد المهلة المطبق وقتها. لا يعاد حسابها عند إعادة المحاولة أو تشغيل المجدول.
9. AwardedAtUtc لا يتغير عند PaymentExpired أو Reversed.
10. ReversalRequestId مرجع منطقي فقط في هذا القرار؛ تحدد قواعد الربط النهائي بعد اعتماد DB-PH04-002.
11. لا تحفظ تفاصيل EscrowSettingsSnapshot أو الرصيد أو Ledger أو Wallet أو رسوم/عمولات Finance داخل LoadAwards.
12. لا تنسخ بيانات مقدم الخدمة الشخصية أو التجارية إلى الجدول.

## 3. المالك وحدود الموديولات

LoadAwards مملوك لموديول OffersAgreements، وهو المالك نفسه لجدول Bids. يسمح ذلك بعلاقة FK فيزيائية داخل الموديول بين WinningBidId وBids.BidId.

| الحقل | المرجع | نوع العلاقة | FK فيزيائي؟ |
|---|---|---|---|
| WinningBidId | Bids.BidId داخل OffersAgreements | داخلي | نعم، ON DELETE RESTRICT |
| LoadId | Load.LoadId في transport_requests | عابر للموديولات | لا |
| PublishingCycleId | PublishingCycle.PublishingCycleId في transport_requests | عابر للموديولات | لا |
| WinningProviderAccountId | UserManagement account | عابر للموديولات | لا |
| SelectedTruckId | TransportResources truck | عابر للموديولات | لا |
| AwardInitiatedByActorUserId | UserManagement/Identity actor context | عابر للموديولات | لا |
| ReversalRequestId | LoadReversalRequests ضمن تصميم PH04-002 | مؤجل | لا حالياً |

لا تنشأ Cross-Module Foreign Keys، ولا استعلامات أو كتابات مباشرة إلى DbContext لموديول آخر. يتحقق Backend من المراجع عبر العقود المملوكة للموديولات المصدرية.

## 4. AwardSource ومطابقة مساري الترسية

| AwardSource | سبب الترسية | WinningBidId | SelectedTruckId |
|---|---|---|---|
| OpenBidding | قبول الشاحن لعرض Pending صالح بعد التحقق من BidVersion | NOT NULL | ينسخ من Bid الفائز |
| FixedPriceInstantBook | نجاح أول حجز فوري مؤهل ذرياً | NULL | ينسخ من نتيجة الحجز المؤكدة |

كلا المسارين ينفذان PH04 Unified Awarding ويولدان سجل LoadAwards واحداً بالبيانات المرجعية نفسها. لا ينشأ جدول ترسية منفصل لكل مسار، ولا يعاد استخدام Bids لمسار FixedPriceInstantBook.

## 5. مصفوفة AwardStatus والانتقالات

الحالات النهائية المعتمدة ثلاث فقط:

| AwardStatus | المعنى | التاريخ المرتبط |
|---|---|---|
| Awarded | تم تثبيت الترسية؛ وتشمل فترة انتظار الضمان | PaymentExpiredAtUtc=NULL وReversedAtUtc=NULL |
| PaymentExpired | انتهت DeadlineAtUtc دون Ledger Commit صالح وألغيت الترسية آلياً | PaymentExpiredAtUtc NOT NULL وReversedAtUtc=NULL |
| Reversed | اعتمد الإلغاء النهائي عبر Workflow §5.24 | ReversedAtUtc NOT NULL وPaymentExpiredAtUtc=NULL |

الانتقالات المسموحة:
- إنشاء السجل: Awarded فقط.
- Awarded → PaymentExpired عند تطبيق PaymentTimeout وفق BR-125.
- Awarded → Reversed عند اعتماد الإلغاء النهائي عبر المسار المخول وفق §5.24.
- لا انتقال من PaymentExpired إلى Reversed أو Awarded.
- لا انتقال من Reversed إلى PaymentExpired أو Awarded.
- إعادة النشر بعد PaymentExpired تنشئ PublishingCycle جديداً وسجل LoadAwards جديداً عند حدوث ترسية جديدة؛ لا يعاد فتح السجل القديم.

PendingEscrow ليست قيمة في AwardStatus. انتظار الضمان يُفهم من AwardStatus=Awarded مع عدم تحقق Ledger Commit في Finance، وليس من حالة إضافية في هذا الجدول.

## 6. المفاتيح والقيود

### 6.1 المفتاح الأساسي وFK الداخلي

- PK_LoadAwards: PRIMARY KEY (LoadAwardId).
- FK_LoadAwards_WinningBidId: FOREIGN KEY (WinningBidId) REFERENCES Bids(BidId) ON DELETE RESTRICT.
- يقبل FK قيمة NULL في مسار FixedPriceInstantBook.

### 6.2 القيود

| الاسم | التعريف | الغرض |
|---|---|---|
| PK_LoadAwards | PRIMARY KEY (LoadAwardId) | هوية السجل التاريخي |
| FK_LoadAwards_WinningBidId | REFERENCES Bids(BidId) ON DELETE RESTRICT | حماية العرض الذي أنتج الترسية |
| UQ_LoadAwards_LoadId_PublishingCycleId | UNIQUE (LoadId, PublishingCycleId) | يمنع إنشاء أكثر من ترسية واحدة للحمولة نفسها داخل دورة النشر نفسها |
| CK_LoadAwards_AwardSource | AwardSource IN ('OpenBidding','FixedPriceInstantBook') | حصر مصدر الترسية |
| CK_LoadAwards_AwardStatus | AwardStatus IN ('Awarded','PaymentExpired','Reversed') | حصر حالات الترسية الثلاث |
| CK_LoadAwards_ApprovedPrice_Positive | ApprovedPrice > 0 | منع السعر الصفري أو السالب |
| CK_LoadAwards_DeadlineAfterAward | DeadlineAtUtc > AwardedAtUtc | ضمان ترتيب مهلة الضمان بعد الترسية |
| CK_LoadAwards_ConcurrencyVersion_Positive | ConcurrencyVersion >= 1 | صحة رمز التزامن |
| CK_LoadAwards_SourceBidConsistency | OpenBidding مع WinningBidId غير NULL، وFixedPriceInstantBook مع WinningBidId NULL | اتساق مصدر الترسية |
| CK_LoadAwards_StatusTimestamps | يربط AwardStatus بوجود التاريخ الموافق وغياب تاريخ الحالة الأخرى | منع حالة نهائية بلا وقت انتقال |

قيد اتساق المصدر:

```sql
CHECK (
    (AwardSource = 'OpenBidding' AND WinningBidId IS NOT NULL)
    OR
    (AwardSource = 'FixedPriceInstantBook' AND WinningBidId IS NULL)
)
```

قيد اتساق الحالة والتواريخ:

```sql
CHECK (
    (
        AwardStatus = 'Awarded'
        AND PaymentExpiredAtUtc IS NULL
        AND ReversedAtUtc IS NULL
    )
    OR
    (
        AwardStatus = 'PaymentExpired'
        AND PaymentExpiredAtUtc IS NOT NULL
        AND ReversedAtUtc IS NULL
    )
    OR
    (
        AwardStatus = 'Reversed'
        AND ReversedAtUtc IS NOT NULL
        AND PaymentExpiredAtUtc IS NULL
    )
)
```

تطبق قيود انتقال الحالة المسموح (Awarded إلى حالة نهائية واحدة فقط) في منطق المجال/المعاملة؛ CHECK أعلاه يثبت اتساق الصف الحالي ولا يثبت تاريخ الانتقال السابق بمفرده.

### 6.3 توضيح قيدي التفرد — حسم النقطتين الفرعيتين

**أ. قيد UNIQUE(LoadId, PublishingCycleId):**
- لا يسمح بأكثر من سجل LoadAwards للزوج نفسه داخل دورة النشر الواحدة، حتى لو حاول مساران متزامنان إنشاء ترسية.
- لا يمنع وجود سجلات تاريخية متعددة للحمولة نفسها عبر PublishingCycleId مختلفة.
- عند إعادة النشر بعد PaymentExpired، تنشأ دورة جديدة؛ وبالتالي يسمح بسجل ترسية جديد للحمولة نفسها ضمن الدورة الجديدة.
- يمنع هذا القيد إعادة استخدام الدورة نفسها لإنشاء ترسية تاريخية ثانية، وهو مستقل عن قيد الترسية الفعالة الواحدة أدناه.

**ب. قيد الترسية الفعالة الواحدة لكل حمولة:**

```sql
CREATE UNIQUE INDEX UX_LoadAwards_OneAwardedPerLoad
ON LoadAwards (LoadId)
WHERE AwardStatus = 'Awarded';
```

- يمنع وجود أكثر من ترسية بحالة Awarded للحمولة نفسها في الوقت ذاته.
- يظل PaymentExpired وReversed محفوظين ولا يمنعان ترسية لاحقة في دورة نشر جديدة.
- يظل هذا القيد حاجز سلامة نهائياً حتى مع وجود أقفال وتحقق مسبق في Backend.

## 7. الفهارس

| الاسم | النوع | الأعمدة | الشرط/الغرض |
|---|---|---|---|
| UX_LoadAwards_OneAwardedPerLoad | UNIQUE Partial B-tree | (LoadId) | WHERE AwardStatus = 'Awarded'؛ ترسية فعالة واحدة لكل حمولة |
| UQ_LoadAwards_LoadId_PublishingCycleId | UNIQUE B-tree | (LoadId, PublishingCycleId) | تفرد الترسية داخل الدورة |
| UX_LoadAwards_WinningBidId | UNIQUE Partial B-tree | (WinningBidId) | WHERE WinningBidId IS NOT NULL؛ منع استخدام العرض نفسه لترسيتين |
| IX_LoadAwards_DeadlineAtUtc | Partial B-tree | (DeadlineAtUtc, LoadAwardId) | WHERE AwardStatus = 'Awarded'؛ خدمة عامل انتهاء مهلة الضمان |
| IX_LoadAwards_WinningProviderAccountId_AwardedAtUtc | B-tree | (WinningProviderAccountId, AwardedAtUtc DESC) | سجل ترسيات مقدم الخدمة زمنياً |

تعريف فهرس المهلة:

```sql
CREATE INDEX IX_LoadAwards_DeadlineAtUtc
ON LoadAwards (DeadlineAtUtc, LoadAwardId)
WHERE AwardStatus = 'Awarded';
```

استعلام العامل المفاهيمي:

```sql
SELECT LoadAwardId, LoadId, DeadlineAtUtc
FROM LoadAwards
WHERE AwardStatus = 'Awarded'
  AND DeadlineAtUtc <= clock_timestamp()
ORDER BY DeadlineAtUtc, LoadAwardId;
```

لا يستخدم clock_timestamp() داخل predicate الفهرس الجزئي؛ الشرط ثابت على AwardStatus، والوقت يطبق في الاستعلام. لا يعتمد الفهرس على حالة Pending لأنها غير موجودة في AwardStatus.

لا يضاف فهرس منفصل على PublishingCycleId الآن؛ يعاد تقييمه عند تثبيت استعلامات PH04 الفعلية ومراجعة الأداء قبل Migrations. ولا يضاف فهرس منفصل على AwardStatus أو ConcurrencyVersion أو CurrencyCode أو ApprovedPrice دون نمط استعلام مثبت.

## 8. قواعد SelectedTruckId وتكامله مع DB-PH03-001 وDB-PH03-003

- Bids.SelectedTruckId يحدد المركبة الفعلية التي اختارها IndependentDriver عند تقديم عرض OpenBidding وفق BR-151.
- إذا كان IndependentDriver يملك مركبة مؤهلة واحدة، يحددها Backend تلقائياً؛ وإذا تعددت، يختار واحدة عند تقديم العرض.
- TransportPartner لا يحدد SelectedTruckId في العرض؛ التخصيص واختيار المركبة من مسؤولية PH06 وفق BR-150.
- عند ترسية OpenBidding، تنسخ قيمة Bids.SelectedTruckId إلى LoadAwards.SelectedTruckId في معاملة الترسية نفسها.
- في FixedPriceInstantBook، يحفظ LoadAwards.SelectedTruckId من بيانات الحجز التي تم التحقق منها وفق DB-PH03-003.
- لا ينشأ FK فيزيائي من LoadAwards أو Bids إلى TransportResources.
- لا يعاد اختيار الشاحنة أو استبدالها بصمت في PH04؛ أي استبدال لاحق يتبع قواعد PH06.

## 9. DeadlineAtUtc وحدود PH05/Finance

DeadlineAtUtc في LoadAwards هو الموعد المرجعي الثابت للترسية، ويجب أن يحقق DeadlineAtUtc > AwardedAtUtc.

الملكية:
- OffersAgreements/PH04: هوية الترسية وAwardedAtUtc وDeadlineAtUtc وAwardStatus.
- Administration/SystemSettings: مصدر إعداد مهلة الضمان القابلة للضبط وفق BR-123، بحسب العقد الذي يثبته PH05.
- Finance/PH05: EscrowSettingsSnapshot التفصيلي، المحافظ، الأرصدة، Atomic Balance Re-Verification، عمليات الحجز، Ledger Commit، والعكس المالي.
- Load domain: حالة الحمولة PaymentExpired وتكامل الانتقال مع الترسية والدورة.

لا تضاف إلى LoadAwards حقول JSONB لتكرار EscrowSettingsSnapshot، ولا حقول Ledger أو Wallet أو AmountHeld أو EscrowStatus؛ فهذه مسؤولية Finance. تحفظ قيمة الموعد النهائي النهائية في LoadAwards كي لا يعاد حسابها من إعدادات تغيرت لاحقاً.

### 9.1 PaymentExpired

عند انتهاء المهلة دون Ledger Commit صالح:
1. يعيد العامل قراءة LoadAwards ويتحقق من AwardStatus=Awarded.
2. يعيد فحص DeadlineAtUtc باستخدام clock_timestamp() بعد القفل المناسب.
3. يتحقق من حقيقة Ledger Commit عبر عقد Finance الموثوق؛ عدم وصول إشعار وحده لا يثبت عدم حدوث القيد.
4. إذا لم يوجد Ledger Commit صالح، يحدث AwardStatus إلى PaymentExpired وPaymentExpiredAtUtc وAwardStatusChangedAtUtc وUpdatedAtUtc، ويزيد ConcurrencyVersion.
5. ينسق مع مالك Load تحديث Loads.Status إلى PaymentExpired وفق DEC-BE-001 §6.4. لا تتحول PublishingCycle.Status إلى PaymentExpired؛ تظل دورة النشر السابقة في حالتها النهائية Awarded وفق DB-PH03-004، ولا يعاد فتحها أو تعديل تاريخها.
6. أي خصم متأخر يعالجه Finance بإرجاعه إلى رصيد OwnerAccountId دون إعادة فتح الترسية.
7. لا تنقل عروض الدورة القديمة إلى دورة إعادة النشر.

التكامل العابر للموديولات لا ينفذ بكتابة مباشرة إلى جداول Finance أو Load؛ يستخدم العقود/الأحداث المعتمدة، وتحدد حدود Saga والـOutbox في PH05 ومراجعة التكامل.

## 10. Reversed وحدود LoadReversalRequests

- لا يسمح بإلغاء أحادي مباشر بعد Awarded.
- يظل طلب التراجع كياناً مستقلاً LoadReversalRequests وفق DEC-BE-001 §5.24 وBR-114–BR-120، وسيصمم في DB-PH04-002.
- عند اعتماد SuperAdmin النهائي للإلغاء، يحدث سجل LoadAwards إلى Reversed مع ReversedAtUtc وReversalRequestId.
- يظل AwardedAtUtc ثابتاً ولا يعاد كتابته.
- بعد اعتماد DB-PH04-002، يظل ReversalRequestId UUID مرجعاً منطقياً إلى طلب التراجع المعتمد نهائياً؛ العلاقة الفيزيائية الوحيدة هي LoadReversalRequests.LoadAwardId إلى LoadAwards.LoadAwardId بـON DELETE RESTRICT. لا ينشأ FK عكسي من ReversalRequestId، ويملأ هذا الحقل عند اعتماد SuperAdmin النهائي فقط.
- موافقة الطرف المقابل وحدها لا تحول LoadAwards إلى Reversed؛ فهي تنقل طلب التراجع إلى مراجعة SuperAdmin وفق §5.24.
- رفض الطرف المقابل أو SuperAdmin لا يغير AwardStatus من Awarded.

## 11. العلاقات والكاردينالية

| الطرف الأول | الطرف الثاني | الكاردينالية | نوع العلاقة | FK فيزيائي؟ |
|---|---|---|---|---|
| Load | LoadAwards | 1:N تاريخياً | مرجع منطقي عابر للموديولات | لا |
| PublishingCycle | LoadAwards | 1:0..1 | مرجع منطقي عابر للموديولات | لا |
| Bids | LoadAwards | 1:0..1 | داخل OffersAgreements | نعم؛ WinningBidId مع ON DELETE RESTRICT |
| UserManagement Account | LoadAwards | 1:N | مرجع منطقي | لا |
| TransportResources Truck | LoadAwards | 1:N اختياري | مرجع منطقي | لا |
| ActorUser | LoadAwards | 1:N | مرجع منطقي | لا |
| LoadAwards | LoadReversalRequests | 1:N تاريخياً، مع طلب نشط واحد كحد أقصى | FK داخلي من LoadReversalRequests.LoadAwardId إلى LoadAwards.LoadAwardId؛ ReversalRequestId مرجع منطقي عكسي إلى الطلب المعتمد فقط | نعم لاتجاه الابن إلى الأب؛ لا FK عكسي |
| Finance Escrow | LoadAwards | ارتباط مالي وفق عقد PH05 | مرجع منطقي | لا |

ملاحظة: قيد UNIQUE(LoadId, PublishingCycleId) يجعل لكل دورة نشر سجلاً واحداً كحد أقصى، وقيد Awarded الجزئي يضمن عدم وجود ترسيتين فعالتين على LoadId نفسه.

## 12. التزامن والمعاملة الذرية

تتم الترسية الموحدة لمساري OpenBidding وFixedPriceInstantBook داخل معاملة PostgreSQL واحدة ضمن حدود الموديولات المالكة للبيانات المحلية:
1. قفل/التحقق من PublishingCycle وLoad وفق بروتوكول PH03/PH04 وترتيب أقفال حتمي.
2. التحقق من أن الدورة صالحة للترسية ولم تنته أو تعلق أو تغلق.
3. في OpenBidding: التحقق من العرض الفائز وحالته وExpectedBidVersion ومطابقة SelectedTruckId المحفوظ.
4. في FixedPriceInstantBook: التحقق من نتيجة الحجز الذري وIdempotency وفق DB-PH03-003.
5. إنشاء LoadAwards بحالة Awarded وبالموعد النهائي الثابت.
6. تحديث Load إلى Awarded وتحديث PublishingCycle إلى الحالة النهائية المعتمدة في DB-PH03-004.
7. تثبيت Outbox/Audit/Idempotency result داخل حدود المعاملة حيث يملكها نفس سياق المعاملة/الموديول وفق العقود المشتركة.
8. Commit؛ وأي فشل محلي قبل Commit يؤدي إلى Rollback.

لا تستدعي المعاملة Finance أو SMS/Push أو أي شبكة خارجية أثناء حمل الأقفال. تنسيق PH05 والاتصالات يتم خارج معاملة PH04 وفق Saga/Outbox وIdempotency. لا يحدث تحديث جماعي لكل Bids عند الترسية.

ConcurrencyVersion يبدأ من 1 ويزيد عند كل تحديث ناجح. يستخدم EF Core IsConcurrencyToken() مع آلية صريحة وموحدة لزيادة القيمة؛ الخاصية وحدها لا تزيد العداد تلقائياً.

## 13. سيناريوهات القبول بصيغة الأدوار

### 13.1 بصفتي شاحناً (Shipper)
- عند قبولي عرض OpenBidding أو إتمام FixedPriceInstantBook، تنشأ ترسية واحدة تاريخية في LoadAwards تحفظ السعر والعملة والفائز ومهلة الضمان.
- ترفض أي ترسية ثانية مكررة للحمولة ما دامت الترسية الأولى Awarded.
- لا يمكن إنشاء ترسية ثانية داخل PublishingCycle نفسه حتى لو حاول مساران متزامنان أو تغيرت حالة الترسية لاحقاً.
- عند انتهاء مهلة الضمان دون Ledger Commit تتحول الترسية إلى PaymentExpired ولا تعاد تلقائياً إلى السوق.

### 13.2 بصفتي سائقاً مستقلاً (IndependentDriver)
- عند تقديم عرض OpenBidding أو حجز فوري ولدي أكثر من شاحنة مؤهلة، أحفظ SelectedTruckId للمركبة التي اخترتها.
- إذا كانت لي مركبة مؤهلة واحدة، يثبت Backend معرفها تلقائياً.
- عند ترسية عرضي، تنسخ المركبة المختارة من Bids إلى LoadAwards دون إعادة اختيار.
- لا يبدأ Assignment قبل تأكيد 100% Escrow Hold وLedger Commit.

### 13.3 بصفتي شريك نقل (TransportPartner)
- عند تقديم عرض أو حجز فوري، لا أرسل SelectedTruckId؛ يبقى NULL لأن اختيار المركبة من مسؤولية PH06.
- لا يفسر NULL على أنه غياب بيانات غير صالح لمسار TransportPartner.

### 13.4 بصفتي مشرفاً أعلى (SuperAdmin)
- عند اعتمادي النهائي لطلب تراجع مستوفٍ للشروط، تتحول LoadAwards.AwardStatus إلى Reversed مع ReversedAtUtc وReversalRequestId.
- لا يتغير AwardedAtUtc التاريخي.
- لا تؤدي موافقة الطرف المقابل وحدها إلى Reversed؛ يلزم القرار النهائي المخول.

### 13.5 اختبارات تكامل وتزامن
- طلبان متزامنان لترسية الحمولة نفسها: يسمح بسجل Awarded واحد فقط.
- محاولتا ترسية داخل PublishingCycleId نفسه: يمنع قيد UNIQUE الثانية.
- محاولة ترسية جديدة في دورة مختلفة بعد PaymentExpired: يسمح بها إذا اجتازت شروط إعادة النشر والترسية.
- محاولة حذف Bid فائز: يمنعها FK بـ ON DELETE RESTRICT.
- فشل أي خطوة محلية قبل Commit: Rollback لكل تغييرات PH04 المحلية.
- وصول إشعار Finance متأخراً أو مكرراً: لا يغير الحالة دون تحقق موثوق من Ledger Commit ومطابقة Idempotency.
- تعديل AwardedAtUtc: ممنوع بعد الإنشاء.
- تحديث متزامن للحالة: يحسم بواسطة ConcurrencyVersion والقفل المناسب.

## 14. قرارات التصميم المستبعدة

لا ينشأ ضمن LoadAwards:
- Agreement مستقل أو توقيع إلكتروني في v1.
- PendingEscrow ضمن AwardStatus.
- جدول محاولات FixedPriceInstantBook مستقل.
- جداول Wallet أو Ledger أو Escrow أو Finance snapshots.
- حقول EscrowSettingsSnapshot JSONB أو نسخ رصيد.
- FK إلى Load أو PublishingCycle أو UserManagement أو TransportResources أو LoadReversalRequests في هذا القرار.
- إعادة استخدام سجل LoadAward تاريخي عند إعادة النشر.
- تحديث جماعي لجميع Bids لإغلاق المنافسة.

## 15. نقاط تكامل مؤجلة وملاحظات صريحة

1. **قيد UNIQUE داخل الدورة:** تم حسمه واعتماده: UNIQUE (LoadId, PublishingCycleId) يمنع أكثر من ترسية واحدة للحمولة داخل PublishingCycle نفسها. يسمح بسجل جديد في دورة نشر لاحقة، مع بقاء السجلات التاريخية.
2. **قيد الترسية الفعالة:** UX_LoadAwards_OneAwardedPerLoad يمنع أكثر من Awarded واحدة للحمولة عبر جميع دورات النشر.
3. **ReversalRequestId:** حسم DB-PH04-002 العلاقة: FK داخلي من LoadReversalRequests.LoadAwardId إلى LoadAwards.LoadAwardId بـON DELETE RESTRICT؛ يظل ReversalRequestId في LoadAwards مرجعاً منطقياً إلى الطلب المعتمد نهائياً، دون FK عكسي أو تغيير مادي في أعمدة LoadAwards.
4. **Finance:** يحدد PH05 عقد EscrowSettingsSnapshot وLedger Commit والاستعلام الموثوق عن النتيجة والعكس المالي المتأخر؛ لا تضخم LoadAwards.
5. **مصفوفة حالات PublishingCycle:** تستخدم الحالة النهائية المعتمدة في DB-PH03-004 عند Awarded، ولا يعاد فتح الدورة القديمة بعد PaymentExpired.
6. **No DDL / No Migrations / No Schemas:** تؤجل جميعها إلى ما بعد PH09 والمراجعة التكاملية الشاملة.

## 16. المراجع

- DEC-BE-001 §5.15 — Unified Awarding والالتزامات التشغيلية.
- DEC-BE-001 §5.16 و§6.1–§6.5 — ضمان 100% Escrow وPaymentExpired.
- DEC-BE-001 §5.24 وBR-114–BR-120 — طلب التراجع بعد Awarded.
- DEC-BE-001 BR-123 وBR-125 — إعداد مهلة الضمان وPaymentTimeout.
- DEC-BE-001 BR-150 وBR-151 — حدود اختيار الشاحنة بين TransportPartner وIndependentDriver.
- DB-ARCH-001 — ملكية الموديولات ومنع Cross-Module Foreign Keys.
- DB-PH03-001 — Bids وSelectedTruckId.
- DB-PH03-003 — FixedPriceInstantBook وIdempotency.
- DB-PH03-004 — PublishingCycle.Status وإغلاق السوق.

---
