# DB-PH05-004 — التصميم الفيزيائي لجداول Saga وOutbox

- **المرحلة:** PH05 — إدارة الضمان المالي والتعويضات والتكامل الموثوق.
- **المالك:** Hamoola.Finance.
- **الحالة:** APPROVED — التصميم الفيزيائي المعتمد للجداول الثلاثة.
- **النطاق:** CompensationSagas (22 عموداً، 5 فهارس)، SagaExecutionAttempts (17 عموداً، 5 فهارس)، OutboxMessages (28 عموداً، 7 فهارس). الإجمالي 67 عموداً و17 فهرساً.
- **المنصة:** ASP.NET Core + EF Core + Npgsql + PostgreSQL.
- **قيد معماري:** وثيقة تصميم فقط؛ لا DDL ولا EF Core Migrations ولا PostgreSQL Schemas قبل اكتمال PH09 والمراجعة التكاملية النهائية PH01–PH09.

---

## 1. حدود المسؤولية والمبادئ

1. Finance وحده يملك عملية التعويض المالي وSaga ومحاولاتها ورسائل Outbox المرتبطة بعملياته.
2. لا تنشأ Saga إذا ثبت قبل الإنشاء عدم وجود حاجة مالية للتعويض. بعد ربط Saga بعملية Escrow في CompensationPending لا يجوز إسقاط الالتزام المالي أو إلغاؤه إدارياً.
3. تنتهي Saga إلى Completed فقط بعد إثبات Ledger Commit فعلي للتعويض، أو تبقى ManualReview حتى الحسم.
4. لا تنشأ حالة Cancelled في v1. AdminResolutionCode يقتصر على Retry.
5. Ledger هو مصدر الحقيقة للأثر المالي. لا تكرر Saga مبالغ الضمان أو EscrowStatus أو مرجع Ledger بوصفها حقائق مستقلة.
6. الرسائل At-Least-Once؛ MessageId ثابت وفريد، والمستهلك مسؤول عن Idempotency.
7. لا تنفذ اتصالات خارجية أثناء الاحتفاظ بأقفال Wallet. تكون المعاملات والأقفال قصيرة، وبترتيب حتمي عند تعدد المحافظ.
8. جميع التوقيتات timestamptz UTC، والقيم المحدودة تخزن text + CHECK + HasConversion<string>().

## 2. DB-PH05-004-A — CompensationSagas

### 2.1 الأعمدة (22)

| # | العمود | النوع | Nullability | الوصف |
|---:|---|---|---|---|
| 1 | CompensationSagaId | uuid | NOT NULL | PK ومعرف Saga الثابت |
| 2 | SagaStatus | text | NOT NULL | حالة Saga وفق §2.2 |
| 3 | AttemptCount | integer | NOT NULL | عدد المحاولات الملتقطة/المسجلة |
| 4 | MaxAttempts | integer | NOT NULL | الحد الأعلى المثبت وقت إنشاء Saga |
| 5 | NextRetryAtUtc | timestamptz | NULL | موعد الاستحقاق التالي |
| 6 | LastAttemptAtUtc | timestamptz | NULL | وقت آخر محاولة |
| 7 | LeaseToken | uuid | NULL | رمز ملكية العامل للمحاولة الحالية |
| 8 | LeaseAcquiredAtUtc | timestamptz | NULL | وقت اكتساب Lease |
| 9 | LeaseExpiresAtUtc | timestamptz | NULL | وقت انتهاء Lease |
| 10 | WorkerId | text | NULL | هوية العامل الحالي |
| 11 | CreatedAtUtc | timestamptz | NOT NULL | وقت الإنشاء |
| 12 | UpdatedAtUtc | timestamptz | NOT NULL | وقت آخر تحديث |
| 13 | CompletedAtUtc | timestamptz | NULL | وقت الإكمال المثبت |
| 14 | ManualReviewAtUtc | timestamptz | NULL | وقت التحويل للمراجعة اليدوية |
| 15 | EscalationReasonCode | text | NULL | سبب التصعيد المنظم |
| 16 | EscalatedByActorUserId | uuid | NULL | مرجع منطقي للمصعّد؛ NULL إذا كان آلياً |
| 17 | ReviewedAtUtc | timestamptz | NULL | وقت المراجعة الإدارية |
| 18 | ReviewedByActorUserId | uuid | NULL | مرجع منطقي للمراجع الإداري |
| 19 | AdminResolutionCode | text | NULL | القرار الإداري؛ Retry فقط |
| 20 | AdminResolutionNotes | text | NULL | ملاحظات القرار الإداري |
| 21 | AdminResolutionAtUtc | timestamptz | NULL | وقت القرار الإداري |
| 22 | ConcurrencyVersion | integer | NOT NULL | إصدار التزامن التفاؤلي |

### 2.2 الحالات والانتقالات

القيم الحصرية لـSagaStatus في v1:

- Queued: Saga أنشئت وتنتظر الالتقاط.
- Processing: عامل يمتلك Lease صالحة وينفذ المحاولة.
- RetryScheduled: فشلت محاولة قابلة لإعادة المحاولة وحدد موعد لاحق.
- Completed: اكتمل التعويض وثبت Ledger Commit الفعلي.
- ManualReview: أوقفت المعالجة الآلية وتحتاج حسم Finance.

لا توجد Cancelled. الانتقالات التشغيلية الأساسية: Queued → Processing؛ Processing → Completed عند إثبات Ledger؛ Processing → RetryScheduled عند فشل عابر مع بقاء المحاولات؛ Processing → ManualReview عند تجاوز الحد أو وجود تناقض مالي؛ RetryScheduled → Processing عند الاستحقاق؛ Processing ذات Lease منتهية يمكن استردادها بمحاولة LeaseRecovery؛ ManualReview → RetryScheduled فقط بقرار إداري Retry يرفع MaxAttempts قبل الجدولة؛ ManualReview → Completed لا يسمح به إلا بعد التحقق من Ledger Commit فعلي.

### 2.3 القيود المنطقية

- AttemptCount >= 0، وMaxAttempts >= 1، وAttemptCount <= MaxAttempts.
- UpdatedAtUtc >= CreatedAtUtc.
- ConcurrencyVersion >= 1.
- حقول Lease الأربعة (LeaseToken, LeaseAcquiredAtUtc, LeaseExpiresAtUtc, WorkerId) تكون جميعها NOT NULL في Processing وجميعها NULL خارج Processing.
- LeaseExpiresAtUtc > LeaseAcquiredAtUtc.
- Queued وRetryScheduled تتطلبان NextRetryAtUtc؛ Processing وCompleted وManualReview تتطلب NULL.
- Completed تتطلب CompletedAtUtc NOT NULL؛ الحالات الأخرى تتطلب NULL.
- ManualReview تتطلب ManualReviewAtUtc وEscalationReasonCode NOT NULL؛ الحالات الأخرى لا تحمل بيانات حالة المراجعة إلا وفق سجل القرار/التدقيق.
- EscalationReasonCode إن وجد لا يكون فارغاً بعد btrim.
- حقول المراجعة الإدارية متناسقة: ReviewedAtUtc وReviewedByActorUserId وAdminResolutionCode وAdminResolutionAtUtc لا تسجل بصورة جزئية؛ AdminResolutionNotes إن وجدت لا تكون فارغة بعد btrim.
- AdminResolutionCode يقبل Retry فقط. لا يوجد Cancel في القيد أو السيناريوهات.
- MaxAttempts لقطة ثابتة عند إنشاء Saga، ولا يرفع إلا في قرار Admin Retry موثق؛ لا يصفر AttemptCount.
- لا يجوز وضع Saga في Completed لمجرد قرار إداري أو نجاح إرسال Outbox؛ يلزم إثبات Ledger.

### 2.4 الفهارس (5)

| # | الاسم | الأعمدة | النوع/المرشح |
|---:|---|---|---|
| 1 | PK_CompensationSagas | CompensationSagaId | Primary Key |
| 2 | IX_CompensationSagas_Queued | NextRetryAtUtc, CreatedAtUtc | جزئي WHERE SagaStatus = 'Queued' |
| 3 | IX_CompensationSagas_Retry | NextRetryAtUtc, CreatedAtUtc | جزئي WHERE SagaStatus = 'RetryScheduled' |
| 4 | IX_CompensationSagas_ExpiredLease | LeaseExpiresAtUtc | جزئي WHERE SagaStatus = 'Processing' |
| 5 | IX_CompensationSagas_ManualReview | ManualReviewAtUtc | جزئي WHERE SagaStatus = 'ManualReview' |

### 2.5 العلاقات

- EscrowOperations.CompensationSagaId → CompensationSagas.CompensationSagaId: FK داخلي داخل Finance مع ON DELETE RESTRICT، مع الاحتفاظ بالفهرس الجزئي الفريد UX_EscrowOperations_CompensationSagaId على EscrowOperations.CompensationSagaId WHERE CompensationSagaId IS NOT NULL.
- CompensationSagas 1:N SagaExecutionAttempts، وFK داخلي ON DELETE RESTRICT.
- لا FK من CompensationSagas إلى LedgerCommits. مرجع إثبات التعويض يبقى EscrowOperations.CompensationLedgerCommitId → LedgerCommits.LedgerCommitId.
- لا Cross-Module FKs؛ EscrowOperationId/LoadAwardId ومراجع المستخدمين خارج Finance تظل UUID منطقية.

### 2.6 آلية الالتقاط والاسترداد

العامل يلتقط Queued أو RetryScheduled المستحقة، أو Processing ذات Lease منتهية، باستخدام معاملة قصيرة وFOR UPDATE SKIP LOCKED وclock_timestamp(). ينشئ LeaseToken جديداً ويثبت WorkerId وأوقات Lease، ويزيد AttemptCount ويسجل LastAttemptAtUtc، ثم يثبت المعاملة. التنفيذ الفعلي يتم خارج معاملة القفل. كل تحديث لاحق يشترط SagaStatus=Processing وLeaseToken الحالي وعدم انتهاء Lease وConcurrencyVersion المتوقع. عند تعطل العامل، تنتهي Lease ويعيد عامل آخر التقاطها مع تسجيل AttemptTrigger=LeaseRecovery. يمنع Idempotency في Ledger تكرار الأثر المالي.

## 3. DB-PH05-004-B — SagaExecutionAttempts

### 3.1 الأعمدة (17)

| # | العمود | النوع | Nullability | الوصف |
|---:|---|---|---|---|
| 1 | SagaExecutionAttemptId | uuid | NOT NULL | PK |
| 2 | CompensationSagaId | uuid | NOT NULL | FK إلى CompensationSagas، ON DELETE RESTRICT |
| 3 | AttemptNumber | integer | NOT NULL | رقم المحاولة ضمن Saga ويبدأ من 1 |
| 4 | LeaseToken | uuid | NOT NULL | رمز ملكية المحاولة وربطها بالـLease |
| 5 | WorkerId | text | NOT NULL | العامل الذي التقط المحاولة |
| 6 | AttemptTrigger | text | NOT NULL | سبب بدء المحاولة وفق القيم أدناه |
| 7 | StartedAtUtc | timestamptz | NOT NULL | وقت بدء التنفيذ |
| 8 | FinishedAtUtc | timestamptz | NOT NULL | وقت انتهاء المحاولة أو اكتشاف هجرها |
| 9 | AttemptOutcome | text | NOT NULL | نتيجة المحاولة وفق القيم أدناه |
| 10 | FailureCode | text | NULL | رمز خطأ منظم |
| 11 | FailureMessage | text | NULL | وصف مختصر للخطأ |
| 12 | IsTransientFailure | boolean | NOT NULL | هل الفشل قابل لإعادة المحاولة |
| 13 | RecoveryReference | uuid | NULL | مرجع تقني لمحاولة الاستعادة أو حدثها |
| 14 | CorrelationId | uuid | NULL | معرف التتبع |
| 15 | CreatedAtUtc | timestamptz | NOT NULL | وقت إدراج سجل المحاولة |
| 16 | ResultMetadata | jsonb | NULL | بيانات تشخيصية منظمة ومحدودة |
| 17 | SchemaVersion | integer | NOT NULL | إصدار بنية بيانات النتيجة |

### 3.2 القيم والقيود (11)

- AttemptTrigger ∈ Initial, AutomaticRetry, AdminRetry, LeaseRecovery.
- AttemptOutcome ∈ Succeeded, RetryableFailure, PermanentFailure, LeaseExpired, ReconciliationRequired.
- AttemptNumber >= 1.
- FinishedAtUtc >= StartedAtUtc وCreatedAtUtc >= FinishedAtUtc.
- كل نتيجة غير Succeeded تتطلب FailureCode NOT NULL.
- FailureCode وFailureMessage، إذا وجدا، لا يكونان فارغين بعد btrim.
- WorkerId غير فارغ بعد btrim.
- SchemaVersion >= 1.
- IsTransientFailure = TRUE فقط مع RetryableFailure، وFALSE مع بقية النتائج.
- Succeeded لا يقبل FailureCode أو FailureMessage ولا يقبل IsTransientFailure=TRUE.
- تسجل RecoveryReference وCorrelationId كمراجع تقنية اختيارية؛ لا تنشأ لهما علاقات FK عابرة للموديولات.

### 3.3 الفهارس (5)

| # | الاسم | الأعمدة | النوع |
|---:|---|---|---|
| 1 | PK_SagaExecutionAttempts | SagaExecutionAttemptId | Primary Key |
| 2 | UX_SagaExecutionAttempts_Saga_AttemptNumber | CompensationSagaId, AttemptNumber | Unique |
| 3 | UX_SagaExecutionAttempts_LeaseToken | LeaseToken | Unique |
| 4 | IX_SagaExecutionAttempts_Outcome_CreatedAtUtc | AttemptOutcome, CreatedAtUtc | Non-Unique |
| 5 | IX_SagaExecutionAttempts_Worker_CreatedAtUtc | WorkerId, CreatedAtUtc | Non-Unique |

### 3.4 Append-Only

السجل تاريخي Append-Only؛ لا تحديث ولا حذف بعد الإدراج. الحماية عبر صلاحيات قاعدة البيانات INSERT/SELECT فقط، مع EF Core SaveChangesInterceptor يمنع تعديل/حذف سجلات المحاولات من مسار التطبيق. لا يوجد ConcurrencyVersion في هذا الجدول. تسجل المحاولة بعد اكتمالها أو اكتشاف هجرها، مع المحافظة على LeaseToken وAttemptNumber الفريدين.

## 4. DB-PH05-004-C — OutboxMessages

### 4.1 الأعمدة (28)

| # | العمود | النوع | Nullability | الوصف |
|---:|---|---|---|---|
| 1 | OutboxMessageId | uuid | NOT NULL | PK |
| 2 | MessageId | uuid | NOT NULL | هوية ثابتة لمنع أثر التكرار |
| 3 | MessageType | text | NOT NULL | نوع الحدث المنشور |
| 4 | MessageVersion | integer | NOT NULL | إصدار عقد الرسالة |
| 5 | Payload | jsonb | NOT NULL | محتوى الرسالة |
| 6 | SchemaVersion | integer | NOT NULL | إصدار بنية Payload |
| 7 | Destination | text | NOT NULL | الوجهة المنطقية أو القناة الداخلية |
| 8 | PartitionKey | text | NULL | مفتاح ترتيب الرسائل المرتبطة |
| 9 | CorrelationId | uuid | NULL | سياق التتبع |
| 10 | CausationId | uuid | NULL | مرجع الحدث/الرسالة المتسببة |
| 11 | SourceOperationType | text | NOT NULL | نوع العملية المصدر |
| 12 | SourceOperationId | uuid | NOT NULL | معرف العملية المصدر |
| 13 | MessageStatus | text | NOT NULL | حالة النشر وفق §4.2 |
| 14 | AttemptCount | integer | NOT NULL | عدد محاولات النشر |
| 15 | MaxAttempts | integer | NOT NULL | الحد الأعلى للمحاولات |
| 16 | NextRetryAtUtc | timestamptz | NULL | موعد إعادة المحاولة |
| 17 | LastAttemptAtUtc | timestamptz | NULL | وقت آخر محاولة |
| 18 | PublishedAtUtc | timestamptz | NULL | وقت قبول الوجهة للرسالة |
| 19 | LeaseToken | uuid | NULL | رمز ملكية العامل |
| 20 | LeaseAcquiredAtUtc | timestamptz | NULL | وقت اكتساب Lease |
| 21 | LeaseExpiresAtUtc | timestamptz | NULL | وقت انتهاء Lease |
| 22 | WorkerId | text | NULL | هوية العامل الناشر |
| 23 | CreatedAtUtc | timestamptz | NOT NULL | وقت إنشاء الرسالة |
| 24 | UpdatedAtUtc | timestamptz | NOT NULL | آخر تحديث |
| 25 | ConcurrencyVersion | integer | NOT NULL | إصدار التزامن التفاؤلي |
| 26 | LastErrorCode | text | NULL | آخر رمز خطأ منظم |
| 27 | LastErrorMessage | text | NULL | وصف آخر فشل |
| 28 | DeadLetteredAtUtc | timestamptz | NULL | وقت الانتقال إلى DeadLetter |

### 4.2 الحالات

- Pending: رسالة أنشئت ذرياً مع معاملة المجال وتنتظر النشر.
- Publishing: عامل يملك Lease صالحة وينفذ محاولة الإرسال.
- RetryScheduled: فشل قابل لإعادة المحاولة مع NextRetryAtUtc.
- Published: قبلت الوجهة الرسالة وفق عقد الناقل المختار؛ لا يعني ذلك اكتمال الأثر التجاري لدى المستهلك.
- DeadLetter: استنفدت المحاولات أو تعذر النشر آلياً، وتنتظر الحسم الإداري.

### 4.3 القيود (24)

1. MessageType غير فارغ بعد btrim.
2. Destination غير فارغ بعد btrim.
3. SourceOperationType غير فارغ بعد btrim.
4. PartitionKey NULL أو غير فارغ بعد btrim.
5. MessageVersion >= 1.
6. SchemaVersion >= 1.
7. jsonb_typeof(Payload) = 'object'.
8. MessageStatus ضمن الحالات الخمس أعلاه.
9. AttemptCount >= 0.
10. MaxAttempts >= 1.
11. AttemptCount <= MaxAttempts.
12. حقول Lease الأربعة LeaseToken/LeaseAcquiredAtUtc/LeaseExpiresAtUtc/WorkerId كلها NOT NULL في Publishing وكلها NULL خارجها.
13. LeaseExpiresAtUtc > LeaseAcquiredAtUtc.
14. RetryScheduled يتطلب NextRetryAtUtc NOT NULL، وبقية الحالات تتطلب NULL.
15. AttemptCount=0 يتطلب LastAttemptAtUtc NULL؛ وAttemptCount>0 يتطلب LastAttemptAtUtc NOT NULL.
16. Published يتطلب PublishedAtUtc NOT NULL؛ وبقية الحالات تتطلب NULL.
17. DeadLetter يتطلب DeadLetteredAtUtc NOT NULL؛ وبقية الحالات تتطلب NULL.
18. LastErrorCode NULL أو غير فارغ بعد btrim.
19. LastErrorMessage NULL أو غير فارغ بعد btrim.
20. WorkerId NULL أو غير فارغ بعد btrim.
21. UpdatedAtUtc >= CreatedAtUtc.
22. PublishedAtUtc NULL أو >= CreatedAtUtc.
23. DeadLetteredAtUtc NULL أو >= CreatedAtUtc.
24. ConcurrencyVersion >= 1.

### 4.4 الفهارس (7)

| # | الاسم | الأعمدة | النوع/المرشح |
|---:|---|---|---|
| 1 | PK_OutboxMessages | OutboxMessageId | Primary Key |
| 2 | UX_OutboxMessages_MessageId | MessageId | Unique |
| 3 | IX_OutboxMessages_Pending | CreatedAtUtc, OutboxMessageId | جزئي WHERE MessageStatus = 'Pending' |
| 4 | IX_OutboxMessages_RetryScheduled | NextRetryAtUtc, CreatedAtUtc, OutboxMessageId | جزئي WHERE MessageStatus = 'RetryScheduled' |
| 5 | IX_OutboxMessages_ExpiredLease | LeaseExpiresAtUtc, OutboxMessageId | جزئي WHERE MessageStatus = 'Publishing' |
| 6 | IX_OutboxMessages_PublishedRetention | PublishedAtUtc, OutboxMessageId | جزئي WHERE MessageStatus = 'Published' |
| 7 | IX_OutboxMessages_DeadLetter | CreatedAtUtc, OutboxMessageId | جزئي WHERE MessageStatus = 'DeadLetter' |

### 4.5 النشر وإعادة المحاولة

- إنشاء رسالة Outbox يكون في المعاملة نفسها التي تثبت تغيير المجال ذي الصلة، حتى لا يحدث Dual Write بين قاعدة البيانات والناقل.
- يلتقط العامل Pending أو RetryScheduled المستحقة أو Publishing ذات Lease منتهية باستخدام FOR UPDATE SKIP LOCKED وclock_timestamp() ومعاملة قصيرة.
- يثبت Lease قبل الاتصال بالوجهة، ثم يجري الاتصال خارج معاملة القفل. عند انتهاء Lease يمكن لعامل آخر إعادة الالتقاط؛ لذلك التسليم At-Least-Once وليس Exactly-Once.
- MessageId ثابت عبر كل المحاولات وإعادة الجدولة، وعلى المستهلك فرض Idempotency بهذا المعرف.
- لا تنتقل الرسالة إلى Published إلا بعد تأكيد قبول الوجهة وفق عقد الناقل. نجاح الإرسال لا يثبت تنفيذ المستهلك للأثر التجاري.
- التحديثات تستخدم ConcurrencyVersion، ويشترط العامل ملكية LeaseToken الحالية وعدم انتهاء Lease.
- DeadLetter تبقى محفوظة حتى الحسم الإداري. يمكن لـFinanceAdmin إعادة جدولتها مع زيادة MaxAttempts (AttemptCount + AdditionalAttempts)، دون تصفير AttemptCount أو حذف سجل الرسالة، مع توثيق القرار في سجل التدقيق.

### 4.6 الاحتفاظ والأرشفة

- مدة الاحتفاظ التشغيلي للرسائل Published هي 30 يوماً بعد PublishedAtUtc.
- بعد انقضاء المدة، تؤرشف الرسائل على دفعات محدودة. يجب التحقق من اكتمال الأرشفة وسلامة MessageId والمحتوى والبيانات اللازمة لإعادة التشغيل قبل حذف الصف التشغيلي.
- لا تطبق سياسة الحذف هذه على DeadLetter؛ تبقى حتى الحسم الإداري.
- يجب أن تبقى Idempotency لدى المستهلك متاحة طوال الفترة التي يمكن فيها إعادة تشغيل رسالة من الأرشيف، منعاً لتكرار الأثر التجاري.

## 5. التنسيق بين Saga وLedger وEscrow وOutbox

1. عند تحقق الحاجة للتعويض، تنشأ CompensationSaga واحدة وتثبت CompensationSagaId في EscrowOperations مع انتقال EscrowStatus إلى CompensationPending وتسجيل CompensationRequestedAtUtc.
2. لا يكرر Saga مبلغ الضمان أو العملة أو EscrowStatus؛ يرجع إلى EscrowOperations وإلى Ledger لإثبات الأثر المالي.
3. كل محاولة تنفذ خارج معاملة القفل، وتسجل في SagaExecutionAttempts بسجل Append-Only.
4. عند نجاح التعويض، يجب أن يثبت LedgerCommit من نوع EscrowCompensation، وأن يحدث EscrowOperations إلى Compensated وتحدث Saga إلى Completed، وأن تنشأ رسالة Outbox الناتجة ضمن معاملة مالية متسقة/ذرية واحدة.
5. إذا تعذر إثبات حالة Ledger أو وجد تناقض بين Ledger والإسقاط التشغيلي، تنتقل Saga إلى ManualReview؛ لا تنفذ تعويضاً إضافياً أو إكمالاً إدارياً قبل المصالحة.
6. ManualReview → Completed محظور دون إثبات Ledger الفعلي. قرار الإدارة Retry وحده يعيد جدولة العمل ويرفع MaxAttempts وفق الضوابط.
7. لا تستخدم FK متعددة الأنواع من OutboxMessages إلى مصادر مختلفة؛ SourceOperationType + SourceOperationId مرجع منطقي لأنواع مصادر متعددة داخل Finance.
8. لا Cross-Module FKs ولا Cascade Delete على أي سجل مالي أو تشغيلي تاريخي.

## 6. قرارات التشغيل والقبول الحاسمة

- تعطل عامل Saga أثناء Processing: تنتهي Lease ويعاد التقاطها، ويسجل AttemptTrigger=LeaseRecovery.
- تكرار تنفيذ طلب التعويض: يحسم Ledger Idempotency عبر SourceOperationType + SourceOperationId + CommitType، مع مفتاح ثابت للعملية.
- تجاوز MaxAttempts أو وجود خطأ مالي متناقض: ManualReview، وليس Cancelled.
- Admin Retry: يرفع MaxAttempts قبل إعادة الجدولة، ولا يصفر AttemptCount؛ القرار مدقق.
- نجاح إرسال Outbox: لا يساوي اكتمال الأثر التجاري لدى المستهلك.
- قبول الوجهة: هو الشرط الذي يثبت Published وفق عقد الناقل.
- أرشفة Published: بعد 30 يوماً، مع التحقق قبل حذف النسخة التشغيلية؛ DeadLetter لا تحذف تلقائياً.
- لا اتصالات خارجية أثناء أقفال Wallet، ولا معاملة طويلة أثناء انتظار ناقل الرسائل.

## 7. حدود الإصدار الأول وما هو مؤجل

- لا محرك Saga عام متعدد الاستخدامات؛ يقتصر التنفيذ على تدفق التعويض المعتمد.
- لا حالة Cancelled ولا AdminResolutionCode=Cancel.
- لا إنهاء إداري لـCompleted دون Ledger proof.
- لا DDL ولا Migrations ولا Schemas قبل PH09 والمراجعة التكاملية PH01–PH09.
- لا يشمل هذا التصميم الإفراج النهائي أو التسوية المالية؛ ذلك ضمن PH08.

## 8. قائمة تحقق التصميم

- [x] CompensationSagas: 22 عموداً و5 فهارس.
- [x] SagaExecutionAttempts: 17 عموداً و5 فهارس، Append-Only.
- [x] OutboxMessages: 28 عموداً و7 فهارس.
- [x] إجمالي 67 عموداً و17 فهرساً.
- [x] الحالات الخمس لـSaga فقط، وإزالة Cancelled.
- [x] AdminResolutionCode=Retry فقط، وManualReview → Completed يتطلب Ledger proof.
- [x] FK داخلي EscrowOperations → CompensationSagas مع ON DELETE RESTRICT.
- [x] لا Cross-Module FKs.
- [x] لا DDL/Migrations/Schemas.
