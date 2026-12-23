# DB-PH04-002 — التصميم الفيزيائي لجدول LoadReversalRequests

> **تحديث مرجعي (`v1 Implementation Decision — 2026-12-22`):** تم اعتماد نموذج **الترسية المموّلة فورياً (`Instant-Funded Unified Awarding` — `ActiveEscrowFunded` / `EscrowFunded` بدون `PaymentTimeout` أو `PendingEscrow`)** كمرجع تنفيذي وحيد للإصدار `v1`. المرجع الفيزيائي المعتمد والفعلي للـ DDL وEF Core هو [`database-design/03-Marketplace-Awarding/03-LoadAwards-and-Reversals.md`](../../database-design/03-Marketplace-Awarding/03-LoadAwards-and-Reversals.md) و[`database-design/sql/03-init-marketplace.sql`](../../database-design/sql/03-init-marketplace.sql). يظل هذا المستند محفوظاً كمرجع تاريخي للتصميم المبدئي فقط.

- **المرحلة:** PH04 — الترسية الموحدة وتثبيت الالتزامات التشغيلية وإدارة التراجع.
- **الكيان المنطقي:** LoadReversalRequest.
- **اسم الجدول المقترح:** LoadReversalRequests.
- **المالك:** OffersAgreements.
- **الحالة:** APPROVED — التصميم معتمد من مالك المنتج، بما في ذلك المصفوفة السداسية والقرارات الهندسية الواردة هنا.
- **عدد الأعمدة:** 18 عموداً.
- **المنصة المستهدفة:** PostgreSQL مع ASP.NET Core وEF Core وNpgsql.
- **قيد معماري:** مستند تصميم فقط؛ لا DDL ولا EF Core Migrations ولا تقسيم PostgreSQL Schemas قبل اكتمال PH09 والمراجعة التكاملية الشاملة.

---

## 1. الغرض وحدود المسؤولية

يمثل LoadReversalRequests طلباً رسمياً مسبباً للتراجع عن ترسية نشطة بعد Awarded، وفق DEC-BE-001 §5.24 وBR-114–BR-120. يحفظ الطلب، والطرف الذي بدأه، ورد الطرف المقابل، والقرار النهائي الحصري لـSuperAdmin، مع إبقاء تاريخ الترسية في LoadAwards.

لا يؤدي إنشاء الطلب أو موافقة الطرف المقابل إلى إلغاء الترسية أو إيقاف التنفيذ تلقائياً. لا تتحول LoadAwards إلى Reversed إلا عند اعتماد SuperAdmin النهائي، وفي معاملة ذرية واحدة مع تحويل الطلب إلى Approved.

### 1.1 ما يملكه الجدول

- دورة حياة طلب التراجع وحالاته الست.
- هوية مقدم الطلب والطرف المقابل كمراجع منطقية.
- سبب الطلب، ورد الطرف المقابل، وسبب القرار النهائي.
- هوية منفذ الرد وهوية SuperAdmin الذي اتخذ القرار.
- التوقيتات اللازمة لإثبات تسلسل الطلب والرد والقرار والإغلاق.

### 1.2 ما لا يملكه الجدول

- سجل الترسية نفسه؛ يملكه LoadAwards.
- المحافظ والأرصدة وعمليات الحجز وLedger والعكس المالي؛ يملكها Finance في PH05.
- بيانات الحسابات والمستخدمين والأدوار؛ يملكها UserManagement/Identity.
- AdminAuditLog كسجل مشترك؛ لا ينشأ سجل تدقيق موازٍ داخل هذا الجدول.
- الإشعارات ووسائل إرسالها؛ تتبع عقود الإشعارات المشتركة.
- أدلة أو ملفات مرفقة مستقلة؛ لا يضاف جدول أدلة قبل أن تثبت BR-114–BR-120 حاجة وظيفية محددة.

---

## 2. الأعمدة المعتمدة — 18 عموداً

| # | العمود | PostgreSQL Type | Nullability | الغرض والقواعد |
|---:|---|---|---|---|
| 1 | LoadReversalRequestId | uuid | NOT NULL | PK؛ معرف مستقل لطلب التراجع |
| 2 | LoadAwardId | uuid | NOT NULL | FK فيزيائي داخلي إلى LoadAwards.LoadAwardId |
| 3 | RequestStatus | text | NOT NULL | إحدى الحالات الست المحددة في §4 وملخص §9.7 |
| 4 | RequesterParty | text | NOT NULL | Shipper أو WinningProvider؛ يحدد صفة مقدم الطلب |
| 5 | RequesterAccountId | uuid | NOT NULL | مرجع منطقي إلى حساب مقدم الطلب |
| 6 | RequesterActorUserId | uuid | NOT NULL | مرجع منطقي إلى المستخدم الذي قدم الطلب |
| 7 | CounterpartyAccountId | uuid | NOT NULL | مرجع منطقي إلى حساب الطرف المقابل |
| 8 | Reason | text | NOT NULL | سبب الطلب؛ لا يقبل NULL أو نصاً فارغاً/مسافات فقط |
| 9 | RequestedAtUtc | timestamptz | NOT NULL | وقت تقديم الطلب UTC |
| 10 | CounterpartyRespondedByActorUserId | uuid | NULL | مرجع منطقي إلى المستخدم الذي سجل رد الطرف المقابل |
| 11 | CounterpartyRespondedAtUtc | timestamptz | NULL | وقت رد الطرف المقابل UTC |
| 12 | CounterpartyResponseNote | text | NULL | ملاحظة الرد؛ إذا وجدت فلا تكون فارغة أو مسافات فقط |
| 13 | FinalDecidedByActorUserId | uuid | NULL | مرجع منطقي إلى SuperAdmin صاحب القرار النهائي |
| 14 | FinalDecidedAtUtc | timestamptz | NULL | وقت القرار النهائي UTC |
| 15 | FinalDecisionReason | text | NULL | سبب القرار النهائي؛ مطلوب عند Approved أو RejectedByAdmin |
| 16 | ClosedAtUtc | timestamptz | NULL | وقت إغلاق الطلب في الحالات النهائية |
| 17 | UpdatedAtUtc | timestamptz | NOT NULL | وقت آخر تحديث ناجح UTC |
| 18 | ConcurrencyVersion | integer | NOT NULL | يبدأ من 1 ويزيد مع كل تحديث ناجح |

### 2.1 قواعد عامة للقيم

1. جميع التوقيتات UTC، وتخزن كـtimestamptz.
2. ConcurrencyVersion يبدأ من 1 ويزداد مع كل انتقال ناجح.
3. Reason إلزامي بعد تطبيع المسافات في Backend؛ لا يقبل نصاً فارغاً.
4. RequesterAccountId وCounterpartyAccountId يجب أن يكونا مختلفين.
5. لا يستنتج Backend هوية ActorUserId من جسم الطلب؛ تؤخذ من سياق المصادقة الموثوق.
6. لا يقبل العميل تحديد RequestStatus أو FinalDecidedByActorUserId أو FinalDecidedAtUtc أو ClosedAtUtc مباشرة.
7. لا يعدل RequestedAtUtc أو RequesterParty أو RequesterAccountId أو RequesterActorUserId أو LoadAwardId بعد إنشاء الطلب.

---

## 3. الملكية والعلاقات

### 3.1 ملكية OffersAgreements

LoadReversalRequests مملوك لـOffersAgreements؛ فهو امتداد لدورة حياة LoadAward ويؤثر في انتقال AwardStatus من Awarded إلى Reversed. كون SuperAdmin صاحب القرار النهائي هو صلاحية قرار، ولا ينقل ملكية بيانات الطلب إلى Administration.

### 3.2 FK الداخلي والمراجع المنطقية

| الحقل | المرجع | نوع العلاقة | FK فيزيائي؟ |
|---|---|---|---|
| LoadAwardId | LoadAwards.LoadAwardId داخل OffersAgreements | داخلي | نعم؛ ON DELETE RESTRICT |
| RequesterAccountId | UserManagement Account | عابر للموديولات | لا |
| RequesterActorUserId | Identity/ActorUser | عابر للموديولات | لا |
| CounterpartyAccountId | UserManagement Account | عابر للموديولات | لا |
| CounterpartyRespondedByActorUserId | Identity/ActorUser | عابر للموديولات | لا |
| FinalDecidedByActorUserId | Administration/Identity SuperAdmin actor | عابر للموديولات | لا |

لا تنشأ Cross-Module Foreign Keys. تتحقق صحة الحسابات والمستخدمين وصفة SuperAdmin عبر العقود المملوكة للموديولات المصدرية.

### 3.3 اتجاه العلاقة مع LoadAwards

- العلاقة المنطقية: LoadAwards واحد إلى صفر أو عدة LoadReversalRequests عبر التاريخ؛ يسمح بطلبات تاريخية مرفوضة، مع طلب نشط واحد كحد أقصى في اللحظة نفسها.
- LoadReversalRequests.LoadAwardId هو اتجاه FK الفيزيائي إلى LoadAwards.
- يظل LoadAwards.ReversalRequestId مرجعاً منطقياً إلى الطلب الذي اعتمد التراجع بصفة نهائية، ويملأ عند نجاح اعتماد SuperAdmin فقط.
- لا يضاف FK عكسي من LoadAwards.ReversalRequestId إلى LoadReversalRequests؛ تجنباً لعلاقة دائرية لا تضيف ضمان سلامة ضرورياً، ولأن FK الابن إلى الأب يضمن وجود الترسية.
- لا يتغير ReversalRequestId عند إنشاء الطلب أو موافقة الطرف المقابل أو رفضه؛ يظل NULL ما لم يعتمد التراجع نهائياً.

### 3.4 سياسة الحذف

- LoadAwards لا يحذف فيزيائياً ما دامت طلبات التراجع تشير إليه؛ يحمي FK ذلك بـON DELETE RESTRICT.
- لا تحذف طلبات التراجع نهائياً ضمن التدفق التشغيلي العادي؛ تحفظ كسجل تاريخي وتخضع لسياسة الاحتفاظ والتدقيق المشتركة.
- لا تستخدم Cascade Delete.

---

## 4. مصفوفة الحالات والانتقالات

توجد ست حالات فقط. الحالة السادسة إغلاق نظامي تلقائي عند PaymentTimeout، وليست قراراً من الطرف المقابل أو SuperAdmin:

| RequestStatus | المعنى | هل هي نشطة؟ | ClosedAtUtc |
|---|---|---:|---|
| PendingCounterpartyResponse | ينتظر رد الطرف المقابل | نعم | NULL |
| Rejected | رفض الطرف المقابل الطلب؛ انتهى الطلب | لا | NOT NULL |
| PendingSuperAdminApproval | وافق الطرف المقابل وينتظر قرار SuperAdmin | نعم | NULL |
| Approved | اعتمد SuperAdmin التراجع نهائياً وأصبحت الترسية Reversed | لا | NOT NULL |
| RejectedByAdmin | رفض SuperAdmin التراجع نهائياً | لا | NOT NULL |
| ClosedDueToPaymentTimeout | أغلق النظام طلب التراجع لأن مهلة الضمان انتهت وتحولت الترسية إلى PaymentExpired | لا | NOT NULL |

### 4.1 الانتقالات المسموحة

1. إنشاء الطلب: لا ينشأ إلا بحالة PendingCounterpartyResponse.
2. رد الطرف المقابل بالرفض: PendingCounterpartyResponse → Rejected.
3. رد الطرف المقابل بالموافقة: PendingCounterpartyResponse → PendingSuperAdminApproval.
4. قرار SuperAdmin بالموافقة: PendingSuperAdminApproval → Approved، بالتزامن الذري مع LoadAwards.AwardStatus: Awarded → Reversed.
5. قرار SuperAdmin بالرفض: PendingSuperAdminApproval → RejectedByAdmin، مع بقاء LoadAwards.AwardStatus = Awarded إذا كانت الترسية ما تزال Awarded.
6. إغلاق نظامي تلقائي: PendingCounterpartyResponse أو PendingSuperAdminApproval → ClosedDueToPaymentTimeout عند تثبيت PaymentTimeout على LoadAward المرتبط.
7. لا يعاد فتح أي طلب نهائي. إذا بقيت الترسية Awarded بعد Rejected أو RejectedByAdmin، يجوز تقديم طلب جديد وفق الشروط والفهرس الجزئي.

### 4.2 ما لا يحدث عند إنشاء الطلب أو رد الطرف المقابل

- لا يتغير LoadAwards.AwardStatus عند إنشاء الطلب.
- لا يتغير LoadAwards.AwardStatus عند موافقة الطرف المقابل.
- لا يتوقف التنفيذ أو الإسناد أو الالتزامات تلقائياً لمجرد وجود طلب تراجع.
- لا تنفذ عمليات Finance أو عكس مالي لمجرد إنشاء الطلب أو موافقة الطرف المقابل.

---

## 5. قيود الاتساق

### 5.1 قيود القيم

| الاسم المقترح | قاعدة الاتساق |
|---|---|
| PK_LoadReversalRequests | LoadReversalRequestId هو المفتاح الأساسي |
| FK_LoadReversalRequests_LoadAwardId | LoadAwardId → LoadAwards.LoadAwardId، مع ON DELETE RESTRICT |
| CK_LoadReversalRequests_RequestStatus | RequestStatus ضمن الحالات الست المعتمدة |
| CK_LoadReversalRequests_RequesterParty | RequesterParty ضمن Shipper وWinningProvider |
| CK_LoadReversalRequests_DifferentAccounts | RequesterAccountId <> CounterpartyAccountId |
| CK_LoadReversalRequests_Reason | Reason غير NULL وغير فارغ بعد التطبيع |
| CK_LoadReversalRequests_ConcurrencyVersion | ConcurrencyVersion >= 1 |
| CK_LoadReversalRequests_CounterpartyNote | CounterpartyResponseNote إما NULL أو length(btrim(value)) > 0 |
| CK_LoadReversalRequests_FinalDecisionReason | FinalDecisionReason إما NULL أو length(btrim(value)) > 0 |

### 5.2 اتساق رد الطرف المقابل

يجب أن تتحقق القواعد التالية معاً:

- في PendingCounterpartyResponse: CounterpartyRespondedByActorUserId وCounterpartyRespondedAtUtc وCounterpartyResponseNote كلها NULL.
- في PendingSuperAdminApproval وRejected وApproved وRejectedByAdmin يجب أن يكون CounterpartyRespondedByActorUserId وCounterpartyRespondedAtUtc NOT NULL.
- في ClosedDueToPaymentTimeout يجوز أن يكون CounterpartyRespondedByActorUserId وCounterpartyRespondedAtUtc كلاهما NULL إذا أغلق النظام الطلب قبل الرد، أو كلاهما NOT NULL إذا أغلقه بعد موافقة الطرف المقابل. لا تشترط هذه الحالة وجود CounterpartyRespondedAtUtc أو CounterpartyRespondedByActorUserId.
- CounterpartyResponseNote اختياري، لكنه إذا أرسل فلا يقبل نصاً فارغاً أو مسافات فقط.
- لا يسمح بتسجيل رد ثانٍ أو استبدال هوية من رد سابق.

وبذلك يشترط قيد اتساق المراحل وجود CounterpartyRespondedByActorUserId وCounterpartyRespondedAtUtc في الحالات التي تعني أن الطرف المقابل رد فعلياً؛ ويستثنى الإغلاق النظامي ClosedDueToPaymentTimeout لأنه قد يقع قبل الرد، ولا يشترط فيه أي منهما.

### 5.3 اتساق القرار النهائي والإغلاق

- في PendingCounterpartyResponse وPendingSuperAdminApproval وRejected وClosedDueToPaymentTimeout: تكون حقول FinalDecidedByActorUserId وFinalDecidedAtUtc وFinalDecisionReason NULL.
- في Approved وRejectedByAdmin: يجب أن تكون FinalDecidedByActorUserId وFinalDecidedAtUtc وFinalDecisionReason جميعها NOT NULL.
- في الحالات النهائية Rejected وApproved وRejectedByAdmin وClosedDueToPaymentTimeout يجب أن يكون ClosedAtUtc NOT NULL.
- في الحالتين النشطتين PendingCounterpartyResponse وPendingSuperAdminApproval يجب أن يكون ClosedAtUtc NULL.
- FinalDecisionReason مطلوب للقرارين الإداريين، ولا يقبل أن يكون فارغاً أو مسافات فقط.
- لا يقبل FinalDecidedByActorUserId إلا لهوية SuperAdmin موثقة من سياق الصلاحيات الموثوق.

### 5.4 تطبيع النصوص

قبل الحفظ، يطبق Backend تطبيعاً موحداً للمسافات على Reason وCounterpartyResponseNote وFinalDecisionReason:

- تزال المسافات البيضاء من بداية النص ونهايته.
- إذا أصبح النص فارغاً بعد التطبيع، يحفظ NULL فقط للحقول الاختيارية CounterpartyResponseNote وFinalDecisionReason في الحالات التي تسمح بغيابهما؛ أما Reason وFinalDecisionReason في القرار الإداري النهائي فهما إلزاميان ويُرفض الطلب بدلاً من حفظ NULL.
- لا يستخدم CHECK وحده بديلاً عن التحقق الوظيفي أو رسائل التحقق الواضحة.
- يمنع القيد النصي تخزين قيمة غير NULL تتكون من مسافات فقط حتى عند وجود مسار كتابة آخر غير Backend.

---

## 6. المفاتيح والفهارس

### 6.1 المفتاح الأساسي وFK

- PK_LoadReversalRequests: المفتاح الأساسي على LoadReversalRequestId.
- FK_LoadReversalRequests_LoadAwardId: مرجع إلى LoadAwards.LoadAwardId مع ON DELETE RESTRICT.
- لا توجد مفاتيح أجنبية فيزيائية إلى الحسابات أو المستخدمين أو سجلات الإدارة.

### 6.2 الفهرس الفريد الجزئي للطلبات النشطة

**UX_LoadReversalRequests_OneActivePerAward**

- النوع: UNIQUE Partial B-tree.
- الأعمدة: (LoadAwardId).
- Predicate: RequestStatus IN ('PendingCounterpartyResponse', 'PendingSuperAdminApproval').
- لا تدخل ClosedDueToPaymentTimeout في الفهرس لأنها حالة نهائية.
- الغرض: منع وجود طلبين نشطين متزامنين على الترسية نفسها.
- الطلبات النهائية Rejected وApproved وRejectedByAdmin وClosedDueToPaymentTimeout لا تدخل في هذا الفهرس، وبذلك يبقى التاريخ محفوظاً ويسمح بطلب جديد إذا كانت الترسية لا تزال Awarded.
- عند محاولة إنشاء طلب ثانٍ متزامن، يعاد تعارض مجال واضح 409 Conflict بعد تحويل تعارض التفرد إلى استجابة API مستقرة؛ لا يعتمد Backend على فحص مسبق وحده.

### 6.3 فهرس طابور SuperAdmin

**IX_LoadReversalRequests_PendingSuperAdmin**

- النوع: Partial B-tree.
- الأعمدة: (CounterpartyRespondedAtUtc, LoadReversalRequestId).
- Predicate: RequestStatus = 'PendingSuperAdminApproval'.
- الغرض: خدمة طابور مراجعة SuperAdmin بترتيب الأقدم استجابة أولاً، مع معرف ثابت لكسر التعادل.
- يستبعد الفهرس الطلبات التي لا تزال تنتظر الطرف المقابل وجميع السجلات النهائية، بما فيها ClosedDueToPaymentTimeout؛ لذلك يكون نطاق القراءة مرتبطاً بحجم الطابور الحالي، لا بتاريخ الجدول كله.
- يدعم استعلاماً مرتباً حسب CounterpartyRespondedAtUtc ثم LoadReversalRequestId، ويتيح فهرساً جزئياً صغيراً نسبياً عندما يكون عدد الطلبات المنتظرة أقل كثيراً من إجمالي التاريخ.

### 6.4 فهارس مساعدة

| الاسم | النوع | الأعمدة | الغرض |
|---|---|---|---|
| IX_LoadReversalRequests_LoadAwardId_RequestedAtUtc | B-tree | (LoadAwardId, RequestedAtUtc DESC) | عرض تاريخ طلبات التراجع لترسية معينة |
| IX_LoadReversalRequests_CounterpartyAccountId_RequestedAtUtc | B-tree | (CounterpartyAccountId, RequestedAtUtc DESC) | صندوق طلبات الطرف المقابل |
| IX_LoadReversalRequests_RequesterAccountId_RequestedAtUtc | B-tree | (RequesterAccountId, RequestedAtUtc DESC) | سجل الطلبات التي قدمها الحساب |

لا يضاف فهرس مستقل على RequestStatus أو ConcurrencyVersion أو ActorUserId دون نمط استعلام مثبت. لا يكرر فهرس يبدأ بـLoadAwardId لمجرد وجود FK؛ فالفهرس المركب المقترح يبدأ بالعمود نفسه ويدعم تاريخ الترسية.

---

## 7. قواعد المجال والتفويض

### 7.1 إنشاء الطلب

يسمح بإنشاء طلب جديد إذا تحققت جميع الشروط:

1. LoadAwards موجودة وAwardStatus = Awarded لحظة التحقق داخل المعاملة.
2. مقدم الطلب هو الشاحن صاحب الحمولة أو مقدم الخدمة الفائز المرتبط بالترسية.
3. الطرف المقابل هو الحساب الآخر المرتبط بالترسية؛ لا يقبل الحساب نفسه طرفاً في الجهتين.
4. Reason موجود بعد التطبيع وغير فارغ.
5. لا يوجد طلب نشط آخر على LoadAwardId نفسه.
6. لا يكون الطلب محاولة لتغيير بيانات الترسية أو تعديل السعر أو المهلة.
7. ينشأ الطلب بحالة PendingCounterpartyResponse فقط.
8. تستخرج هوية مقدم الطلب من سياق المصادقة، لا من قيمة يرسلها العميل.

يستخدم Backend قفل LoadAwards أولاً للتحقق من Awarded ومنع سباق الإنشاء مع PaymentTimeout أو Reversal. وعند الحاجة إلى قفل سجل طلب قائم يلتزم بالترتيب المعتمد في §8.

### 7.2 رد الطرف المقابل

- لا يرد إلا CounterpartyAccountId المرتبط بالطلب، ولا يقبل النظام أي رد إذا كانت حالة الطلب نهائية أو أصبحت LoadAwards.AwardStatus = PaymentExpired؛ يعاد 409 Conflict.
- يسجل Backend CounterpartyRespondedByActorUserId من جلسة المستخدم الموثقة.
- يسجل CounterpartyRespondedAtUtc بتوقيت UTC.
- الرفض يحول الطلب إلى Rejected ويغلقه، مع بقاء LoadAwards كما هي.
- الموافقة تحول الطلب إلى PendingSuperAdminApproval ولا تغير LoadAwards.
- لا يسمح بتعديل الرد بعد تسجيله.
- لا يسمح لمقدم الطلب أن يسجل الرد بصفته الطرف المقابل إلا إذا كان مخولاً فعلياً بحساب الطرف المقابل وفق قواعد الهوية والتفويض؛ لا يكفي تطابق ActorUserId وحده.

### 7.3 قرار SuperAdmin

- SuperAdmin وحده يملك قرار الاعتماد النهائي أو الرفض الإداري.
- لا يصل الطلب إلى القرار الإداري إلا بعد موافقة الطرف المقابل وتحوله إلى PendingSuperAdminApproval.
- يرفض أي إجراء من SuperAdmin على طلب أغلق بسبب PaymentTimeout أو على ترسية PaymentExpired باستجابة 409 Conflict؛ لا يعاد فتح الطلب ولا يحول إلى RejectedByAdmin.
- يجب تسجيل FinalDecidedByActorUserId وFinalDecidedAtUtc وFinalDecisionReason.
- عند Approved، يلزم أن تكون LoadAwards.AwardStatus = Awarded بعد قفل الصف وإعادة التحقق منه.
- عند RejectedByAdmin، يغلق الطلب ولا تتغير حالة الترسية.
- يجب توثيق القرار في AdminAuditLog المشترك مع مرجع الطلب والترسية وهوية SuperAdmin والنتيجة والسبب والتوقيت. لا ينشأ AdminAuditLog موازٍ في OffersAgreements.
- يجب ألا تنفذ مكالمات Finance أو أي شبكة خارجية أثناء حمل أقفال المعاملة؛ تنسيق الآثار المالية يتم عبر العقد/Outbox المعتمد في PH05.

---

## 8. التزامن وترتيب الأقفال الحتمي

### 8.1 ترتيب الأقفال الملزم

عندما تحتاج العملية إلى لمس صف الترسية وصف طلب التراجع معاً، يكون ترتيب الأقفال ثابتاً:

1. قفل صف LoadAwards أولاً.
2. قفل صف LoadReversalRequests ثانياً.

لا يجوز لأي مسار يقفل الصفين أن يبدأ بقفل LoadReversalRequests ثم ينتقل إلى LoadAwards. يطبق هذا الترتيب في اعتماد SuperAdmin وفي PaymentTimeout الذي حُسم في PH04-OPEN-06، وكذلك في أي مسار مستقبلي يحتاج إلى قفل الصفين معاً.

### 8.2 اعتماد SuperAdmin الذري

عند طلب اعتماد نهائي:

1. يبدأ Backend معاملة محلية.
2. يقفل LoadAwards بواسطة LoadAwardId أولاً.
3. يقفل LoadReversalRequests بواسطة LoadReversalRequestId ثانياً، ويتحقق من أن الطلب PendingSuperAdminApproval.
4. يتحقق مجدداً من أن LoadAwards.AwardStatus = Awarded؛ لا يعتمد على قراءة سابقة خارج الأقفال.
5. يتحقق من صلاحية SuperAdmin ومن أن الطلب مرتبط بالترسية المقفلة.
6. يسجل FinalDecidedByActorUserId وFinalDecidedAtUtc وFinalDecisionReason وClosedAtUtc، ويحول RequestStatus إلى Approved.
7. يحول LoadAwards.AwardStatus إلى Reversed، ويسجل ReversedAtUtc وAwardStatusChangedAtUtc وUpdatedAtUtc، ويضع LoadAwards.ReversalRequestId = LoadReversalRequestId، ويزيد ConcurrencyVersion.
8. يثبت حدث AdminAuditLog عبر آلية التدقيق المشتركة أو Outbox المعتمد ضمن حدود الذرية المحلية.
9. ينفذ Commit واحداً؛ إذا فشل تحديث أي من الصفين أو تسجيل أثر التدقيق المحلي الملزم، يحدث Rollback للجميع.

لا توجد حالة يكون فيها الطلب Approved بينما الترسية ما تزال Awarded، أو تكون الترسية Reversed بينما الطلب لم يصبح Approved، نتيجة لنجاح جزئي في المعاملة.

إذا لم تعد الترسية Awarded، يرفض الاعتماد النهائي ولا يحول الطلب إلى Approved. يجب إرجاع تعارض مجال مناسب، وتسجيل محاولة الاعتماد المرفوضة في سجل الأمان/التدقيق وفق السياسة المشتركة دون تزوير قرار نهائي ناجح.

### 8.3 معالجة PaymentTimeout — قرار حاسم مغلق في PH04-OPEN-06

يلتزم عامل PaymentTimeout بترتيب الأقفال نفسه:

1. يتحقق عامل PaymentTimeout من الحالة المالية المرجعية لدى Finance قبل بدء المعاملة المحلية القصيرة؛ لا يعتبر غياب إشعار أو تأخره دليلاً كافياً على عدم وجود Ledger Commit، ولا يجري اتصالاً شبكياً مع Finance أثناء حمل أقفال قاعدة بيانات الحمولة.
2. يبدأ المعاملة المحلية ويقفل صف LoadAwards أولاً.
3. يعيد التحقق من AwardStatus = Awarded ومن DeadlineAtUtc بعد القفل، ويقفل صف LoadReversalRequests النشط المرتبط بالترسية ثانياً؛ ويحدد الصف النشط بترتيب ثابت.
4. يثبت PaymentExpired فقط إذا أكد Finance عدم وجود Ledger Commit ناجح قبل DeadlineAtUtc، مع ضمان Finance منع حجز متأخر بعد تثبيت PaymentTimeout أو تعويضه فوراً إذا وصل متأخراً.
5. إذا لم يوجد Ledger Commit صالح وانتهت المهلة، ينفذ LoadAwards انتقال Awarded → PaymentExpired، ويحدث مالك Load حالة الحمولة إلى PaymentExpired وفق عقد PH05. لا تتحول PublishingCycle.Status إلى PaymentExpired؛ تظل الدورة السابقة في الحالة النهائية Awarded وفق DB-PH03-004.
6. داخل معاملة PaymentTimeout المحلية نفسها، وبعد قفل LoadAwards أولاً ثم LoadReversalRequests ثانياً، إذا كانت حالة الطلب PendingCounterpartyResponse أو PendingSuperAdminApproval، يحوله النظام إلى ClosedDueToPaymentTimeout. تلتقط المعاملة قيمة واحدة من clock_timestamp() باسم timeoutAtUtc وتستخدمها لكل من ClosedAtUtc وUpdatedAtUtc، ثم تزيد ConcurrencyVersion مرة واحدة، دون تعيين CounterpartyRespondedAtUtc أو CounterpartyRespondedByActorUserId أو أي حقول قرار إداري لم تحدث.
7. إذا لم يوجد طلب نشط، لا ينشأ سجل طلب اصطناعي. إذا وجد طلب نشط واحد، يغلقه النظام قبل Commit في المعاملة نفسها التي تثبت PaymentExpired. يضمن UX_LoadReversalRequests_OneActivePerAward عدم وجود أكثر من طلب نشط واحد.
8. إذا سبق اعتماد SuperAdmin وحولت الترسية إلى Reversed، لا يطبق PaymentTimeout عليها.
9. إذا ثبت PaymentExpired، لا يقبل النظام أي رد متأخر أو إجراء من SuperAdmin على الطلب/الترسية، ويعيد 409 Conflict.

### 8.4 الإنشاء والرد والتزامن المتفائل

- إنشاء الطلب يقفل LoadAwards أولاً للتحقق من Awarded ومنع سباق الإنشاء مع PaymentTimeout أو Reversal.
- رد الطرف المقابل يحدث صف الطلب بشرط الحالة المتوقعة وConcurrencyVersion؛ ولا يقفل LoadAwards بعد قفل الطلب.
- يستخدم ConcurrencyVersion كرمز تزامن متفائل، ويزيد صراحةً عند كل تحديث ناجح.
- إذا تغيرت الحالة أو ConcurrencyVersion بين القراءة والكتابة، يعاد 409 Conflict مع رمز خطأ مجال مناسب، ولا يطبق التحديث فوق قرار أحدث.
- لا تعتمد سلامة النظام على الأقفال وحدها؛ الفهرس الفريد الجزئي هو حاجز قاعدة البيانات النهائي للطلبات النشطة.

---

## 9. سيناريوهات القبول بصيغة الأدوار

### 9.1 بصفتي شاحناً أو مقدم خدمة فائزاً

- أستطيع تقديم طلب تراجع مسبب واحد فقط على ترسية حالتها Awarded.
- يرفض النظام الطلب بلا سبب أو بسبب يتكون من مسافات فقط.
- يرفض النظام أي طلب ثانٍ نشط على الترسية نفسها باستجابة 409 Conflict.
- لا يتوقف التنفيذ تلقائياً ولا تتغير حالة LoadAwards بمجرد تقديم الطلب.
- لا أستطيع تحديد هوية الطرف المقابل أو هوية ActorUserId نيابة عن Backend.

### 9.2 بصفتي الطرف المقابل

- أستطيع الرد على الطلب المرتبط بحسابي فقط.
- عند رفضي، يصبح RequestStatus = Rejected ويغلق الطلب، وتبقى الترسية Awarded ما لم يقع انتقال مستقل مشروع.
- عند موافقتي، يصبح RequestStatus = PendingSuperAdminApproval، ولا تتحول الترسية تلقائياً إلى Reversed.
- يسجل النظام هوية من رد ووقت الرد، ويرفض إعادة الرد أو تعديله.

### 9.3 بصفتي SuperAdmin

- أملك حصرياً القرار النهائي بعد موافقة الطرف المقابل.
- عند الاعتماد، يصبح الطلب Approved وتصبح الترسية Reversed في معاملة ذرية واحدة.
- لا يعتمد النظام الطلب إذا كانت LoadAwards.AwardStatus ليست Awarded، بما في ذلك PaymentExpired.
- عند الرفض الإداري، يصبح الطلب RejectedByAdmin وتبقى الترسية Awarded إذا كانت ما تزال نشطة.
- يسجل النظام هويتي ووقت القرار وسببه، ويوثق الحدث في AdminAuditLog المشترك.
- لا يسمح النظام بتحديث الطلب أو الترسية جزئياً إذا فشل أي جزء من المعاملة.

### 9.7 المصفوفة السداسية المعتمدة للحالات

هذه هي المصفوفة السداسية التي تحكم دورة طلب التراجع؛ وهي متطابقة مع المصفوفة التفصيلية في §4:

| RequestStatus | المعنى | هل هي نشطة؟ | ClosedAtUtc |
|---|---|---:|---|
| PendingCounterpartyResponse | ينتظر رد الطرف المقابل | نعم | NULL |
| Rejected | رفض الطرف المقابل الطلب؛ انتهى الطلب | لا | NOT NULL |
| PendingSuperAdminApproval | وافق الطرف المقابل وينتظر قرار SuperAdmin | نعم | NULL |
| Approved | اعتمد SuperAdmin التراجع نهائياً وأصبحت الترسية Reversed | لا | NOT NULL |
| RejectedByAdmin | رفض SuperAdmin التراجع نهائياً | لا | NOT NULL |
| ClosedDueToPaymentTimeout | أغلق النظام طلب التراجع لأن مهلة الضمان انتهت وتحولت الترسية إلى PaymentExpired | لا | NOT NULL |

PaymentExpired تخص LoadAwards وليست RequestStatus؛ أما ClosedDueToPaymentTimeout فهي حالة طلب التراجع النهائية التي تغلقه نظامياً عند PaymentTimeout. ولا تغير موافقة الطرف المقابل AwardStatus.

### 9.4 اختبارات تكامل وتزامن

- طلبان متزامنان على LoadAwardId واحد: ينجح واحد فقط؛ الآخر 409 Conflict.
- طلب بلا Reason أو بنص مسافات فقط: يرفض قبل الحفظ.
- وجود طلب PendingCounterpartyResponse عند PaymentTimeout: يغلق إلى ClosedDueToPaymentTimeout دون اشتراط بيانات رد الطرف المقابل.
- وجود طلب PendingSuperAdminApproval عند PaymentTimeout: يغلق إلى ClosedDueToPaymentTimeout مع الاحتفاظ ببيانات الرد السابقة، ودون إنشاء بيانات قرار إداري.
- أي رد متأخر من الطرف المقابل أو إجراء من SuperAdmin بعد الإغلاق النظامي أو بعد PaymentExpired: 409 Conflict، ولا يظهر الطلب في طابور SuperAdmin.
- CounterpartyResponseNote أو FinalDecisionReason نص غير NULL ومسافات فقط: يمنعه قيد الاتساق، ويطبّع Backend القيمة الاختيارية الفارغة إلى NULL.
- الانتقال إلى PendingSuperAdminApproval أو Rejected دون CounterpartyRespondedByActorUserId: مرفوض.
- محاولة اعتماد SuperAdmin مع AwardStatus = PaymentExpired: مرفوضة، ولا يصبح الطلب Approved.
- سباق اعتماد SuperAdmin مع PaymentTimeout: يحسمه ترتيب الأقفال LoadAwards ثم LoadReversalRequests؛ لا يمكن نجاح الانتقالين النهائيين معاً.
- اعتماد SuperAdmin: يثبت Approved وReversed وReversalRequestId وAdminAuditLog ضمن نتيجة ذرية واحدة.
- رفض الطرف المقابل: لا يغير LoadAwards.
- موافقة الطرف المقابل: لا تغير LoadAwards.
- محاولة حذف LoadAwards التي لها طلبات: يمنعها ON DELETE RESTRICT.
- تحديث متزامن لطلب واحد: يحسم بواسطة ConcurrencyVersion والحالة المتوقعة.
- تكرار استدعاء API بسبب إعادة المحاولة: يستخدم عقد Idempotency المشترك حيث ينطبق، ولا ينشئ طلباً نشطاً ثانياً.

---

## 10. نقاط التكامل المفتوحة والحدود

| الرمز | النقطة | المعالجة الحالية |
|---|---|---|
| PH04-OPEN-01 | مدة رد الطرف المقابل وما يحدث عند عدم الرد | لا يعتمد Timeout أو حالة Expired في هذا التصميم؛ يحتاج قراراً وظيفياً مستقلاً |
| PH04-OPEN-02 | مصير طلب التراجع النشط عند PaymentTimeout | CLOSED — يغلق النظام الطلب النشط إلى ClosedDueToPaymentTimeout داخل معاملة PaymentTimeout وبترتيب الأقفال المعتمد؛ الرد أو الإجراء المتأخر يعاد 409 Conflict |
| PH04-OPEN-03 | آثار التراجع المالية والعمولات والعكس المالي | يُرحّل تفصيلها إلى PH05/Finance؛ خارج LoadReversalRequests |
| PH04-OPEN-04 | مواءمة Loads.Status وإعادة النشر بعد Reversed | تسجل في REG-OPEN للمراجعة التكاملية النهائية PH01–PH09؛ لا تمنع إغلاق PH04 |
| PH04-OPEN-05 | تصعيد رفض الطرف المقابل إلى نزاع مستقل | مؤجل رسمياً وفق DEC-BE-001 BR-120؛ لا ينشئ هذا الجدول نزاعاً أو كياناً جديداً |
| PH04-OPEN-06 | التنافس بين PaymentTimeout واعتماد التراجع | CLOSED — ترتيب الأقفال LoadAwards ثم LoadReversalRequests، مع إغلاق الطلب النشط في معاملة PaymentTimeout نفسها |

تظل PH04-OPEN-01 وPH04-OPEN-05 مؤجلتين رسمياً وفق DEC-BE-001 BR-120، ويرحل PH04-OPEN-03 إلى PH05/Finance، وتسجل PH04-OPEN-04 في REG-OPEN للمراجعة النهائية PH01–PH09. لا تمنع هذه البنود إغلاق PH04.

---

## 11. قرارات التصميم المستبعدة

لا ينشأ ضمن LoadReversalRequests:

- FK إلى UserManagement أو Identity أو Administration.
- FK عكسي من LoadAwards.ReversalRequestId إلى LoadReversalRequests.
- حالة PendingEscrow.
- أي حالة سابعة لطلب التراجع؛ ClosedDueToPaymentTimeout هي الحالة السادسة المعتمدة حصراً لإغلاق النظام عند PaymentTimeout.
- حالة Expired أو AutoCancelled؛ يستخدم الاسم المعتمد ClosedDueToPaymentTimeout فقط.
- جدول منفصل لكل رد أو قرار؛ تاريخ الطلب الحالي يكفي للحالات المعتمدة في v1.
- جدول AdminAuditLog موازٍ؛ يستخدم السجل المشترك.
- بيانات المحافظ أو Ledger أو Escrow أو التعويض المالي.
- إيقاف التنفيذ تلقائياً عند إنشاء الطلب أو موافقة الطرف المقابل.
- حذف سجل الترسية أو الطلب بعد الإغلاق.
- DDL أو EF Core Migrations أو أسماء PostgreSQL Schemas في هذه المرحلة.

---

## 12. التوافق مع EF Core/Npgsql

- uuid ↔ Guid.
- text ↔ string مع HasConversion<string>() للحالات والأنواع المقيدة.
- timestamptz ↔ UTC DateTime أو DateTimeOffset بصفر إزاحة.
- integer ↔ int.
- ConcurrencyVersion يستخدم كـConcurrency Token مع زيادة صريحة موحدة في Backend.
- الفهارس الجزئية تمثل لاحقاً عبر HasFilter بعد مرحلة التصميم، ولا تكتب Migration الآن.
- يجب أن تتطابق قواعد CHECK في النموذج النهائي مع قواعد المجال الموضحة هنا، دون الاعتماد على تحقق الواجهة فقط.

---

## 13. أثر القرار على DB-PH04-001 وسجل الكيانات

1. يثبت DB-PH04-002 ملكية LoadReversalRequests ضمن OffersAgreements.
2. يثبت FK الفيزيائي الداخلي LoadReversalRequests.LoadAwardId → LoadAwards.LoadAwardId مع ON DELETE RESTRICT.
3. يظل LoadAwards.ReversalRequestId مرجعاً منطقياً فقط؛ لا حاجة إلى تعديل مادي في LoadAwards أو إضافة FK عكسي.
4. يملأ ReversalRequestId فقط عند اعتماد التراجع نهائياً، وفي المعاملة نفسها التي تحول LoadAwards إلى Reversed والطلب إلى Approved.
5. يحدث ENT-042 في سجل الكيانات من OPEN إلى PHYSICAL APPROVED مع الإشارة إلى DB-PH04-002، ويعكس حالات الطلب الست وإغلاق PaymentTimeout النظامي.
6. لا تتغير أعمدة DB-PH03-001 أو DB-PH03-003 بسبب هذا القرار.

---

## 14. المراجع

- DEC-BE-001 §5.24 — طلب التراجع بعد الترسية.
- DEC-BE-001 BR-114–BR-120 — قواعد طلب التراجع وموافقة الطرف المقابل والقرار الإداري.
- DEC-BE-001 §5.15 و§5.16 و§6.1–§6.5 — الترسية والضمان المالي وPaymentExpired.
- DEC-BE-001 BR-125 — PaymentTimeout.
- DB-ARCH-001 — ملكية الموديولات ومنع Cross-Module Foreign Keys.
- DB-PH04-001 — LoadAwards ومصفوفة AwardStatus.
- DB-PH03-004 — مصفوفة PublishingCycle.Status.
- سجل الكيانات المركزي — ENT-040 وENT-042.

---

**حالة القرار:** معتمد ومثبت على GitHub، وتحقق التكامل البنيوي لـPH04. أُغلقت PH04 تصميمياً؛ لا يعني ذلك أنها Migration-Ready، ولا يسمح بإنشاء DDL أو Migrations قبل اكتمال PH09 والمراجعة الشاملة.
