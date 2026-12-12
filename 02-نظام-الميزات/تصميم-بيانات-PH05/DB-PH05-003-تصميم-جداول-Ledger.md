# DB-PH05-003 — التصميم الفيزيائي لجداول Ledger

- **المرحلة:** PH05 — الضمان المالي.
- **المالك:** Hamoula.Finance.
- **الحالة:** APPROVED DESIGN — مواصفات تصميم فيزيائي معتمدة تصميمياً؛ لا DDL ولا Migrations ولا Schemas.
- **الجداول:** LedgerAccounts (12 عموداً)، LedgerCommits (19)، LedgerEntries (12)؛ الإجمالي 43 عموداً.
- **الاعتماديات:** DB-PH05-001 EscrowOperations وDB-PH05-002 Wallets.
- **المبدأ:** Ledger Append-Only مصدر الحقيقة المحاسبي، وWallets إسقاط تشغيلي للأرصدة.

## 1. النطاق والمبادئ المشتركة

تملك Finance الحسابات المحاسبية ورؤوس القيود وتفاصيلها وأرصدة المحافظ. لا يملك Load أو OffersAgreements أي Ledger أو رصيد. المراجع العابرة للموديولات UUID منطقية دون Cross-Module FKs.

- Double-Entry: كل Commit Posted يحتوي سطرين على الأقل، ومجموع Debit يساوي مجموع Credit بدقة numeric(20,4).
- كل Commit بعملة واحدة فقط؛ العملات في v1: YER وSAR وUSD.
- Amount موجب دائماً؛ EntrySide يحدد Debit أو Credit.
- Wallet accounts Credit-Normal؛ Credit يزيد Available/Held وDebit ينقصهما.
- LedgerEntries التابعة إلى Commits Posted هي مصدر إعادة بناء الأرصدة.
- لا تعديل أو حذف لقيد Posted أو سطوره؛ التصحيح Commit جديد.

معادلات إعادة البناء:
- AvailableBalance = SUM(Credit on Available) - SUM(Debit on Available).
- HeldBalance = SUM(Credit on Held) - SUM(Debit on Held).
- TotalBalance = AvailableBalance + HeldBalance، قيمة مشتقة.
تقتصر الحسابات على WalletId والعملة والوعاء المقصود، وعلى Entries التابعة إلى LedgerCommits.Posted فقط. لا تدخل سطور System/NotApplicable.

## 2. DB-PH05-003-A — LedgerAccounts

### 2.1 الأعمدة (12)

| # | العمود | PostgreSQL | Null | الغرض |
|---:|---|---|---|---|
| 1 | LedgerAccountId | uuid | NO | PK |
| 2 | AccountCode | text | NO | رمز الحساب |
| 3 | AccountName | text | NO | اسم الحساب |
| 4 | AccountType | text | NO | Wallet أو System |
| 5 | WalletId | uuid | YES | Wallet المرتبط بحساب Wallet |
| 6 | CurrencyCode | text | NO | YER/SAR/USD |
| 7 | NormalBalance | text | NO | Credit أو Debit |
| 8 | AccountStatus | text | NO | Active/Frozen/Closed |
| 9 | CreatedAtUtc | timestamptz | NO | وقت الإنشاء |
| 10 | UpdatedAtUtc | timestamptz | NO | وقت التحديث |
| 11 | CreatedByActorUserId | uuid | YES | Logical Actor reference |
| 12 | ConcurrencyVersion | integer | NO | Optimistic concurrency |

### 2.2 القواعد

- AccountType في v1: Wallet وSystem فقط.
- Wallet: WalletId NOT NULL وNormalBalance=Credit.
- System: WalletId NULL وNormalBalance إما Credit أو Debit.
- Wallet LedgerAccount واحد لكل WalletId.
- UNIQUE(AccountCode, CurrencyCode).
- AccountStatus: Active/Frozen/Closed؛ ConcurrencyVersion >= 1.
- AccountCode وAccountName لا يقبلان الفراغ أو المسافات فقط.
- إنشاء Wallet وLedgerAccount وتجميدهما وإغلاقهما يتم بإجراء موحد داخل Finance لمنع اختلاف الحالة بين الجدولين.
- لا يغلق الحساب إذا كان له رصيد أو التزام أو عملية غير محسومة؛ لا تحذف الحسابات المستخدمة.

### 2.3 العلاقات

- LedgerAccounts.WalletId → Wallets.WalletId، FK داخلي ON DELETE RESTRICT.
- LedgerEntries.LedgerAccountId → LedgerAccounts.LedgerAccountId، ON DELETE RESTRICT.
- LedgerEntries(LedgerAccountId, WalletId) → LedgerAccounts(LedgerAccountId, WalletId)، FK مركب ON DELETE RESTRICT. يتطلب هدفاً فريداً على الزوج.
- CreatedByActorUserId مرجع منطقي، دون FK عابر للموديولات.

### 2.4 الفهارس (5 بما فيها PK)

| الاسم | الأعمدة | النوع/الشرط |
|---|---|---|
| PK_LedgerAccounts | LedgerAccountId | PK |
| UX_LedgerAccounts_WalletId | WalletId | UNIQUE WHERE WalletId IS NOT NULL |
| UX_LedgerAccounts_AccountCode_CurrencyCode | AccountCode, CurrencyCode | UNIQUE |
| IX_LedgerAccounts_Status_Type | AccountStatus, AccountType | Non-Unique |
| UX_LedgerAccounts_Id_Wallet | LedgerAccountId, WalletId | UNIQUE؛ هدف FK المركب |

القيد الأخير مطلوب كهدف صريح للمفتاح الأجنبي المركب رغم أن LedgerAccountId هو PK؛ لذلك يزيد العدد الفيزيائي إلى خمسة.

## 3. DB-PH05-003-B — LedgerCommits

### 3.1 الأعمدة (19)

| # | العمود | PostgreSQL | Null | الغرض |
|---:|---|---|---|---|
| 1 | LedgerCommitId | uuid | NO | PK |
| 2 | CommitReference | text | NO | مرجع بشري فريد |
| 3 | IdempotencyScope | text | NO | نطاق منع التكرار |
| 4 | IdempotencyKey | text | NO | مفتاح دائم داخل النطاق |
| 5 | RequestHash | bytea | NO | SHA-256 بطول 32 بايت |
| 6 | RequestHashVersion | smallint | NO | إصدار canonicalization |
| 7 | SourceOperationType | text | NO | نوع العملية المصدر |
| 8 | SourceOperationId | uuid | NO | Logical source operation ID |
| 9 | CommitType | text | NO | نوع القيد |
| 10 | CurrencyCode | text | NO | YER/SAR/USD |
| 11 | CommitStatus | text | NO | Posted فقط في v1 |
| 12 | TotalDebitAmount | numeric(20,4) | NO | ملخص Debit |
| 13 | TotalCreditAmount | numeric(20,4) | NO | ملخص Credit |
| 14 | EntryCount | integer | NO | عدد السطور |
| 15 | CreatedAtUtc | timestamptz | NO | وقت الإنشاء |
| 16 | PostedAtUtc | timestamptz | NO | وقت التثبيت |
| 17 | CreatedByActorUserId | uuid | YES | Logical Actor reference |
| 18 | CorrelationId | uuid | YES | معرف التتبع |
| 19 | ReversesLedgerCommitId | uuid | YES | Commit الأصلي المعكوس |

### 3.2 CommitType الموحد

القيم الست في v1، وتكتب حرفياً دون Hold أو Compensation كقيم مخزنة:
- EscrowHold
- EscrowCompensation
- EscrowDisposition
- WalletCredit
- WalletDebit
- WalletAdjustment

HoldLedgerCommitId يجب أن يشير إلى EscrowHold، وCompensationLedgerCommitId إلى EscrowCompensation، وEscrowDispositionOperations.LedgerCommitId إلى EscrowDisposition. يتحقق Finance أيضاً من توافق SourceOperationType وSourceOperationId.

### 3.3 Idempotency وAC-06

- قيد دائم UNIQUE(IdempotencyScope, IdempotencyKey)؛ لا انتهاء صلاحية ولا إعادة استخدام.
- RequestHash هو SHA-256 للحمولة المحاسبية بعد canonicalization ثابت الإصدار. تشمل البصمة القيم الدلالية المؤثرة: نوع العملية ومصدرها والحسابات والعملة والوعاء والاتجاه والمبالغ. تستبعد وقت المحاولة وCorrelationId وبيانات النقل التي لا تغير النتيجة.
- RequestHashVersion يحدد قواعد ترتيب السطور وتمثيل UUID والأرقام العشرية والقيم الاختيارية.
- نفس النطاق والمفتاح والبصمة والإصدار: يعاد Commit السابق ولا ينشأ Commit جديد.
- المفتاح نفسه مع بصمة أو إصدار مختلف: يرفض باعتباره إعادة استخدام بمحتوى مختلف.
- IDEMPOTENCY_IN_PROGRESS في طبقة التنسيق/IdempotencyRecords، وليس حالة داخل LedgerCommits.
- UNIQUE(SourceOperationType, SourceOperationId, CommitType) يمنع تكرار العملية المصدر حتى لو تغير IdempotencyKey.

**تصحيح PostgreSQL:** النوع الصحيح هو bytea، وليس bytea(32). يفرض CHECK أن octet_length(RequestHash)=32؛ لا تستخدم bytea(32) لأنها ليست صياغة PostgreSQL صحيحة.

### 3.4 الحالة والمجاميع

- CommitStatus محصور في Posted في v1، وPostedAtUtc NOT NULL عند Posted.
- CreatedAtUtc <= PostedAtUtc.
- لا تحفظ Draft أو Failed أو InProgress في LedgerCommits.
- لا يصبح Commit Posted إلا بعد نجاح Entries وتطبيق الأرصدة وتسلسلات Wallet ضمن المعاملة نفسها.
- TotalDebitAmount > 0 وTotalCreditAmount > 0 ومتساويان.
- EntryCount >= 2، ويطابق العدد الفعلي، وأرقام EntryNumber متصلة من 1 إلى EntryCount.
- المجاميع وعدد السطور ملخصات مطابقة وليست مصدراً لإعادة بناء الرصيد.
- كل Entries تستخدم CurrencyCode نفسه.

### 3.5 العكس

- ReversesLedgerCommitId FK ذاتي إلى LedgerCommits.LedgerCommitId، ON DELETE RESTRICT.
- يمنع CHECK أن يساوي ReversesLedgerCommitId قيمة LedgerCommitId نفسها.
- فهرس فريد جزئي WHERE ReversesLedgerCommitId IS NOT NULL يمنع عكس القيد الأصلي أكثر من مرة.
- Commit العكسي مستقل وله IdempotencyKey ومصدر مستقل.
- يجب أن تعكس Entries الحساب والعملة والوعاء والمبلغ مع قلب EntrySide؛ لا يعدل الأصل.
- Finance يتحقق من أن الأصل Posted ولم يسبق عكسه وأن العملية تسمح بالعكس. FK والفهرس لا يثبتان وحدهما صحة المبالغ أو أنواع القيد.

### 3.6 الفهارس (6 بما فيها PK)

| الاسم | الأعمدة | النوع/الشرط |
|---|---|---|
| PK_LedgerCommits | LedgerCommitId | PK |
| UX_LedgerCommits_CommitReference | CommitReference | UNIQUE |
| UX_LedgerCommits_Idempotency | IdempotencyScope, IdempotencyKey | UNIQUE |
| UX_LedgerCommits_SourceOperation | SourceOperationType, SourceOperationId, CommitType | UNIQUE |
| IX_LedgerCommits_CreatedAtUtc | CreatedAtUtc | Non-Unique |
| UX_LedgerCommits_ReversesLedgerCommitId | ReversesLedgerCommitId | UNIQUE WHERE NOT NULL |

### 3.7 العلاقات

- LedgerEntries.LedgerCommitId → LedgerCommits.LedgerCommitId، 1:N، ON DELETE RESTRICT.
- ReversesLedgerCommitId → LedgerCommits.LedgerCommitId، self FK، ON DELETE RESTRICT.
- EscrowOperations.HoldLedgerCommitId وCompensationLedgerCommitId → LedgerCommits.LedgerCommitId، FK داخلي ON DELETE RESTRICT.
- لا FK من LedgerCommits إلى Wallets؛ Commit قد يؤثر في عدة محافظ وحسابات نظام.

## 4. DB-PH05-003-C — LedgerEntries

### 4.1 الأعمدة (12)

| # | العمود | PostgreSQL | Null | الغرض |
|---:|---|---|---|---|
| 1 | LedgerEntryId | uuid | NO | PK |
| 2 | LedgerCommitId | uuid | NO | رأس القيد |
| 3 | EntryNumber | integer | NO | ترتيب السطر |
| 4 | LedgerAccountId | uuid | NO | الحساب المحاسبي |
| 5 | WalletId | uuid | YES | المحفظة المتأثرة؛ NULL لسطر System |
| 6 | WalletBalanceBucket | text | NO | Available/Held/NotApplicable |
| 7 | EntrySide | text | NO | Debit/Credit |
| 8 | Amount | numeric(20,4) | NO | مبلغ موجب |
| 9 | CurrencyCode | text | NO | YER/SAR/USD |
| 10 | WalletSequence | bigint | YES | تسلسل Wallet |
| 11 | CreatedAtUtc | timestamptz | NO | وقت إنشاء السطر |
| 12 | EntryDescription | text | YES | وصف اختياري |

### 4.2 Bucket وCHECK

- Available: أثر على الرصيد المتاح.
- Held: أثر على الرصيد المحجوز.
- NotApplicable: حساب نظام لا يمثل وعاء Wallet.

قيد الاتساق:
- إما Bucket IN (Available, Held) مع WalletId NOT NULL وWalletSequence NOT NULL وWalletSequence >= 1.
- أو Bucket=NotApplicable مع WalletId IS NULL وWalletSequence IS NULL.

قيد الوصف: EntryDescription IS NULL OR length(btrim(EntryDescription)) > 0.

Amount > 0، EntryNumber >= 1، CurrencyCode ضمن العملات الثلاث، EntrySide Debit/Credit.

هذا CHECK يمنع تسرب WalletId/WalletSequence إلى NotApplicable، لكنه لا يقرأ AccountType من LedgerAccounts:
- Wallet Account يجب أن يستخدم Available/Held مع WalletId مطابق وتسلسل.
- System Account يجب أن يستخدم NotApplicable وWalletId/WalletSequence فارغين.
- تتحقق Finance من مطابقة AccountType قبل Posted؛ لا يكفي CHECK وحده لمنع Wallet Account مع NotApplicable.

### 4.3 الفهارس (5 بما فيها PK)

| الاسم | الأعمدة | النوع/الشرط |
|---|---|---|
| PK_LedgerEntries | LedgerEntryId | PK |
| UX_LedgerEntries_Commit_EntryNumber | LedgerCommitId, EntryNumber | UNIQUE |
| UX_LedgerEntries_WalletSequence | WalletId, WalletSequence | UNIQUE WHERE WalletId IS NOT NULL |
| UX_LedgerEntries_Commit_Account_Bucket_Side | LedgerCommitId, LedgerAccountId, WalletBalanceBucket, EntrySide | UNIQUE |
| IX_LedgerEntries_Account_Commit | LedgerAccountId, LedgerCommitId | Non-Unique |

تجمع Finance السطور المتطابقة حسب Commit + Account + Bucket + Side قبل الترحيل. يمنع القيد الفريد تكرار التركيبة في Commit واحد.

### 4.4 العلاقات وMATCH SIMPLE

- LedgerCommitId → LedgerCommits.LedgerCommitId، ON DELETE RESTRICT.
- LedgerAccountId → LedgerAccounts.LedgerAccountId، ON DELETE RESTRICT.
- WalletId → Wallets.WalletId، FK اختياري ON DELETE RESTRICT.
- (LedgerAccountId, WalletId) → LedgerAccounts(LedgerAccountId, WalletId)، FK مركب ON DELETE RESTRICT.
- يتطلب FK المركب قيد تفرد على الزوج في LedgerAccounts.

**MATCH SIMPLE:** إذا WalletId=NULL، يتجاوز PostgreSQL فحص FK المركب لأن أحد مكوناته NULL. هذا مقصود لسطر System. يمنع CHECK وجود WalletId أو WalletSequence مع NotApplicable، وتتحقق Finance من AccountType. لا يستبدل FK المركب تحقق Finance من نوع الحساب.

### 4.5 WalletSequence وبروتوكول الذرية

- تسلسل واحد متصل لكل Wallet مشترك بين Available وHeld؛ لا تسلسل لكل Bucket ولا تسلسل عالمي.
- LastAppliedLedgerSequence يبدأ من 0، وأول WalletSequence هو 1.
- لا PostgreSQL SEQUENCE ولا IDENTITY.
- Finance يقفل Wallet rows المتأثرة بـSELECT ... FOR UPDATE بترتيب تصاعدي ثابت حسب WalletId.
- إذا كان المؤشر N وعدد Entries للمحفظة K، تخصص N+1 إلى N+K بترتيب EntryNumber ثابت.
- إدخال Entries وتطبيق أثرها على AvailableBalance/HeldBalance وتحديث LastAppliedLedgerSequence إلى N+K وتثبيت Commit Posted تتم في معاملة PostgreSQL واحدة.
- Rollback يلغي Entries والأرصدة والمؤشر معاً؛ لا تستهلك المعاملة الفاشلة أرقاماً ولا تترك فجوات.
- لا يتقدم المؤشر قبل تطبيق كل القيود السابقة، ولا يتخطى رقماً أو يطبق Entry مرتين.
- Commit متعدد المحافظ يقفلها بالترتيب الحتمي نفسه لتقليل Deadlocks.
- UNIQUE(WalletId, WalletSequence) الجزئي يمنع تكرار التسلسل.
- لا تعلن العملية نجاحاً قبل تثبيت المعاملة.

### 4.6 أمثلة

حجز 300 من Available إلى Held:
- Wallet / Available / Debit / 300.0000
- Wallet / Held / Credit / 300.0000
Available ينخفض 300 وHeld يرتفع 300، وDebit=Credit.

## 5. الترحيل الذري

كل Commit يتضمن في معاملة واحدة: فحص Idempotency والبصمة ومصدر العملية؛ التحقق من الحسابات والحالات والعملات والأنواع؛ قفل المحافظ بترتيب ثابت؛ تخصيص WalletSequence؛ إدخال Entries؛ التحقق من EntryCount والمجاميع والتوازن؛ تحديث أرصدة Wallets وLastAppliedLedgerSequence؛ تعيين Posted وPostedAtUtc. أي فشل يسبب Rollback كاملاً. لا تستدعي Finance خدمة خارجية أثناء الاحتفاظ بأقفال Wallet.

## 6. EF Core + Npgsql

| PostgreSQL | CLR |
|---|---|
| uuid | Guid |
| text | string |
| bytea | byte[] |
| smallint | short |
| integer | int |
| bigint | long |
| numeric(20,4) | decimal + HasPrecision(20,4) |
| timestamptz | DateTime UTC أو DateTimeOffset وفق معيار المشروع |

- Enum إلى string باستخدام HasConversion<string>() مع CHECK.
- RequestHash byte[] مع CHECK لطول 32 بايت.
- UTC فقط مع timestamptz.
- DeleteBehavior.Restrict.
- HasFilter() للفهرس الجزئي.
- ConcurrencyVersion في LedgerAccounts عبر IsConcurrencyToken().
- Commits/Entries المرحّلة Append-Only؛ يمنع تعديلها وحذفها عبر قواعد Finance.
- لا DDL أو Migration أو Schema في هذه المرحلة.

## 7. سيناريوهات القبول حسب الأدوار

| ID | الدور | معيار القبول |
|---|---|---|
| AC-01 | Finance Service | Wallet LedgerAccount واحد لكل Wallet |
| AC-02 | Finance Service | رفض Wallet Account دون WalletId أو NormalBalance غير Credit |
| AC-03 | Finance Service | System Account بلا WalletId وبـNormalBalance Credit أو Debit |
| AC-04 | Finance Service | منع تكرار AccountCode مع CurrencyCode |
| AC-05 | Finance Service | منع عدم تطابق WalletId بين Entry وAccount |
| AC-06 | Finance Service | كشف اختلاف RequestHash عند إعادة استخدام IdempotencyKey |
| AC-07 | Finance Service | إعادة Commit السابق عند تطابق المفتاح والبصمة |
| AC-08 | Finance Service | رفض المفتاح نفسه عند اختلاف البصمة |
| AC-09 | Finance Service | منع تكرار العملية المصدر ونوع Commit |
| AC-10 | Finance Service | رفض Commit غير متوازن أو متعدد العملات |
| AC-11 | Finance Service | مطابقة Totals وEntryCount مع Entries |
| AC-12 | Finance Service | Posted فقط وPostedAtUtc إلزامي |
| AC-13 | Finance Service | منع عكس الأصل مرتين ورفض self-reference |
| AC-14 | Finance Service | HoldLedgerCommitId يشير إلى EscrowHold |
| AC-15 | Finance Service | CompensationLedgerCommitId يشير إلى EscrowCompensation |
| AC-16 | Finance Service | WalletSequence متصل ومشترك بين Available/Held |
| AC-17 | Finance Service | قفل المحافظ المتعددة بترتيب WalletId ثابت |
| AC-18 | Finance Service | Rollback لا يترك Entries أو رصيداً أو تسلسلاً جزئياً |
| AC-19 | Finance Service | تحديث LastAppliedLedgerSequence مع Entries والأرصدة ذرياً |
| AC-20 | Finance Service | إعادة بناء AvailableBalance من Posted Entries |
| AC-21 | Finance Service | إعادة بناء HeldBalance من Posted Entries |
| AC-22 | FinanceAdmin | اكتشاف اختلاف Wallet Projection عن Ledger |
| AC-23 | FinanceAdmin | مراجعة Commit وEntries والمصدر والعكس والتوازن |
| AC-24 | Finance Service | منع تعديل/حذف Commit أو Entries مرحّلة |
| AC-25 | Finance Service | منع استخدام Wallet أو Account محذوف أو غير صالح |

## 8. المراجعة التكاملية للحزمة

### 8.1 الأعداد

| الجدول | الأعمدة | الفهارس/المفاتيح بما فيها PK |
|---|---:|---:|
| LedgerAccounts | 12 | 5 |
| LedgerCommits | 19 | 6 |
| LedgerEntries | 12 | 5 |
| **الإجمالي** | **43** | **16** |

أضيف القيد الفريد المركب في LedgerAccounts كهدف FK، وفهرس ReversesLedgerCommitId الجزئي الفريد في LedgerCommits.

### 8.2 اتساق المسميات والعلاقات

CommitType موحد حرفياً: EscrowHold وEscrowCompensation وWalletCredit وWalletDebit وWalletAdjustment. لا تستخدم Hold أو Compensation كقيم مخزنة.

العلاقات داخل Finance:
- Wallets ↔ LedgerAccounts.
- LedgerAccounts ↔ LedgerEntries عبر LedgerAccountId وWalletId المركبين.
- Wallets ↔ LedgerEntries عبر WalletId.
- LedgerCommits ↔ LedgerEntries (1:N).
- LedgerCommits ↔ LedgerCommits (ReversesLedgerCommitId).
- EscrowOperations ↔ LedgerCommits (Hold وCompensation).

لا Cross-Module FKs.

### 8.3 ضوابط يجب اختبارها

- MATCH SIMPLE يتجاوز FK المركب عندما WalletId NULL؛ CHECK وقواعد Finance تكمل الحماية.
- CHECK لا يطابق CommitType مع حقول Escrow؛ Finance يتحقق.
- CHECK لا يطابق Totals/EntryCount مع Entries؛ خدمة الترحيل تتحقق ذرياً.
- الفهرس الفريد على ReversesLedgerCommitId يمنع عكس الأصل مرتين؛ Finance يتحقق من صحة قلب كل سطر.
- RequestHashVersion يجب أن يطابق canonicalization المعتمد عند إعادة الطلب.
- إعادة بناء الأرصدة تقتصر على Posted Entries.
- Rollback لا يستهلك WalletSequence ولا يحدث فجوة.

## 9. الحدود والقرارات اللاحقة

- Saga/Outbox ومحاولات التنفيذ وإعادة المحاولة في DB-PH05-004.
- Released والتسوية النهائية ضمن PH08.
- لا DDL ولا Migrations ولا Schemas قبل اكتمال PH09 والمراجعة التكاملية النهائية.
- أي إضافة إلى أنواع Commit أو العملات أو طبيعة الحسابات تتطلب قراراً موثقاً ومراجعة أثر.

**DB-PH05-003 — LedgerAccounts (12) + LedgerCommits (19) + LedgerEntries (12): DESIGN APPROVED; INTEGRATION REVIEW DOCUMENTED.**


---

## ملحق تكاملي — DB-PH05-005: CommitType EscrowDisposition

- أضيفت القيمة EscrowDisposition إلى LedgerCommits.CommitType.
- تستخدم حصراً لإثبات التصرف النهائي في الضمان وفق قرار SuperAdmin بإنهاء الترسية والتسوية المالية.
- لا تستبدل EscrowCompensation؛ فالتعويض التقني عن حجز يجب عكسه مسار مستقل.
- يظل القيد Posted فقط، Double-Entry، بعملة واحدة، ومتوازناً، مع Idempotency الدائم وRequestHash من bytea بطول 32 بايت.
- يثبت مرجع القيد في EscrowDispositionOperations.LedgerCommitId، ولا يكرر في EscrowOperations.
- لا يثبت اكتمال التصرف إلا بعد تطابق التخصيصات مع مبلغ الضمان وربط Ledger Commit الصحيح وتحديث العملية والضمان في المعاملة المالية المتسقة.
