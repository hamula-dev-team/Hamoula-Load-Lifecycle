# DB-PH05-001 — التصميم الفيزيائي لجدول EscrowOperations

> **تحديث مرجعي (`v1 Implementation Decision — 2026-12-22`):** تم اعتماد نموذج **الترسية المموّلة فورياً (`Instant-Funded Unified Awarding` — `ActiveEscrowFunded` / `EscrowFunded` بدون `PaymentTimeout` أو `PendingEscrow`)** كمرجع تنفيذي وحيد للإصدار `v1`. المرجع الفيزيائي المعتمد والفعلي للـ DDL وEF Core هو [`database-design/04-Finance-Escrow/02-EscrowOperations-and-SagaOutbox.md`](../../database-design/04-Finance-Escrow/02-EscrowOperations-and-SagaOutbox.md) و[`database-design/sql/04-init-finance.sql`](../../database-design/sql/04-init-finance.sql). يظل هذا المستند محفوظاً كمرجع تاريخي للتصميم المبدئي فقط.

- **المرحلة:** PH05 — إدارة حجز الضمان المالي والتحقق من اكتماله.
- **الكيان المنطقي:** EscrowOperation / Escrow hold.
- **اسم الجدول المقترح:** EscrowOperations.
- **المالك:** Hamoola.Finance.
- **الحالة:** APPROVED — التصميم الفيزيائي معتمد من مالك المنتج، مع اعتماد Wallet وLedger في DB-PH05-002 وDB-PH05-003، وبقاء Saga/Outbox التفصيلية في DB-PH05-004.
- **عدد الأعمدة:** 23 عموداً.
- **المنصة المستهدفة:** ASP.NET Core + EF Core + Npgsql + PostgreSQL.
- **المراجع الوظيفية:** DEC-BE-001، PH04، G1–G14، وF04-OPEN-04 (DECISION 10).
- **قيد معماري:** مستند تصميم فقط؛ لا DDL ولا EF Core Migrations ولا تقسيم PostgreSQL Schemas قبل اكتمال PH09 والمراجعة التكاملية النهائية PH01–PH09.

---

## 1. الغرض وحدود المسؤولية

يمثل EscrowOperations دورة حياة عملية حجز الضمان المالي المرتبطة بترسية واحدة في LoadAwards. يبدأ بعد تثبيت Awarded، ويتيح للمالك تأكيد حجز 100% من مبلغ النقل صراحةً، ويتابع نتيجة الحجز الفعلية عبر Finance Ledger، ثم يعالج انتهاء المهلة والتعويضات عند الحاجة.

الجدول مملوك لـHamoola.Finance؛ فلا ينشأ جدول ضمان موازٍ داخل Load domain أو OffersAgreements.

### 1.1 ما يملكه الجدول

- الحالة الحالية لعملية الضمان.
- مرجع الترسية والحساب المالك كمراجع منطقية.
- مرجع محفظة المالك داخل Finance.
- مبلغ الضمان والعملة والموعد النهائي المثبتة وقت الإنشاء.
- نسخة إعدادات Finance المستخدمة في العملية.
- إثبات الحجز الفعلي عبر HoldLedgerCommitId وHeldAtUtc.
- إثبات انتهاء المهلة.
- مرجع Saga التعويض وطلب التعويض ونتيجة العكس المالي.
- إصدار التزامن وآخر رمز فشل مختصر.

### 1.2 ما لا يملكه الجدول

- بيانات LoadAwards أو Loads أو PublishingCycle؛ تظل مملوكة لموديولاتها.
- الحسابات والمستخدمون وبيانات السجل التجاري؛ تظل لدى UserManagement/Identity.
- المحفظة نفسها أو أرصدتها؛ يملكها Finance Wallet.
- القيود المالية التفصيلية؛ يملكها Finance Ledger.
- عدادات إعادة المحاولة وسجل محاولات Saga ورسائل Outbox؛ تملكها مكونات Saga/Outbox.
- الإفراج النهائي عن الضمان أو التسوية؛ يرحلان إلى PH08.
- سجلات التدقيق المشتركة؛ يعاد استخدام AdminAuditLog/BusinessAuditLog المعتمد ولا ينشأ سجل موازٍ.

### 1.3 مبدأ مصدر الحقيقة

- ConfirmedAtUtc يثبت موافقة المستخدم الصريحة فقط، ولا يثبت انتقال الأموال.
- HoldLedgerCommitId مع قيد Ledger ناجح ونهائي هو إثبات الحجز الفعلي.
- CompensationLedgerCommitId مع قيد Ledger ناجح ونهائي هو إثبات العكس المالي.
- وقت التنفيذ المالي المرجعي يؤخذ من Finance Ledger، لا من وقت وصول Callback أو رسالة Outbox.
- لا يسمح بوصول إشعار متأخر بإعادة فتح LoadAward انتهت إلى PaymentExpired.

---

## 2. الأعمدة المعتمدة — 23 عموداً

| # | العمود | PostgreSQL Type | Nullability | الغرض والقواعد |
|---:|---|---|---|---|
| 1 | EscrowOperationId | uuid | NOT NULL | PK؛ معرف مستقل لعملية الضمان |
| 2 | LoadAwardId | uuid | NOT NULL | مرجع منطقي فريد إلى LoadAwards.LoadAwardId؛ لا Cross-Module FK |
| 3 | OwnerAccountId | uuid | NOT NULL | مرجع منطقي إلى حساب مالك الحمولة |
| 4 | OwnerWalletId | uuid | NOT NULL | FK داخلي معتمد إلى Wallets.WalletId؛ المحفظة مهيأة قبل إنشاء العملية |
| 5 | ConfirmedByActorUserId | uuid | NULL | مرجع منطقي إلى المستخدم الذي أكد الحجز صراحةً |
| 6 | ConfirmedAtUtc | timestamptz | NULL | وقت التأكيد الصريح UTC |
| 7 | HoldAmount | numeric(20,4) | NOT NULL | مبلغ الضمان الكامل المثبت عند إنشاء العملية؛ أكبر من صفر |
| 8 | CurrencyCode | text | NOT NULL | رمز العملة المثبت وقت الإنشاء |
| 9 | DeadlineAtUtc | timestamptz | NOT NULL | الموعد النهائي الأصلي المأخوذ من الترسية؛ لا يعاد ضبطه |
| 10 | SettingsSnapshotVersion | integer | NOT NULL | إصدار إعدادات Finance المطبق |
| 11 | SettingsSnapshot | jsonb | NOT NULL | لقطة غير قابلة للتغيير للإعدادات والسياسات المالية ذات الصلة |
| 12 | EscrowStatus | text | NOT NULL | حالة عملية الضمان وفق المصفوفة السداسية/السباعية في §4 |
| 13 | HoldLedgerCommitId | uuid | NULL | مرجع داخلي إلى قيد Ledger الذي أثبت الحجز الفعلي |
| 14 | HeldAtUtc | timestamptz | NULL | وقت تنفيذ الحجز المالي كما يثبته Ledger |
| 15 | TimedOutAtUtc | timestamptz | NULL | وقت تثبيت انتهاء المهلة؛ قواعده الخاصة في §5.4 |
| 16 | CompensationLedgerCommitId | uuid | NULL | مرجع داخلي إلى قيد Ledger الذي أثبت العكس المالي |
| 17 | CompensatedAtUtc | timestamptz | NULL | وقت تنفيذ العكس المالي كما يثبته Ledger |
| 18 | CompensationSagaId | uuid | NULL | معرف Saga ثابت لمسار التعويض |
| 19 | CompensationRequestedAtUtc | timestamptz | NULL | وقت تسجيل طلب التعويض |
| 20 | CreatedAtUtc | timestamptz | NOT NULL | وقت الإنشاء UTC |
| 21 | UpdatedAtUtc | timestamptz | NOT NULL | وقت آخر تحديث ناجح UTC |
| 22 | ConcurrencyVersion | integer | NOT NULL | يبدأ من 1 ويزيد مرة واحدة لكل انتقال/تحديث ناجح |
| 23 | LastFailureCode | text | NULL | آخر رمز فشل مختصر ومصنف؛ لا يخزن Stack Trace أو بيانات حساسة |

### 2.1 قواعد عامة للقيم

1. جميع التوقيتات UTC وتخزن كـtimestamptz.
2. HoldAmount من نوع numeric(20,4)، ويجب أن يكون أكبر من صفر.
3. لا يقبل CurrencyCode نصاً فارغاً أو مسافات فقط؛ يطبع في Backend وفق عقد CurrencyCatalog.
4. SettingsSnapshotVersion أكبر من صفر، وSettingsSnapshot لقطة ثابتة لا تعدل بعد إنشاء العملية.
5. ConcurrencyVersion يبدأ من 1 ويزداد مرة واحدة مع كل انتقال ناجح.
6. لا يقبل العميل تحديد EscrowStatus أو معرفات Ledger أو أوقات الحجز/التعويض أو TimedOutAtUtc مباشرة.
7. لا تعدل LoadAwardId أو OwnerAccountId أو OwnerWalletId أو HoldAmount أو CurrencyCode أو DeadlineAtUtc أو SettingsSnapshot بعد الإنشاء.
8. LastFailureCode اختياري ومحدود إلى رمز تشخيصي؛ تفاصيل الفشل ومحاولاته تحفظ في Saga Attempt History.
9. لا يحذف سجل EscrowOperation حذفاً فعلياً ضمن التدفق التشغيلي العادي؛ يحافظ عليه للتدقيق والمرجعية المالية.

---

## 3. الملكية والعلاقات

### 3.1 ملكية Finance

EscrowOperations مملوك لـHamoola.Finance لأن العملية تمثل حجز أموال والتزاماً مالياً، وليست خاصية من خصائص الحمولة أو الترسية. OffersAgreements يثبت Awarded، ثم يتكامل مع Finance لإنشاء عملية الضمان. لا يملك OffersAgreements أرصدة أو Ledger أو حالة الحجز المالي.

### 3.2 العلاقات والمراجع

| الحقل | المرجع | طبيعة العلاقة | FK فيزيائي؟ |
|---|---|---|---|
| LoadAwardId | OffersAgreements.LoadAwards.LoadAwardId | عابر للموديولات | لا؛ Logical UUID مع UNIQUE |
| OwnerAccountId | UserManagement Account | عابر للموديولات | لا؛ Logical UUID |
| ConfirmedByActorUserId | Identity ActorUser | عابر للموديولات | لا؛ Logical UUID |
| OwnerWalletId | Wallets.WalletId | داخل Finance | نعم؛ FK فيزيائي معتمد وفق DB-PH05-002، ON DELETE RESTRICT |
| HoldLedgerCommitId | LedgerCommits.LedgerCommitId | داخل Finance | FK داخلي، ON DELETE RESTRICT؛ يجب أن يكون CommitType = EscrowHold |
| CompensationLedgerCommitId | LedgerCommits.LedgerCommitId | داخل Finance | FK داخلي، ON DELETE RESTRICT؛ يجب أن يكون CommitType = EscrowCompensation |
| CompensationSagaId | CompensationSagas.CompensationSagaId | داخل Finance | نعم؛ FK فيزيائي داخلي، ON DELETE RESTRICT؛ معرف ثابت |

تثبت علاقتا Ledger الداخليتان: HoldLedgerCommitId → LedgerCommits.LedgerCommitId وCompensationLedgerCommitId → LedgerCommits.LedgerCommitId، وكلتاهما ON DELETE RESTRICT. يظل CommitType مطابقاً للمرجع (EscrowHold أو EscrowCompensation) وفق تحقق Finance؛ FK لا يفرض نوع القيد. لا تنشأ Cross-Module FKs ولا Cross-Schema FKs، ولا تُسمى Schemas قبل PH09.

### 3.3 الكاردينالية والحذف

- لكل LoadAward عملية Escrow واحدة كحد أقصى: UNIQUE(LoadAwardId).
- كل عملية Escrow ترتبط بمحفظة Finance واحدة محددة عند الإنشاء عبر FK الفيزيائي EscrowOperations.OwnerWalletId → Wallets.WalletId مع ON DELETE RESTRICT.
- يجوز أن ترتبط عملية الضمان بقيد حجز واحد فقط، وبقيد تعويض واحد فقط.
- لا تحذف Wallet المشار إليها في عملية ضمان؛ FK الداخلي OwnerWalletId يستخدم ON DELETE RESTRICT وفق DB-PH05-002. وتستخدم مراجع Ledger Commit الداخلية ON DELETE RESTRICT وفق DB-PH05-003 المعتمد.
- لا تستخدم Cascade Delete مع السجلات المالية.
- لا تنشأ علاقة FK عكسية من LoadAwards إلى EscrowOperations؛ يظل تكامل الحالة بعقد Finance موثوق ومراجع UUID.

---

## 4. مصفوفة الحالات والانتقالات

تعتمد PH05 سبع حالات في الإصدار الأول:

| EscrowStatus | المعنى | نوع الحالة |
|---|---|---|
| AwaitingConfirmation | تم إنشاء طلب الضمان وينتظر تأكيد المالك الصريح | انتظار |
| AwaitingFunds | أكد المالك، لكن الرصيد غير كافٍ؛ ينتظر تغذية المحفظة وإعادة التأكيد | انتظار |
| HoldProcessing | يجري التحقق الذري من الرصيد وتنفيذ الحجز | معالجة |
| Held | ثبت الحجز الفعلي بقيد Ledger ناجح | نجاح مرحلة الحجز |
| TimedOut | انتهت المهلة دون حجز صالح مثبت قبل الموعد النهائي | انتهاء مهلة |
| CompensationPending | يوجد حجز فعلي يجب عكسه، ولم يكتمل التعويض بعد | معالجة تعويض |
| Compensated | ثبت العكس المالي بقيد Ledger ناجح | نهائية |
| DispositionPending | اعتمد إنهاء الترسية وأحيل مصير الضمان إلى Finance | انتظار تنفيذ التصرف |
| DispositionProcessing | يجري تنفيذ التخصيصات والقيد المالي النهائي | معالجة مالية |
| Dispositioned | اكتمل التصرف المالي وثبت قيد EscrowDisposition في Ledger | نهائية مالية |

### 4.1 الانتقالات المسموحة

- AwaitingConfirmation → AwaitingFunds: تأكيد صريح مع عدم كفاية الرصيد.
- AwaitingConfirmation → HoldProcessing: تأكيد صريح وبدء تنفيذ الحجز.
- AwaitingConfirmation → TimedOut: انتهاء المهلة دون تأكيد.
- AwaitingFunds → HoldProcessing: تغذية المحفظة ثم إعادة تأكيد المالك صراحةً قبل الموعد.
- AwaitingFunds → TimedOut: انتهاء المهلة.
- HoldProcessing → Held: قيد الحجز ناجح ووقت تنفيذه ضمن المهلة.
- HoldProcessing → AwaitingFunds: نتيجة التحقق الذري تؤكد عدم كفاية الرصيد، دون حجز جزئي.
- HoldProcessing → TimedOut: ثبت انتهاء المهلة قبل تثبيت حجز صالح.
- TimedOut → CompensationPending: وصول إثبات Ledger Commit متأخر لحجز حدث بعد انتهاء المهلة أو لم يصل إشعاره إلا لاحقاً؛ لا تعاد الترسية.
- Held → CompensationPending: قررت Saga أن فشلاً لاحقاً يتطلب عكس الحجز الناجح وفق قواعد العمل المعتمدة.
- CompensationPending → Compensated: نجح Ledger Commit للعكس وتم التحقق منه.
- Held → DispositionPending: ثبت قرار SuperAdmin بإنهاء الترسية مع التسوية المالية وقبل Finance الإحالة.
- DispositionPending → DispositionProcessing: اجتازت التخصيصات Allocation Finalization Gate وبدأ التنفيذ.
- DispositionProcessing → Dispositioned: ثبت Ledger Commit من النوع EscrowDisposition واكتملت التخصيصات في المعاملة المالية المتسقة.

لا يسمح بالانتقال من TimedOut إلى Held، ولا من CompensationPending إلى Held، ولا من Compensated أو Dispositioned إلى أي حالة أخرى. لا توجد حالات Released أو Settled هنا؛ تعالج في PH08. ولا يخلط مسار التصرف مع مسار التعويض.

### 4.2 مسارا CompensationPending

يمكن أن تنشأ CompensationPending من مسارين مختلفين، ويجب ألا يخلط التصميم بينهما:

**المسار A — الحجز المتأخر G6:**
TimedOut → CompensationPending → Compensated

- TimedOutAtUtc NOT NULL ويحتفظ بوقت انتهاء المهلة.
- HoldLedgerCommitId وHeldAtUtc يصبحان NOT NULL بعد التحقق من Ledger.
- لا يعاد فتح LoadAward الذي أصبح PaymentExpired.
- لا يسمح باستخدام هذا الحجز لفتح بوابة Assignment أو استكمال الترسية المنتهية.
- ينشأ/يستكمل مسار Saga ثابت لعكس المبلغ.

**المسار B — فشل Saga بعد حجز ناجح:**
Held → CompensationPending → Compensated

- TimedOutAtUtc يظل NULL؛ لم تقع مهلة منتهية.
- يحتفظ السجل بـHoldLedgerCommitId وHeldAtUtc الأصليين.
- ينشأ/يستكمل مسار Saga للتعويض بناءً على سبب الفشل وقرار المجال.
- لا يعني أي فشل تقني عابر بعد Held وجوب التعويض تلقائياً؛ يحدد منسق Saga ما إذا كان الفشل يتطلب تعويضاً فعلياً وفق قواعد العملية.

### 4.3 مخطط الانتقالات

```mermaid
stateDiagram-v2
    [*] --> AwaitingConfirmation
    AwaitingConfirmation --> AwaitingFunds: تأكيد صريح ورصيد غير كاف
    AwaitingConfirmation --> HoldProcessing: تأكيد صريح
    AwaitingConfirmation --> TimedOut: انتهاء المهلة
    AwaitingFunds --> HoldProcessing: تغذية المحفظة وإعادة التأكيد
    AwaitingFunds --> TimedOut: انتهاء المهلة
    HoldProcessing --> Held: Ledger Commit صالح قبل الموعد
    HoldProcessing --> AwaitingFunds: رصيد غير كاف
    HoldProcessing --> TimedOut: انتهاء المهلة أولاً
    TimedOut --> CompensationPending: حجز متأخر مثبت في Ledger (G6)
    Held --> CompensationPending: فشل Saga يتطلب تعويضاً
    CompensationPending --> Compensated: Ledger Commit للعكس
    Held --> [*]
    Compensated --> [*]
```

---

## 5. قيود CHECK واتساق الأعمدة

القيود التالية مواصفات منطقية على مستوى قاعدة البيانات، وليست DDL.

### 5.1 حالة EscrowStatus

يسمح حصراً بالقيم:
AwaitingConfirmation, AwaitingFunds, HoldProcessing, Held, TimedOut, CompensationPending, Compensated, DispositionPending, DispositionProcessing, Dispositioned.

تخزن الحالة كنص text، ويستخدم EF Core HasConversion<string>()، مع CHECK يطابق هذه القيم.

### 5.2 مبلغ الضمان والإعدادات

- HoldAmount > 0.
- CurrencyCode غير NULL وغير فارغ بعد التطبيع.
- SettingsSnapshotVersion > 0.
- SettingsSnapshot NOT NULL.
- DeadlineAtUtc NOT NULL.
- ConcurrencyVersion >= 1.

### 5.3 زوج التأكيد

- ConfirmedByActorUserId وConfirmedAtUtc إما كلاهما NULL أو كلاهما NOT NULL.
- AwaitingConfirmation يتطلب الحقلين NULL.
- AwaitingFunds وHoldProcessing وHeld وCompensationPending وCompensated وDispositionPending وDispositionProcessing وDispositioned تتطلب الحقلين NOT NULL.
- TimedOut يسمح بكلا الاحتمالين: قد تنتهي المهلة قبل تأكيد المالك أو بعد تأكيده.
- إذا كان HoldLedgerCommitId NOT NULL فيجب أن يكون ConfirmedByActorUserId وConfirmedAtUtc NOT NULL.
- لا يعني وجود التأكيد أن الحجز المالي نجح.

### 5.4 قيد TimedOutAtUtc — التصحيح المعتمد

يجب تطبيق المصفوفة التالية حرفياً:

| EscrowStatus | TimedOutAtUtc |
|---|---|
| AwaitingConfirmation | NULL |
| AwaitingFunds | NULL |
| HoldProcessing | NULL |
| Held | NULL |
| TimedOut | NOT NULL |
| CompensationPending | NULL أو NOT NULL |
| Compensated | NULL أو NOT NULL |
| DispositionPending | NULL |
| DispositionProcessing | NULL |
| Dispositioned | NULL |

التفسير:
- CompensationPending القادمة من TimedOut تحتفظ بـTimedOutAtUtc NOT NULL.
- CompensationPending القادمة من Held لا تكون قد انتهت مهلتها، ولذلك TimedOutAtUtc NULL.
- Compensated تحتفظ بقيمة TimedOutAtUtc كما كانت في المسار الذي وصلت منه؛ فلا تفرض قيمة واحدة على المسارين.
- لا يسمح بتسجيل TimedOutAtUtc قبل الانتقال إلى TimedOut، ولا يمحى إذا كان موجوداً في مسار التعويض الناتج عن TimedOut.

### 5.5 زوج إثبات الحجز

- HoldLedgerCommitId وHeldAtUtc إما كلاهما NULL أو كلاهما NOT NULL.
- Held يتطلب وجودهما.
- CompensationPending وCompensated وDispositionPending وDispositionProcessing وDispositioned تتطلب وجودهما.
- TimedOut يسمح بوجودهما معاً أو NULL معاً؛ وجودهما في TimedOut يعني أن Ledger أثبت الحجز المتأخر، ويجب أن ينتقل الصف إلى CompensationPending ضمن معالجة ذرية/متسقة.
- AwaitingConfirmation وAwaitingFunds وHoldProcessing لا تسمح بوجودهما.
- لا يقبل HoldLedgerCommitId دون تحقق Finance من قيد Ledger ناجح ونهائي.

### 5.6 زوج إثبات التعويض

- CompensationLedgerCommitId وCompensatedAtUtc إما كلاهما NULL أو كلاهما NOT NULL.
- CompensationPending يتطلب كليهما NULL.
- Compensated يتطلب كليهما NOT NULL.
- DispositionPending وDispositionProcessing وDispositioned تتطلب كليهما NULL؛ التصرف لا يستخدم إثبات التعويض.
- جميع الحالات الأخرى تتطلب كليهما NULL.
- CompensationSagaId وCompensationRequestedAtUtc كلاهما NULL قبل بدء التعويض، وكلاهما NOT NULL في CompensationPending وCompensated.
- لا يسمح بتغيير CompensationSagaId بعد إنشائه.
- لا يسمح بتسجيل Compensated قبل التحقق من Ledger Commit للعكس.

### 5.7 قواعد التوقيت والتدقيق

- CreatedAtUtc وUpdatedAtUtc NOT NULL.
- UpdatedAtUtc لا يقل عن CreatedAtUtc.
- TimedOutAtUtc وHeldAtUtc وCompensatedAtUtc تمثل أوقات أحداث مالية/تشغيلية مثبتة، ولا تستبدل بأوقات وصول الرسائل.
- تحديث الحالة وConcurrencyVersion وUpdatedAtUtc يتم في تغيير متسق؛ تزداد ConcurrencyVersion مرة واحدة لكل انتقال ناجح.

---

## 6. الفهارس

| اسم الفهرس | الأعمدة | Predicate / التفرد | الغرض |
|---|---|---|---|
| PK_EscrowOperations | EscrowOperationId | PK | المفتاح الأساسي |
| UX_EscrowOperations_LoadAwardId | LoadAwardId | UNIQUE | عملية ضمان واحدة لكل ترسية |
| IX_EscrowOperations_DeadlineAtUtc | DeadlineAtUtc, EscrowOperationId | الحالات الثلاث المحددة في §6.1 حصراً | عامل انتهاء المهلة |
| IX_EscrowOperations_CompensationPending | UpdatedAtUtc, EscrowOperationId | EscrowStatus = 'CompensationPending' | قائمة متابعة التعويض |
| UX_EscrowOperations_HoldLedgerCommitId | HoldLedgerCommitId | UNIQUE WHERE NOT NULL | يمنع ربط قيد حجز واحد بأكثر من عملية |
| UX_EscrowOperations_CompensationLedgerCommitId | CompensationLedgerCommitId | UNIQUE WHERE NOT NULL | يمنع إعادة استخدام قيد تعويض |
| UX_EscrowOperations_CompensationSagaId | CompensationSagaId | UNIQUE WHERE NOT NULL | Saga واحدة ثابتة لكل عملية |
| IX_EscrowOperations_OwnerWalletHistory | OwnerWalletId, CreatedAtUtc DESC | دون شرط | سجل عمليات المحفظة |

### 6.1 Predicate الحصري لفهرس Deadline

يكون شرط IX_EscrowOperations_DeadlineAtUtc حصرياً:

EscrowStatus IN ('AwaitingConfirmation', 'AwaitingFunds', 'HoldProcessing')

ولا يشمل Held أو TimedOut أو CompensationPending أو Compensated.

عامل انتهاء المهلة:
1. يختار فقط الصفوف ضمن Predicate الفهرس والتي أصبح DeadlineAtUtc لها مستحقاً وفق وقت قاعدة البيانات.
2. يستخدم FOR UPDATE SKIP LOCKED لتوزيع الصفوف على العمال ومنع انتظار العامل لصف أخذه عامل آخر.
3. يستخدم clock_timestamp() لقراءة الوقت الفعلي وقت التنفيذ، لا وقت بداية المعاملة.
4. يثبت TimedOutAtUtc وUpdatedAtUtc بتوقيت موحد للانتقال، ويحدث EscrowStatus وConcurrencyVersion.
5. ينفذ في معاملة قصيرة، ولا يستدعي Ledger أو أي خدمة خارجية أثناء الاحتفاظ بالقفل.
6. تتم معالجة نتيجة Ledger المتأخرة لاحقاً عبر G6 ومسار CompensationPending، لا عبر إعادة إدخال الصف إلى فهرس Deadline.

### 6.2 فهرس CompensationPending

الفهرس الجزئي IX_EscrowOperations_CompensationPending يخدم الاستعلام الإداري والتشغيلي عن كل عملية لم يكتمل تعويضها. لا يمثل وحده جدولة إعادة المحاولة؛ Saga/Outbox هي مصدر مواعيد المحاولات والرسائل المستحقة.

---

## 7. متابعة CompensationPending عبر Saga/Outbox

تبقى بيانات التنفيذ المتكررة خارج EscrowOperations.

### 7.1 ما يبقى في EscrowOperations

- CompensationSagaId: مرجع ثابت.
- CompensationRequestedAtUtc: وقت طلب التعويض.
- CompensationLedgerCommitId: مرجع العكس الناجح.
- CompensatedAtUtc: وقت العكس المالي الفعلي.
- EscrowStatus: الحالة الحالية.
- LastFailureCode: آخر رمز فشل مختصر.

### 7.2 ما يبقى خارج الجدول

| البيانات | المالك المقترح |
|---|---|
| RetryCount / عدادات المحاولات | Saga |
| LastAttemptAtUtc | Saga Attempt History |
| NextRetryAtUtc | Saga |
| سجل كل محاولة ونتيجتها | Saga Attempt History |
| Outbox delivery state وعدد التسليمات | Outbox |
| تفاصيل الخطأ الفني/المصرفي | سجل Saga/Integration المحمي |
| سياسة backoff وإعادة المحاولة | Saga worker policy |
| تصعيد FinanceAdmin | Saga workflow / Admin work queue |
| إسناد المراجعة الإدارية وملاحظاتها | Workflow إداري مملوك لـFinance |

لا تضاف RetryCount أو NextRetryAtUtc إلى EscrowOperations؛ لأنها بيانات تنفيذية كثيرة التغير وليست خصائص جوهرية لعملية الضمان.

### 7.3 مسار FinanceAdmin

1. تبقى العملية CompensationPending بعد فشل التعويض الآلي.
2. تظل CompensationSagaId ثابتة عبر جميع المحاولات.
3. يسجل Saga سبب الفشل والمحاولات ومواعيد إعادة المحاولة.
4. بعد بلوغ سياسة التصعيد، تظهر المهمة لـFinanceAdmin.
5. يستطيع FinanceAdmin مراجعة المرجع الثابت وسجل المحاولات، ثم إعادة تشغيل المعالجة أو تنفيذ الإجراء الإداري المسموح.
6. لا تتغير EscrowStatus إلى Compensated قبل نجاح Ledger Commit للعكس.
7. لا يكرر النظام خصم الحجز ولا ينشئ قيد عكس مكرراً عند إعادة تسليم Outbox.

---

## 8. OwnerWalletId — التوفر لحظة الإنشاء

OwnerWalletId NOT NULL عند إنشاء EscrowOperations.

لا يسمح بإنشاء عملية ضمان دون تحديد محفظة Finance صالحة للمالك والعملة المطلوبة. ويضمن ذلك عبر:
- تهيئة المحفظة مسبقاً عند تفعيل الحساب، أو
- استدعاء EnsureWalletProvisioned داخل Finance قبل إنشاء عملية الضمان.

التسلسل:
1. يستقبل Finance طلب إنشاء العملية بعد اكتمال Awarded.
2. يتحقق من وجود محفظة أساسية صالحة للمالك والعملة.
3. إذا لم توجد، ينفذ EnsureWalletProvisioned بطريقة Idempotent تمنع إنشاء محفظة أساسية مكررة.
4. بعد نجاح التهيئة فقط، ينشئ EscrowOperations مع OwnerWalletId NOT NULL.
5. OwnerWalletId هو FK داخلي معتمد إلى Wallets.WalletId وفق DB-PH05-002، مع ON DELETE RESTRICT.

اعتمد DB-PH05-002 جدول Wallets بملكية Finance، ومحفظة واحدة لكل OwnerAccountId/CurrencyCode طوال عمر الحساب في v1 عبر قيد فريد دائم.

---

## 9. إنشاء عملية الضمان ومصادر البيانات

تنشأ العملية بعد تثبيت Awarded في OffersAgreements، وبطلب موثوق من Finance.

| الحقل | المصدر | طريقة التعامل |
|---|---|---|
| LoadAwardId | LoadAwards | Logical UUID |
| OwnerAccountId | مالك الحمولة المثبت في الترسية | Logical UUID |
| HoldAmount | LoadAwards.ApprovedPrice | Snapshot غير قابل للتعديل |
| CurrencyCode | LoadAwards.CurrencyCode | Snapshot غير قابل للتعديل |
| DeadlineAtUtc | LoadAwards.DeadlineAtUtc | Snapshot غير قابل للتعديل |
| OwnerWalletId | Wallets.WalletId | Internal FK معتمد؛ ON DELETE RESTRICT |
| SettingsSnapshotVersion | Finance Settings | إصدار الإعدادات المطبق |
| SettingsSnapshot | Finance Settings | Snapshot ثابت |
| EscrowStatus | Finance | AwaitingConfirmation |

حواجز الإنشاء:
- UNIQUE(LoadAwardId) يمنع تكرار عملية الضمان للترسية.
- إنشاء العملية Idempotent.
- لا ينشأ سجل لAward غير مكتمل أو غير صالح.
- لا يسحب أي مبلغ عند إنشاء العملية أو عرضها.
- لا يتغير DeadlineAtUtc بسبب إعادة إرسال طلب الإنشاء أو تغذية المحفظة.
- لا يتغير HoldAmount أو CurrencyCode بسبب تعديل إعدادات لاحقة.
- لا ينشأ سجل محلي موازٍ داخل Load domain.

---

## 10. مسار تأكيد الضمان والحجز

### 10.1 تأكيد المالك

- تظهر للمالك قيمة الضمان والعملة والمهلة.
- يضغط المالك تأكيداً صريحاً.
- يسجل Finance ConfirmedByActorUserId وConfirmedAtUtc من سياق المصادقة الموثوق.
- ينتقل السجل إلى HoldProcessing، ثم ينفذ Finance التحقق الذري من الرصيد والحجز.
- لا يوجد سحب تلقائي صامت عند Awarded أو عند فتح الشاشة.

### 10.2 الرصيد غير الكافي

إذا كان الرصيد المتاح أقل من HoldAmount:
- لا ينفذ حجز جزئي.
- تنتقل الحالة إلى AwaitingFunds.
- تعرض الواجهة الرصيد المتاح والمبلغ المطلوب والمبلغ الناقص.
- يغذي المالك المحفظة ثم يؤكد استكمال الحجز صراحةً.
- يبقى DeadlineAtUtc الأصلي دون تمديد تلقائي.
- تستخدم إعادة التأكيد نفس EscrowOperationId وحاجز Idempotency المناسب.

### 10.3 نجاح الحجز

لا تنتقل الحالة إلى Held إلا بعد:
- نجاح قيد Ledger للحجز.
- تثبيت HoldLedgerCommitId.
- تثبيت HeldAtUtc من وقت التنفيذ المالي في Ledger.
- التحقق من صلاحية الموعد النهائي وحالة العملية وفق قواعد التزامن.
- زيادة ConcurrencyVersion مرة واحدة.

### 10.4 سباق الحجز وPaymentTimeout

قد يتنافس عامل انتهاء المهلة مع مسار الحجز. يجب أن يتسابق المساران على انتقال حالة ذري ومشروط، مع التحقق من وقت Ledger الفعلي:

- قبل تثبيت TimedOut/PaymentExpired، يجب على Finance حسم أي عملية حجز In-Flight والتحقق من الحالة المرجعية في Ledger؛ لا يجوز اعتبار نتيجة غير محسومة فشلاً دون Reconciliation.
- إذا كان Ledger Commit قد ثبت فعلياً عند وقت لا يتجاوز DeadlineAtUtc، فهو حجز تم في موعده حتى لو وصل Callback أو HTTP response بعد الموعد؛ يجب تثبيت Held وعدم إعلان PaymentExpired.
- إذا لم يوجد Ledger Commit صالح عند DeadlineAtUtc، وثبت PaymentTimeout أولاً، تصبح العملية TimedOut وتصبح الترسية PaymentExpired وفق BR-207.
- لا يعد الحجز متأخراً لمجرد تأخر إشعاره. ينطبق مسار G6 الآلي للتعويض عندما يثبت Ledger أن CommittedAtUtc بعد DeadlineAtUtc وبعد حاجز PaymentTimeout؛ عندها ينتقل TimedOut إلى CompensationPending ثم Compensated.
- إذا وصل Callback بعد TimedOut لكن أظهر Ledger وقت تنفيذ سابقاً أو مساوياً لـDeadlineAtUtc، فهذه حالة تعارض/خرق اتساق يجب تصعيدها إلى Finance reconciliation؛ لا يعاد فتح LoadAward من PaymentExpired، ولا ينفذ تعويض آلي قبل حسم المرجع المالي الصحيح.
- لا يعتمد وقت وصول Callback؛ يعتمد Finance Commit timestamp الفعلي ومعرف القيد وحالته.
- لا يفتح مسار G6 Assignment ولا يعيد الحمولة إلى السوق، ولا يعيد LoadAwards من PaymentExpired إلى Awarded.

---

## 11. F04-OPEN-04 — DECISION 10: انتهاء السجل التجاري بعد Awarded

**الحالة: CLOSED — DECISION 10 معتمد.**

انتهاء السجل التجاري بعد اكتمال Awarded لا يعلق الترسية القائمة ولا يمنع استكمال 100% Escrow Hold ضمن DeadlineAtUtc الأصلي. يقتصر أثر انتهاء السجل على العمليات التجارية المستقبلية حتى التجديد.

| توقيت انتهاء السجل | القرار |
|---|---|
| قبل Awarded | تطبق قواعد PH02-F04؛ لا يسمح بإكمال ترسية جديدة مخالفة لأهلية السجل |
| بعد Awarded وقبل تأكيد الضمان | يسمح باستكمال تأكيد الضمان للترسية القائمة |
| أثناء AwaitingFunds | يسمح بتغذية المحفظة وإكمال الضمان قبل DeadlineAtUtc |
| بعد Held | لا يلغى الحجز القائم بسبب انتهاء السجل وحده |
| نشر حمولة أو ترسية جديدة | تخضع للتحقق من صلاحية CommercialProfile وفق قواعد PH02-F04 |

لا يضيف هذا القرار حقلاً إلى EscrowOperations؛ صلاحية السجل التجاري تظل لدى الموديول المالك لها. ولا يعيد القرار فتح Awarded أو يمدد DeadlineAtUtc أو يغير PaymentExpired.

---

## 12. التزامن وIdempotency والأمان المالي

1. يستخدم ConcurrencyVersion كـoptimistic concurrency token.
2. كل انتقال ناجح يزيد ConcurrencyVersion مرة واحدة.
3. التحديثات الحساسة مشروطة بالحالة والإصدار المتوقع، ولا تسمح بكتابة فوق انتقال أحدث.
4. تستخدم عمليات الحجز والتعويض Idempotency عبر آلية Finance المشتركة.
5. لا يخزن مفتاح Idempotency الخام في EscrowOperations.
6. يستخدم HoldLedgerCommitId وCompensationLedgerCommitId كمرجعين فريدين جزئياً.
7. يستخدم CompensationSagaId ثابتاً لكل مسار تعويض.
8. لا تنفذ اتصالات خارجية أثناء الاحتفاظ بأقفال قاعدة البيانات.
9. لا يعلن نجاح الحجز أو التعويض قبل Ledger Commit نهائي.
10. لا يسمح بتكرار الخصم أو العكس بسبب إعادة تسليم الرسائل أو إعادة المحاولة.
11. لا تستخدم عملية تعويض لإعادة فتح الترسية أو إنشاء حالة Held بعد TimedOut.

---

## 13. التوافق مع EF Core + Npgsql

هذه قواعد Mapping وتوافق ORM وليست DDL أو Migration.

### 13.1 أنواع CLR المقترحة

| PostgreSQL | CLR | ملاحظة |
|---|---|---|
| uuid | Guid | المفاتيح والمراجع |
| text | string | EscrowStatus مع HasConversion<string>() وCHECK |
| numeric(20,4) | decimal | HasPrecision(20,4) |
| timestamptz | DateTime أو DateTimeOffset | يفضل UTC؛ مع Npgsql يجب أن تكون DateTime المرسلة إلى timestamptz من Kind.Utc |
| integer | int | SettingsSnapshotVersion وConcurrencyVersion |
| jsonb | JsonDocument أو JSON-mapped type | SettingsSnapshot غير قابلة للتغيير بعد الإنشاء |

### 13.2 Mapping المطلوب

- EscrowStatus enum في C# يحول إلى string باستخدام HasConversion<string>()، مع CHECK على القيم السبع.
- HoldAmount يستخدم HasPrecision(20,4).
- حقول UTC تستخدم DateTime مضبوطاً على UTC أو DateTimeOffset بإزاحة صفر؛ لا تخلط Local/Unspecified مع timestamptz.
- SettingsSnapshot يربط كـjsonb باستخدام النوع الملائم لإصدار EF Core/Npgsql المعتمد.
- ConcurrencyVersion يستخدم IsConcurrencyToken()، ويزيده التطبيق صراحةً مرة واحدة لكل تحديث ناجح؛ لا يعتمد على Trigger غير موثق.
- الفهارس الجزئية تستخدم HasFilter().
- أسماء الفهارس تثبت عبر HasDatabaseName().
- OwnerWalletId يربط فعلياً بـWallets.WalletId داخل Finance وفق DB-PH05-002؛ مراجع Ledger Commit الداخلية معتمدة وفق DB-PH05-003. لا تنشأ Cross-Module FKs.

### 13.3 مثال Mapping توضيحي غير تنفيذي

```csharp
builder.Property(x => x.EscrowStatus)
    .HasConversion<string>()
    .IsRequired();

builder.Property(x => x.HoldAmount)
    .HasPrecision(20, 4)
    .IsRequired();

builder.Property(x => x.SettingsSnapshot)
    .HasColumnType("jsonb")
    .IsRequired();

builder.Property(x => x.ConcurrencyVersion)
    .IsConcurrencyToken()
    .IsRequired();

builder.HasIndex(x => new { x.LoadAwardId })
    .IsUnique()
    .HasDatabaseName("UX_EscrowOperations_LoadAwardId");

builder.HasIndex(x => new { x.DeadlineAtUtc, x.EscrowOperationId })
    .HasDatabaseName("IX_EscrowOperations_DeadlineAtUtc")
    .HasFilter("\"EscrowStatus\" IN ('AwaitingConfirmation', 'AwaitingFunds', 'HoldProcessing')");

builder.HasIndex(x => new { x.UpdatedAtUtc, x.EscrowOperationId })
    .HasDatabaseName("IX_EscrowOperations_CompensationPending")
    .HasFilter("\"EscrowStatus\" = 'CompensationPending'");
```

المثال يوضح توافق EF Core/Npgsql فقط. لا ينشئ DDL أو Migration، ولا يحدد Schema. يجب مطابقة تفاصيل JSON mapping مع إصدار Npgsql/EF Core الذي سيعتمد عند التنفيذ.

---

## 14. سيناريوهات القبول — AC-01 إلى AC-06

### AC-01 — تأكيد الضمان دون سحب صامت

**بصفتي مالك حمولة (Shipper أو TransportPartner في Outbound)،** أريد عند الترسية أن أرى طلب تأكيد الضمان ومبلغه وموعده النهائي، حتى أقرر صراحةً تأكيد الحجز.

معايير القبول:
- تنشأ العملية بحالة AwaitingConfirmation.
- لا يحدث خصم عند Awarded أو إنشاء السجل أو عرض الشاشة.
- لا يبدأ الحجز إلا بعد إجراء تأكيد صريح موثق.
- يسجل ConfirmedByActorUserId وConfirmedAtUtc من سياق المصادقة الموثوق.
- لا تعرض الواجهة أن الضمان اكتمل قبل نجاح Ledger Commit.

### AC-02 — عدم كفاية الرصيد

**بصفتي مالك حمولة،** أريد معرفة المبلغ الناقص عندما لا يكفي رصيدي لتغطية الضمان، حتى أغذي المحفظة وأكمل التأكيد قبل انتهاء المهلة.

معايير القبول:
- تنتقل العملية إلى AwaitingFunds.
- تعرض الواجهة HoldAmount والرصيد المتاح والمبلغ الناقص والعملة.
- لا ينفذ حجز جزئي.
- بعد تغذية المحفظة يلزم تأكيد صريح جديد.
- يبقى DeadlineAtUtc الأصلي دون تمديد.
- تمنع Idempotency تكرار الخصم.

### AC-03 — انتهاء السجل التجاري بعد Awarded

**بصفتي مالك حمولة انتهى سجله التجاري بعد Awarded،** أريد إتمام تأكيد الضمان للترسية القائمة دون إلغائها، بينما تمنع عمليات النشر أو الترسية الجديدة حتى أجدد السجل.

معايير القبول:
- يسمح باستكمال تأكيد الضمان للترسية القائمة.
- لا يوقف انتهاء السجل عملية AwaitingConfirmation أو AwaitingFunds الخاصة بترسية قائمة.
- لا تتغير DeadlineAtUtc.
- لا يسمح بعملية نشر أو ترسية جديدة إذا كانت قواعد PH02-F04 تمنع ذلك.
- لا يعاد فتح Awarded بعد PaymentExpired.

### AC-04 — الحجز المتأخر بعد TimedOut (G6)

**بصفتي Finance،** أريد معالجة إثبات حجز مالي وصل بعد تثبيت TimedOut، حتى أعكس المبلغ دون إعادة فتح الترسية المنتهية.

معايير القبول:
- يتحقق Finance من قيد Ledger الفعلي ووقت تنفيذه، لا وقت وصول Callback.
- يسجل HoldLedgerCommitId وHeldAtUtc بعد التحقق.
- ينتقل EscrowStatus إلى CompensationPending لا Held.
- يبقى TimedOutAtUtc NOT NULL في هذا المسار.
- لا تعاد LoadAwards من PaymentExpired إلى Awarded.
- لا يسمح بفتح Assignment اعتماداً على الحجز المتأخر.
- ينشأ مسار تعويض ثابت Idempotent.

### AC-05 — متابعة التعويض من FinanceAdmin

**بصفتي FinanceAdmin،** أريد متابعة عملية التعويض التي فشلت محاولاتها الآلية من خلال مرجع ثابت، حتى أعالج الفشل دون تكرار الخصم أو إعلان استرداد غير حقيقي.

معايير القبول:
- تظهر العملية في قائمة CompensationPending.
- يظهر CompensationSagaId الثابت وسجل المحاولات.
- تبقى RetryCount وNextRetryAtUtc وتفاصيل المحاولات في Saga/Outbox خارج EscrowOperations.
- لا يتكرر قيد الحجز أو العكس عند إعادة المحاولة.
- تبقى الحالة CompensationPending حتى نجاح Ledger Commit للعكس.
- لا يظهر نجاح الاسترداد قبل التحقق من القيد المالي.

### AC-06 — سباق انتهاء المهلة والحجز

**بصفتي Finance،** أريد أن تكون معالجة انتهاء المهلة والحجز متسقة عند تنفيذهما في الوقت نفسه، حتى لا يعتمد النظام حجزاً غير صالح أو يغفل أموالاً حجزت فعلياً.

معايير القبول:
- يتنافس مسار الحجز وعامل Deadline على انتقال ذري ومشروط.
- يستخدم عامل Deadline FOR UPDATE SKIP LOCKED وclock_timestamp().
- يقتصر فهرس Deadline على AwaitingConfirmation وAwaitingFunds وHoldProcessing.
- يعتمد القرار المالي على وقت Ledger الفعلي.
- يعالج أي حجز متأخر عبر G6.
- لا يحدث تكرار للخصم أو العكس بسبب إعادة تسليم الرسائل.

---

## 15. القرارات المعتمدة ونقاط التأجيل

| القرار | الحكم |
|---|---|
| ملكية EscrowOperations | Hamoola.Finance |
| عدد الأعمدة | 23 |
| LoadAwardId | Logical UUID + UNIQUE؛ لا Cross-Module FK |
| OwnerAccountId | Logical UUID |
| ConfirmedByActorUserId | Logical UUID |
| OwnerWalletId | NOT NULL عند الإنشاء؛ التهيئة المسبقة أو EnsureWalletProvisioned |
| حالات EscrowStatus | سبع حالات وفق §4 |
| G6 | TimedOut → CompensationPending → Compensated |
| Saga failure after Held | Held → CompensationPending → Compensated عند استحقاق التعويض |
| TimedOutAtUtc | NULL في الحالات الأربع المحددة؛ NOT NULL في TimedOut؛ اختياري في CompensationPending وCompensated |
| Compensation retries | Saga/Outbox خارج EscrowOperations |
| Deadline index | الحالات الثلاث فقط وفق §6.1 |
| Deadline worker | FOR UPDATE SKIP LOCKED وclock_timestamp() |
| Hold/Compensation proof | Ledger Commit ناجح ونهائي |
| F04-OPEN-04 | CLOSED — DECISION 10 |
| Released / Settled | مؤجل إلى PH08 |
| Wallet relation | FK داخلي معتمد إلى Wallets.WalletId وفق DB-PH05-002؛ ON DELETE RESTRICT |
| Ledger Commit relations | FK داخلي إلى LedgerCommits للحجز والتعويض؛ ON DELETE RESTRICT وفق DB-PH05-003 |
| DDL / Migrations / Schemas | ممنوعة حتى اكتمال PH09 والمراجعة التكاملية النهائية |

### 15.1 نقاط لاحقة لا تمنع اعتماد هذا الجدول

- التصميم الفيزيائي التفصيلي لـSaga/Outbox في DB-PH05-004.
- الإفراج النهائي والتسوية المالية في PH08.
- تفاصيل G9–G11 الخاصة بـPendingAdminReview وعدم صلاحية العرض الفائز بعد الضمان؛ يجب تصميمها وفق DEC-BE-001 وبالتنسيق بين OffersAgreements وFinance وUserManagement قبل تثبيت أي كيان جديد.
- تحرير الضمان والتسوية النهائية في PH08.
- أي قرار وظيفي إضافي لا يغير من ثوابت هذا الجدول إلا عبر مراجعة وتعديل معتمد.

---

## 16. حكم التصميم

**DB-PH05-001 — EscrowOperations: PHYSICAL DESIGN APPROVED (23 columns).**

يعتمد هذا التصميم ملكية Finance، مساري التعويض، تصحيح TimedOutAtUtc، OwnerWalletId الإلزامي، الفهارس الجزئية، تكامل EF Core/Npgsql، وسيناريوهات القبول AC-01 إلى AC-06.

هذا الاعتماد وثائقي/تصميمي فقط؛ لا يعني أن التنفيذ البرمجي أو DDL أو EF Core Migrations أو PostgreSQL Schemas قد بدأت أو أصبحت مسموحة. تظل هذه الخطوات محظورة حتى اكتمال PH09 والمراجعة التكاملية النهائية PH01–PH09.


---

## ملحق تكاملي — DB-PH05-005: حالات التصرف في الضمان

- أضيفت الحالات DispositionPending وDispositionProcessing وDispositioned إلى EscrowStatus دون إضافة أعمدة؛ يظل الجدول 23 عموداً.
- المسار المعتمد: Held → DispositionPending → DispositionProcessing → Dispositioned.
- لا يضاف DispositionLedgerCommitId إلى EscrowOperations؛ المرجع الوحيد هو EscrowDispositionOperations.LedgerCommitId إلى LedgerCommits.LedgerCommitId بعلاقة داخلية ON DELETE RESTRICT.
- لا يجوز تحويل Compensated إلى Dispositioned أو العكس. Finance يتحقق من CommitType=EscrowDisposition؛ المفتاح الأجنبي وحده لا يثبت نوع القيد.
- لا Cross-Module FKs ولا DDL/Migrations/Schemas في هذه المرحلة.


---

## ملحق معماري — DEC-FIN-001: عدم اشتراط حساب صرف خارجي للضمان

وفق `DEC-FIN-001`، يظل حجز الضمان المالي والاسترداد إلى المحفظة الداخلية مرتبطين بـ`OwnerAccountId` و`Wallets` فقط. لا يشترط وجود `UserPayoutAccounts` أو تفعيل مزود صرف خارجي لإنشاء `EscrowOperations` أو تنفيذ الحجز أو إعادة المبلغ إلى المحفظة الداخلية. حساب الصرف الخارجي مطلوب عند طلب السحب الخارجي فقط.

في حمولات الشاحن يكون `OwnerAccountId` للشاحن الأصلي، وفي `Outbound` يكون لحساب `TransportPartner` المنشئ. لا يكتسب `FleetDriver` أي ملكية أو صلاحية مالية من تنفيذه للمهمة.

المرجع: [DEC-FIN-001 — فصل المحفظة الداخلية عن وسائل الصرف الخارجية وحوكمة الأدوار والقنوات](DEC-FIN-001-فصل-المحفظة-عن-حسابات-الصرف-الخارجية.md).
