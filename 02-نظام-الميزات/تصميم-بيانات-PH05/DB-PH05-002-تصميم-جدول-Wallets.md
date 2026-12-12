# DB-PH05-002 — التصميم الفيزيائي لجدول Wallets

- **المرحلة:** PH05 — إدارة الضمان المالي والمحافظ والقيود المحاسبية.
- **الكيان:** Wallet.
- **اسم الجدول:** Wallets.
- **المالك:** Hamoola.Finance.
- **الحالة:** APPROVED — التصميم الفيزيائي معتمد من مالك المنتج.
- **عدد الأعمدة:** 17 عموداً.
- **عدد الفهارس:** 3، بما فيها المفتاح الأساسي.
- **المنصة المستهدفة:** ASP.NET Core + EF Core + Npgsql + PostgreSQL.
- **الاعتماديات:** DB-PH05-001 (EscrowOperations)، وDB-PH05-003 (Ledger — تصميم لاحق).
- **قيد معماري:** وثيقة تصميم فقط؛ لا DDL ولا EF Core Migrations ولا تقسيم PostgreSQL Schemas قبل اكتمال PH09 والمراجعة التكاملية النهائية PH01–PH09.

---

## 1. الغرض وحدود المسؤولية

يمثل جدول \`Wallets\` المحفظة المالية التشغيلية لكل حساب مالك ولكل عملة معتمدة. يحتفظ الجدول بإسقاط الرصيد المتاح والرصيد المحجوز، وحالة المحفظة، ومؤشر آخر تسلسل Ledger طُبّق على إسقاطها.

المحفظة ليست دفتر القيود المحاسبية. **Ledger هو مصدر الحقيقة المحاسبي Append-Only**، بينما Wallets إسقاط تشغيلي سريع للأرصدة، تتم مطابقته دورياً مع Ledger.

### 1.1 ما يملكه الجدول

- هوية المحفظة ومرجع الحساب المالك.
- عملة المحفظة.
- الرصيد المتاح والرصيد المحجوز.
- حالة المحفظة: Active أو Frozen أو Closed.
- بيانات التجميد والإغلاق الحالية.
- مؤشر آخر تسلسل Ledger مطبق على المحفظة.
- بيانات الإنشاء والتحديث والتزامن.

### 1.2 ما لا يملكه الجدول

- القيود المحاسبية التفصيلية أو Ledger Commits؛ يملكها Ledger.
- تفاصيل عمليات حجز الضمان؛ يملكها EscrowOperations.
- عمليات التحويل بين المحافظ؛ تستكمل في PH08.
- المحافظ النظامية أو محافظ المنصة؛ خارج نطاق محافظ المالكين في v1.
- تاريخ كامل لكل عمليات التجميد وفك التجميد؛ يستخدم سجل التدقيق المشترك.
- مفاتيح Idempotency أو سجلات Saga وOutbox ومحاولات إعادة التنفيذ.

## 2. قرارات الملكية والعملات

1. \`OwnerAccountId\` هو مالك المحفظة على مستوى الحساب، وليس ActorUserId.
2. \`OwnerAccountId\` مرجع UUID منطقي إلى موديول الحسابات؛ لا ينشأ Cross-Module FK.
3. يدعم v1 العملات \`YER\` و\`SAR\` و\`USD\`.
4. لكل حساب محفظة واحدة فقط لكل عملة طوال عمر الحساب، وفق القيد الفريد الدائم \`UNIQUE(OwnerAccountId, CurrencyCode)\`.
5. لا يضاف \`WalletKind\` في v1؛ محافظ المنصة وحسابات النظام، إن لزمت، تصمم لاحقاً ضمن Ledger دون إضعاف قاعدة تفرد محافظ المالكين.
6. لا يسمح بإنشاء محفظة بديلة للحساب والعملة نفسيهما بعد إغلاق المحفظة؛ سجل Closed يبقى تاريخياً ولا يحذف.

## 3. الأعمدة المعتمدة — 17 عموداً

| # | العمود | نوع PostgreSQL | Null | الغرض |
|---:|---|---|---|---|
| 1 | \`WalletId\` | \`uuid\` | NO | المفتاح الأساسي ومعرف المحفظة |
| 2 | \`OwnerAccountId\` | \`uuid\` | NO | مرجع الحساب المالك؛ Logical UUID |
| 3 | \`CurrencyCode\` | \`text\` | NO | رمز العملة: YER أو SAR أو USD |
| 4 | \`AvailableBalance\` | \`numeric(20,4)\` | NO | الرصيد المتاح للعمليات الصادرة المسموح بها |
| 5 | \`HeldBalance\` | \`numeric(20,4)\` | NO | الرصيد المحجوز حالياً |
| 6 | \`WalletStatus\` | \`text\` | NO | Active أو Frozen أو Closed |
| 7 | \`FrozenAtUtc\` | \`timestamptz\` | YES | وقت آخر تجميد حالي |
| 8 | \`FrozenByActorUserId\` | \`uuid\` | YES | منفذ آخر تجميد؛ مرجع منطقي |
| 9 | \`FreezeReason\` | \`text\` | YES | سبب آخر تجميد |
| 10 | \`ClosedAtUtc\` | \`timestamptz\` | YES | وقت الإغلاق النهائي |
| 11 | \`ClosedByActorUserId\` | \`uuid\` | YES | منفذ الإغلاق؛ مرجع منطقي |
| 12 | \`CloseReason\` | \`text\` | YES | سبب الإغلاق |
| 13 | \`LastAppliedLedgerSequence\` | \`bigint\` | NO | آخر تسلسل Ledger طُبّق على إسقاط هذه المحفظة |
| 14 | \`CreatedAtUtc\` | \`timestamptz\` | NO | وقت إنشاء المحفظة |
| 15 | \`UpdatedAtUtc\` | \`timestamptz\` | NO | وقت آخر تحديث ناجح |
| 16 | \`ConcurrencyVersion\` | \`integer\` | NO | إصدار التزامن؛ يبدأ من 1 |
| 17 | \`BalanceUpdatedAtUtc\` | \`timestamptz\` | NO | وقت آخر تغير فعلي في أحد الرصيدين |

### 3.1 قواعد القيم الابتدائية

- \`AvailableBalance = 0\` عند الإنشاء.
- \`HeldBalance = 0\` عند الإنشاء.
- \`WalletStatus = Active\` عند الإنشاء.
- بيانات التجميد والإغلاق كلها NULL عند الإنشاء.
- \`LastAppliedLedgerSequence = 0\` عند الإنشاء.
- \`ConcurrencyVersion = 1\` عند الإنشاء.
- \`BalanceUpdatedAtUtc = CreatedAtUtc\` عند الإنشاء.
- جميع التوقيتات UTC وتخزن في PostgreSQL كـ\`timestamptz\`.
- \`TotalBalance\` قيمة مشتقة وليست عموداً مخزناً:

\[
TotalBalance = AvailableBalance + HeldBalance
\]

## 4. قيود سلامة البيانات

### 4.1 الأرصدة

- \`AvailableBalance >= 0\`.
- \`HeldBalance >= 0\`.
- كلا العمودين NOT NULL وبالدقة \`numeric(20,4)\`.
- لا يسمح بالحجز الجزئي؛ إذا لم يتوفر كامل المبلغ المطلوب ترفض العملية دون تغيير الرصيدين.
- لا يستخدم Floating Point لتمثيل الأموال.

### 4.2 العملة والحالة

- \`CurrencyCode\` يقبل حصراً \`YER\` أو \`SAR\` أو \`USD\`.
- \`WalletStatus\` يقبل حصراً \`Active\` أو \`Frozen\` أو \`Closed\`.
- تخزن الحالات كنص \`text + CHECK\`، وليس PostgreSQL ENUM.

### 4.3 قيود التجميد

اسم القيد: \`CK_Wallets_FrozenMetadata\`.

| WalletStatus | FrozenAtUtc | FrozenByActorUserId | FreezeReason |
|---|---|---|---|
| Active | NULL | NULL | NULL |
| Frozen | NOT NULL | NOT NULL | NOT NULL وغير فارغ |
| Closed | إما المجموعة كاملة أو NULL | إما المجموعة كاملة أو NULL | إما المجموعة كاملة أو NULL |

قواعد القيد:

- Active يتطلب خلو بيانات التجميد الثلاثة جميعاً.
- Frozen يتطلب اكتمال بيانات التجميد الثلاثة.
- Closed يسمح بالاحتفاظ بمجموعة بيانات التجميد كاملة للتتبع، أو تصفير المجموعة كاملة.
- لا يسمح بحالة جزئية فيها بعض بيانات التجميد موجودة وبعضها NULL.
- لذلك لا يمنع القيد انتقال Frozen إلى Closed.
- عند فك التجميد والعودة إلى Active تصفّر بيانات التجميد الحالية، ويحتفظ سجل التدقيق بالتاريخ السابق.

### 4.4 قيود الإغلاق

اسم القيد: \`CK_Wallets_ClosedMetadata\`.

- Closed يتطلب \`ClosedAtUtc\` و\`ClosedByActorUserId\` و\`CloseReason\` جميعها NOT NULL.
- Active وFrozen تتطلب أن تكون بيانات الإغلاق الثلاثة NULL.
- الإغلاق نهائي، ولا توجد عملية إعادة فتح.

### 4.5 منع الأسباب الفارغة

قيدان مستقلان:

- \`CK_Wallets_FreezeReason_NotBlank\`
- \`CK_Wallets_CloseReason_NotBlank\`

الشرط المنطقي لكل سبب:

\`IS NULL OR length(btrim(ReasonColumn)) > 0\`

يقوم Backend بتطبيع النصوص الفارغة أو المكونة من مسافات فقط إلى NULL قبل الحفظ. وعندما يكون السبب مطلوباً بسبب الحالة، يمنع القيد حفظ NULL ويمنع أيضاً النص الفارغ أو المسافات فقط.

### 4.6 قيود إضافية

| القيد | القاعدة |
|---|---|
| \`CK_Wallets_ConcurrencyVersion\` | \`ConcurrencyVersion >= 1\` |
| \`CK_Wallets_LastAppliedLedgerSequence\` | \`LastAppliedLedgerSequence >= 0\` |
| \`CK_Wallets_AvailableBalance\` | \`AvailableBalance >= 0\` |
| \`CK_Wallets_HeldBalance\` | \`HeldBalance >= 0\` |
| \`CK_Wallets_CurrencyCode\` | العملات الثلاث المعتمدة فقط |
| \`CK_Wallets_WalletStatus\` | الحالات الثلاث المعتمدة فقط |

## 5. حالات المحفظة وانتقالاتها

### 5.1 Active

المحفظة في وضعها الطبيعي. تقبل العمليات الصادرة والواردة المسموح بها، وفق قواعد المجال والرصيد المتاح.

### 5.2 Frozen

التجميد يمنع:

- الإنفاق الجديد.
- إنشاء حجوزات مالية جديدة.
- التحويلات الصادرة الجديدة.
- أي عملية صادرة جديدة تخفض الرصيد المتاح بتصرف من المالك.

ويسمح، ما لم يوجد حظر إداري أو قانوني أشد، بـ:

- القيود الدائنة المستحقة.
- الإفراج عن مبالغ محجوزة قائمة.
- التعويضات المالية القائمة.
- القيود التصحيحية المعتمدة من Finance.

يتم فك التجميد بصلاحية Finance المعتمدة، والانتقال إلى Active مع تصفير بيانات التجميد الحالية وتسجيل الحدث في سجل التدقيق المشترك.

### 5.3 Closed

لا يسمح بالإغلاق إلا عند تحقق الشروط كلها:

- \`AvailableBalance = 0\`.
- \`HeldBalance = 0\`.
- لا توجد عمليات مالية معلقة.
- لا توجد عمليات Saga أو تعويض غير محسومة.
- لا توجد حجوزات أو التزامات مالية مفتوحة على المحفظة.

بعد الإغلاق:

- لا إنفاق أو حجز أو تحويل جديد.
- لا إعادة فتح.
- لا حذف فعلي للسجل.
- لا إنشاء محفظة بديلة للحساب والعملة نفسيهما بسبب قيد التفرد الدائم.
- تبقى المحفظة للقراءة والمراجعة والمطابقة التاريخية.

### 5.4 الانتقالات المسموحة

- Active → Frozen.
- Frozen → Active، وفق صلاحيات Finance.
- Active → Closed، بعد تحقق شروط الإغلاق.
- Frozen → Closed، بعد تحقق شروط الإغلاق.

لا توجد انتقالات من Closed إلى أي حالة أخرى.

## 6. إدارة الأرصدة ومصدر الحقيقة

### 6.1 Wallet Projection وLedger

- Ledger هو مصدر الحقيقة المحاسبي، وسجلاته Append-Only.
- Wallets إسقاط تشغيلي للأرصدة الحالية لتسريع التحقق والقراءة.
- لا يجوز تعديل الرصيد مباشرةً دون عملية مالية لها قيد Ledger موثوق.
- يجب أن يكون تثبيت Ledger Commit وتحديث إسقاط Wallet متسقين ذرياً ضمن حد Finance الموثوق؛ لا تعلن العملية مكتملة قبل تحقق الاثنين.
- المطابقة الدورية تقارن إسقاط Wallet بالرصيد المستنتج من Ledger.
- أي اختلاف يذهب إلى مسار reconciliation؛ لا يعدّل Ledger التاريخي ولا ينشأ قيد تصحيحي إلا بعملية مالية موثقة ومعتمدة.

### 6.2 الحجز

عند حجز مبلغ \`A\`:

\[
AvailableBalance' = AvailableBalance - A
\]

\[
HeldBalance' = HeldBalance + A
\]

يشترط:

- \`A > 0\`.
- \`AvailableBalance >= A\`.
- المحفظة تسمح بالعملية.
- تنفيذ الخصم والإضافة ضمن معاملة ذرية واحدة.
- تحديث الرصيدين معاً أو عدم تحديث أي منهما.

### 6.3 الإفراج عن مبلغ محجوز

عند الإفراج عن مبلغ \`A\`:

\[
HeldBalance' = HeldBalance - A
\]

\[
AvailableBalance' = AvailableBalance + A
\]

يشترط توفر المبلغ في HeldBalance، وأن تكون العملية مرتبطة بقرار مالي صحيح وقيد Ledger ناجح.

### 6.4 التزامن والقفل

- تستخدم Finance معاملة قصيرة مع \`SELECT ... FOR UPDATE\` على صف Wallet قبل قرار تعديل رصيدها.
- يتم التحقق من الحالة والرصيد وتثبيت القيد وتحديث الإسقاط وفق بروتوكول Ledger.
- لا تنفذ اتصالات شبكية خارجية أثناء الاحتفاظ بقفل قاعدة البيانات.
- \`ConcurrencyVersion\` آلية إضافية لاكتشاف التحديثات المتعارضة، ويزيد مرة واحدة لكل تحديث ناجح للصف.
- عند تغير أحد الرصيدين يحدث \`BalanceUpdatedAtUtc\`.
- يحدث \`UpdatedAtUtc\` عند كل تحديث ناجح للصف.

### 6.5 التحويل بين محفظتين

يستكمل في PH08. القاعدة المعمارية المسبقة:

1. قفل المحفظتين بترتيب تصاعدي حتمي حسب \`WalletId\`.
2. قفل الأصغر أولاً ثم الأكبر.
3. التحقق من العملة والحالة والرصيد والسياسات.
4. تنفيذ طرفي التحويل ضمن معاملة مالية ذرية.
5. تسجيل القيود وتحديث إسقاط المحفظتين وفق بروتوكول Ledger المعتمد.
6. لا يسمح بتحويل صادر جديد من محفظة Frozen أو Closed.

## 7. بروتوكول LastAppliedLedgerSequence

الحقل معتمد في Wallets بقيمة \`bigint NOT NULL\` وبحد أدنى صفر. وظيفته تحديد آخر تسلسل Ledger تم تطبيق أثره على إسقاط هذه المحفظة.

القواعد المعتمدة في DB-PH05-003:

1. WalletSequence تسلسل واحد مشترك ومتصل لكل محفظة، ويشمل Available وHeld؛ لا يوجد تسلسل مستقل لكل وعاء ولا تسلسل عالمي بين المحافظ.
2. يبدأ LastAppliedLedgerSequence من 0، وأول WalletSequence هو 1.
3. يخصص Finance الأرقام تحت SELECT ... FOR UPDATE على صف Wallet، داخل معاملة PostgreSQL نفسها، ولا يستخدم PostgreSQL SEQUENCE أو IDENTITY لهذا الغرض.
4. تقفل المحافظ المتعددة بترتيب تصاعدي حتمي حسب WalletId.
5. إذا كانت قيمة المؤشر N وعدد Entries المؤثرة في المحفظة K، تخصص الأرقام N+1 إلى N+K بترتيب EntryNumber ثابت.
6. إدخال Entries وتطبيق أثرها على AvailableBalance/HeldBalance وتحديث LastAppliedLedgerSequence إلى N+K وتثبيت Commit بحالة Posted تتم في معاملة ذرية واحدة.
7. Rollback يلغي Entries والأرصدة والمؤشر معاً؛ لا تستهلك المعاملة الفاشلة أرقاماً ولا تنتج فجوات في التسلسل المثبت.
8. لا يتقدم المؤشر قبل تطبيق جميع القيود السابقة، ولا يسمح بتخطي تسلسل أو تطبيق أثر Entry مرتين.
9. UNIQUE(WalletId, WalletSequence) الجزئي يمنع تكرار الرقم داخل المحفظة.
10. يعاد بناء الإسقاط من Entries التابعة إلى Commits بحالة Posted فقط، وتقارن النتيجة دورياً مع Wallets؛ الاختلاف يذهب إلى Finance reconciliation.

التسلسل لكل Wallet ومشترك بين الوعاءين، وليس لكل Bucket أو عالمياً بين المحافظ.

## 8. العلاقات والكاردينالية

| الطرف | العلاقة | الربط |
|---|---|---|
| Accounts | Account 1:N Wallets | Logical UUID؛ لا Cross-Module FK |
| EscrowOperations | Wallet 1:N EscrowOperations | Physical FK داخل Finance |
| LedgerEntries | Wallet 1:N LedgerEntries | FK داخلي عبر WalletId، وFK مركب يطابق LedgerAccounts.WalletId وفق DB-PH05-003 |
| WalletTransfers | Wallet مع عمليات التحويل | تصميم PH08 لاحقاً |

### 8.1 العلاقة الفيزيائية مع EscrowOperations

العلاقة الداخلية المعتمدة:

\`EscrowOperations.OwnerWalletId → Wallets.WalletId\`

- FK داخل موديول Hamoola.Finance.
- \`ON DELETE RESTRICT\`.
- لا Cascade Delete.
- \`OwnerWalletId\` NOT NULL في EscrowOperations.
- تهيئة المحفظة تسبق إنشاء EscrowOperation، أو تتم عبر \`EnsureWalletProvisioned\` قبل إنشاء العملية.
- كل EscrowOperation تشير إلى محفظة واحدة.
- يمكن للمحفظة الواحدة أن ترتبط بعدة عمليات Escrow عبر الزمن.
- لا يضاف FK عكسي من Wallets إلى EscrowOperations.

### 8.2 مراجع المستخدمين

\`FrozenByActorUserId\` و\`ClosedByActorUserId\` معرفات UUID منطقية لمنفذي الإجراء، دون Cross-Module FKs إلى Identity.

## 9. الفهارس المعتمدة — 3

| # | الاسم | الأعمدة | النوع / الغرض |
|---:|---|---|---|
| 1 | \`PK_Wallets\` | \`WalletId\` | Primary Key |
| 2 | \`UX_Wallets_OwnerAccountId_CurrencyCode\` | \`OwnerAccountId, CurrencyCode\` | Unique؛ محفظة واحدة لكل حساب وعملة طوال عمر الحساب |
| 3 | \`IX_Wallets_WalletStatus_UpdatedAtUtc\` | \`WalletStatus, UpdatedAtUtc\` | Non-Unique؛ قوائم وإدارة المحافظ حسب الحالة وآخر تحديث |

تم حذف \`IX_Wallets_OwnerAccountId\`؛ لأن الفهرس الفريد المركب يبدأ بـ\`OwnerAccountId\` ويغطي استعلام محافظ الحساب اعتماداً على العمود الأول، فلا حاجة إلى فهرس مكرر.

لا تنشأ فهارس على AvailableBalance أو HeldBalance لعدم وجود حاجة استعلامية مبررة ولتجنب تكلفة صيانة غير لازمة مع كثرة تحديث الأرصدة.

## 10. إعدادات EF Core + Npgsql

| الخاصية | التمثيل / الإعداد |
|---|---|
| WalletId | Guid؛ Primary Key |
| OwnerAccountId | Guid |
| CurrencyCode | string |
| AvailableBalance | decimal؛ HasPrecision(20,4) |
| HeldBalance | decimal؛ HasPrecision(20,4) |
| WalletStatus | Enum مع HasConversion<string>() وDB CHECK |
| FrozenAtUtc / ClosedAtUtc / CreatedAtUtc / UpdatedAtUtc / BalanceUpdatedAtUtc | UTC DateTime أو DateTimeOffset وفق معيار المشروع |
| FrozenByActorUserId / ClosedByActorUserId | Guid? |
| LastAppliedLedgerSequence | long |
| ConcurrencyVersion | int؛ IsConcurrencyToken() |

- الفهرس المركب الفريد عبر HasIndex(OwnerAccountId, CurrencyCode).IsUnique().
- فهرس الحالة والتحديث عبر HasIndex(WalletStatus, UpdatedAtUtc).
- القيود النصية والحسابية عبر CHECK في التصميم الفيزيائي.
- لا تنشأ Migrations في هذه المرحلة.

## 11. سيناريوهات القبول

| ID | الدور | السيناريو | النتيجة المتوقعة |
|---|---|---|---|
| AC-01 | مالك الحساب | إنشاء محفظة YER | إنشاء محفظة واحدة برصيدين صفريين |
| AC-02 | مالك الحساب | تكرار إنشاء محفظة YER | رفض التكرار بالقيد الفريد |
| AC-03 | مالك الحساب | إنشاء محفظتي SAR وUSD | السماح بمحفظة مستقلة لكل عملة |
| AC-04 | النظام المالي | حجز مبلغ أكبر من AvailableBalance | رفض العملية دون تغيير الرصيدين |
| AC-05 | النظام المالي | حجز صحيح | خصم المتاح وإضافة المحجوز ذرياً |
| AC-06 | النظام المالي | الإفراج عن مبلغ محجوز | خصم Held وإضافة Available ذرياً |
| AC-07 | FinanceAdmin | تجميد محفظة Active | تحويلها إلى Frozen مع بيانات تجميد مكتملة |
| AC-08 | النظام المالي | قيد دائن لمحفظة Frozen | السماح به وفق السياسة المعتمدة |
| AC-09 | النظام المالي | إفراج أو تعويض قائم لمحفظة Frozen | السماح به ما لم يوجد حظر أشد |
| AC-10 | FinanceAdmin | إغلاق محفظة ذات رصيد أو التزام قائم | رفض الإغلاق |
| AC-11 | FinanceAdmin | إغلاق محفظة مستوفية للشروط | Closed نهائية مع حفظ السجل |
| AC-12 | النظام | إعادة فتح محفظة Closed | رفض العملية |
| AC-13 | النظام | إنشاء محفظة بديلة بعد إغلاق محفظة الحساب/العملة | رفضها بالقيد الفريد الدائم |
| AC-14 | النظام | عمليتان متزامنتان على الرصيد نفسه | منع الإنفاق المزدوج والأرصدة السالبة |
| AC-15 | Finance | مطابقة Wallet مع Ledger | كشف أي اختلاف دون تعديل Ledger التاريخي |
| AC-16 | النظام | سبب تجميد أو إغلاق فارغ أو مسافات فقط | رفضه |
| AC-17 | النظام | انتقال Frozen إلى Closed | السماح به مع الاحتفاظ بمجموعة بيانات التجميد كاملة أو تصفيرها كاملة |

## 12. ما تبقى خارج نطاق تصميم Wallets

- بروتوكول WalletSequence وتكامل Wallets مع Ledger مثبتان في DB-PH05-003؛ لا توجد نقطة تسلسل مؤجلة.
- عمليات التحويل بين المحافظ في PH08.
- الإفراج النهائي والتسوية المالية في PH08.
- تفاصيل Saga وOutbox ومحاولات إعادة التنفيذ في DB-PH05-004.
- المحافظ النظامية/المنصة، إن ظهرت حاجة لها، خارج محافظ المالكين في v1.

## 13. حدود التنفيذ

هذا المستند اعتماد تصميمي فقط. لا يتضمن:

- DDL أو SQL لإنشاء الجداول.
- EF Core Migrations.
- تقسيم PostgreSQL Schemas.
- كود Backend أو API.
- تنفيذ Wallet أو Ledger.

لا يبدأ التنفيذ البرمجي أو إنشاء Migrations قبل اكتمال تصميم PH01–PH09 والمراجعة التكاملية النهائية.

---


---

## ملحق معماري — DEC-FIN-001: فصل Wallets عن وسائل الصرف الخارجية

يخضع استخدام جدول `Wallets` لقرار Finance المعماري `DEC-FIN-001`، وهو قرار مستقل عن التصميم الفيزيائي لهذا الجدول.

- `Wallets` تمثل المحفظة الداخلية فقط، وتبقى Ledger مصدر الحقيقة المحاسبي Append-Only.
- لا يشترط إنشاء `UserPayoutAccounts` للتسجيل أو استخدام المنصة أو استقبال المستحقات أو حجز الضمان أو الاسترداد إلى المحفظة الداخلية.
- تقتصر أهلية المحافظ في `v1` على حسابات `Shipper` (بما فيها الحسابات ذات `CommercialProfile` دون محفظة منفصلة)، و`TransportPartner`، و`IndependentDriver`. لا تنشأ محفظة أو صلاحيات مالية لـ`FleetDriver`.
- يظل `OwnerAccountId` مرجع مالك المحفظة والضمان؛ أما `ActorUserId` فيحدد منفذ الإجراء ويستخرج من سياق المصادقة.
- يطلب حساب صرف خارجي موثق الملكية فقط عند طلب السحب الخارجي. تفاصيل جداول `UserPayoutAccounts` و`FinancialProviders` و`FinancialProviderConfigurations` و`PayoutRequests` مؤجلة إلى تصميم Finance/PH08 ولا تدخل في أعمدة Wallets.
- لا يضاف أي مزود مالي سوقي إلى Seed Data قبل اعتماد قرار تكامل مستقل يحدد العملات والحدود والرسوم والتحقق والمعالجة.

المرجع: [DEC-FIN-001 — فصل المحفظة الداخلية عن وسائل الصرف الخارجية وحوكمة الأدوار والقنوات](DEC-FIN-001-فصل-المحفظة-عن-حسابات-الصرف-الخارجية.md).
