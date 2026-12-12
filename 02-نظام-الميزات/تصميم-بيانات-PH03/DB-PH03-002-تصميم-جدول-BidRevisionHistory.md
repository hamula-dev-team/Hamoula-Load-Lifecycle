# DB-PH03-002 — التصميم الفيزيائي لجدول BidRevisionHistory

- **المرحلة:** PH03 — السوق والعروض والمنافسة والحجز الفوري وإغلاق السوق.
- **الكيان المنطقي:** BidRevisionHistory (ENT-036).
- **اسم الجدول:** BidRevisionHistory.
- **المالك المنطقي:** OffersAgreements.
- **الحالة:** APPROVED — التصميم الفيزيائي معتمد.
- **الجدول الأب:** Bids (DB-PH03-001).
- **المنصة:** PostgreSQL مع ASP.NET Core وEF Core وNpgsql.
- **حدود التصميم:** سجل مراجعات محتوى Bid في مسار OpenBidding. لا يمثل هذا الجدول سجل تدقيق عامّاً، ولا يستخدم لمسار FixedPriceInstantBook.
- **قيد معماري:** لا DDL ولا EF Core Migrations قبل اكتمال تصميم PH01–PH09 والمراجعة التكاملية. تقسيم PostgreSQL Schemas مؤجل إلى ما بعد PH09.

## 1. الغرض وحدود المسؤولية

يحفظ الجدول تاريخ كل تعديل ناجح للمحتوى التجاري لعرض قائم في Bids، بحيث تبقى النسخ السابقة قابلة للتدقيق ولا يستبدل التعديل سجل Bid ولا ينشئ Bid جديداً.

يحتفظ Bids بالحالة الحالية فقط. ويحتفظ BidRevisionHistory بالبيانات التاريخية اللازمة لإعادة بناء تسلسل التعديلات، والتحقق من النسخ السابقة والجديدة، ومعرفة المستخدم الذي نفذ التعديل ووقت حدوثه.

لا يخزن الجدول نسخة كاملة مكررة من سجل Bids؛ يخزن السعر السابق والجديد صراحةً، ويخزن فقط الحقول غير السعرية التي تغيرت في ChangedFields. ولا يخزن بيانات اسم المستخدم أو ملف الحساب؛ ActorUserId مرجع منطقي إلى UserManagement.

## 2. الأعمدة المعتمدة

| # | العمود | PostgreSQL Type | Nullability | القاعدة |
|---:|---|---|---|---|
| 1 | BidRevisionHistoryId | uuid | NOT NULL | PK؛ يولد Backend Guid قبل الإدراج |
| 2 | BidId | uuid | NOT NULL | FK فيزيائي إلى Bids.BidId |
| 3 | PreviousBidVersion | integer | NOT NULL | إصدار المحتوى قبل التعديل؛ يبدأ من 1 |
| 4 | NewBidVersion | integer | NOT NULL | الإصدار بعد التعديل؛ يساوي PreviousBidVersion + 1 |
| 5 | PreviousOfferedAmount | numeric(20,4) | NOT NULL | السعر السابق |
| 6 | NewOfferedAmount | numeric(20,4) | NOT NULL | السعر الجديد |
| 7 | ChangedFields | jsonb | NULL | الحقول غير السعرية المتغيرة فقط: TruckTypeId أو Notes أو OperationalTerms |
| 8 | ChangeReason | text | NULL | سبب التعديل الاختياري؛ NULL إذا لم يدخله المستخدم |
| 9 | ActorUserId | uuid | NOT NULL | مرجع منطقي إلى UserManagement.UserId |
| 10 | ChangedAtUtc | timestamp with time zone | NOT NULL | وقت نجاح التعديل UTC؛ غير قابل للتغيير |

### 2.1 قواعد ChangedFields

- تكون ChangedFields = NULL عندما لا يتغير أي حقل غير سعري، ومن ذلك تعديل السعر وحده.
- إذا لم تكن NULL، فيجب أن تكون JSON object غير فارغة.
- المفاتيح المسموح بها حصراً: TruckTypeId وNotes وOperationalTerms.
- يحتوي كل مفتاح موجود على OldValue وNewValue، وتكون القيمتان مختلفتين فعلياً.
- لا يضاف OfferedAmount إلى ChangedFields؛ له عمودان صريحان PreviousOfferedAmount وNewOfferedAmount.
- لا يضاف BidVersion أو ConcurrencyVersion أو Status إلى ChangedFields؛ فهي بيانات إصدار/تزامن/حالة وليست حقول محتوى تجاري في سجل المراجعة.
- يتحقق Backend/Domain من بنية OldValue وNewValue ومن اختلافهما ومن مطابقة القيم الفعلية قبل التعديل وبعده. لا تتطلب هذه البنية دالة PostgreSQL مخصصة.

### 2.2 قيد مفاتيح JSONB المسموح بها

يستخدم PostgreSQL CHECK المدمج التالي لحصر مفاتيح الكائن دون دالة مخصصة:

```sql
CHECK (
    ChangedFields IS NULL
    OR (
        jsonb_typeof(ChangedFields) = 'object'
        AND ChangedFields - 'TruckTypeId' - 'Notes' - 'OperationalTerms' = '{}'::jsonb
    )
)
```

ويظل فحص عدم فراغ الكائن وقواعد OldValue/NewValue والتغيير الفعلي مسؤولية Backend/Domain، إضافة إلى قيد التغيير الحقيقي العام في القسم 3.

### 2.3 قواعد ChangeReason والتوقيت

- ChangeReason اختياري. إذا لم يدخله المستخدم يحفظ NULL.
- يحول Backend القيمة الفارغة أو المكونة من Whitespace فقط إلى NULL قبل الحفظ.
- ChangedAtUtc يولده Backend عند نجاح عملية التعديل ضمن المعاملة، بصيغة UTC، ولا يتغير بعد الإدراج.
- لا تحفظ أسماء المنفذين أو بياناتهم الشخصية في هذا الجدول.

## 3. المفتاح والقيود

### 3.1 المفتاح الأساسي والعلاقة

- PRIMARY KEY (BidRevisionHistoryId).
- FOREIGN KEY (BidId) REFERENCES Bids(BidId) ON DELETE RESTRICT.

### 3.2 القيود المعتمدة

| الاسم | التعريف | الغرض |
|---|---|---|
| PK_BidRevisionHistory | PRIMARY KEY (BidRevisionHistoryId) | هوية سجل المراجعة |
| FK_BidRevisionHistory_Bids | FOREIGN KEY (BidId) REFERENCES Bids(BidId) ON DELETE RESTRICT | منع يتيم المراجعة وحماية تاريخ العرض |
| CK_BidRevisionHistory_PreviousVersion | CHECK (PreviousBidVersion >= 1) | منع إصدار سابق غير صالح |
| CK_BidRevisionHistory_NewVersion | CHECK (NewBidVersion = PreviousBidVersion + 1) | ضمان زيادة إصدار المحتوى خطوة واحدة |
| CK_BidRevisionHistory_PreviousAmount | CHECK (PreviousOfferedAmount > 0) | ضمان صحة السعر السابق |
| CK_BidRevisionHistory_NewAmount | CHECK (NewOfferedAmount > 0) | ضمان صحة السعر الجديد |
| CK_BidRevisionHistory_ChangeReason | CHECK (ChangeReason IS NULL OR length(btrim(ChangeReason)) > 0) | منع تخزين سبب فارغ/مسافات فقط؛ Backend يطبعها إلى NULL |
| CK_BidRevisionHistory_ActualChange | CHECK (PreviousOfferedAmount <> NewOfferedAmount OR (ChangedFields IS NOT NULL AND jsonb_typeof(ChangedFields) = 'object' AND ChangedFields <> '{}'::jsonb)) | منع سجل مراجعة لا يتضمن أي تغيير سعري أو غير سعري |
| CK_BidRevisionHistory_ChangedFieldsKeys | CHECK (ChangedFields IS NULL OR (jsonb_typeof(ChangedFields) = 'object' AND ChangedFields - 'TruckTypeId' - 'Notes' - 'OperationalTerms' = '{}'::jsonb)) | حصر مفاتيح JSONB في الحقول الثلاثة المسموح بها |

### 3.3 قيد التفرد على تسلسل الإصدارات

يمنع تكرار سجل مراجعة لنفس العرض ونفس الإصدار السابق:

```sql
UNIQUE (BidId, PreviousBidVersion)
```

اسم القيد/الفهرس: **UQ_BidRevisionHistory_Bid_PreviousVersion**.

هذا القيد يدعم سلامة التسلسل ويمنع إدراج مراجعتين متنافستين على الإصدار السابق نفسه. وتظل مطابقة PreviousBidVersion للإصدار الحالي لـBids مسؤولية التحقق الذري في Backend/Domain.

## 4. الفهارس

| الاسم | النوع | الأعمدة والترتيب | الغرض |
|---|---|---|---|
| UQ_BidRevisionHistory_Bid_PreviousVersion | UNIQUE B-tree | (BidId ASC, PreviousBidVersion ASC) | منع تكرار إصدار المراجعة، وجلب تاريخ العرض مرتباً حسب تسلسل الإصدارات |

- هذا هو الفهرس الوحيد المعتمد لهذا الجدول في v1.
- لا ينشأ فهرس منفصل على BidId؛ لأن BidId هو البادئة الأولى للفهرس المركب.
- لا ينشأ فهرس GIN على ChangedFields؛ لا توجد حالياً حاجة مثبتة لاستعلامات بحث داخل JSONB.
- لا ينشأ فهرس على ActorUserId أو ChangedAtUtc قبل إثبات حاجة استعلامية فعلية.
- لا يضاف فهرس جزئي؛ كل سجل مراجعة محفوظ يجب أن يشارك في تسلسل التاريخ.

## 5. العلاقات وملكية البيانات

| الطرف الأول | الطرف الثاني | الكاردينالية | نوع العلاقة | FK فيزيائي؟ | القاعدة |
|---|---|---:|---|---|---|
| Bids | BidRevisionHistory | 1:N | فيزيائية | نعم | BidId FK داخلي مع ON DELETE RESTRICT؛ كل مراجعة تخص Bid واحداً |
| UserManagement.User | BidRevisionHistory | 1:N | منطقية | لا | ActorUserId مرجع منطقي؛ لا Cross-Schema FK ولا نسخة من بيانات المستخدم |

- لا توجد علاقة M:N في هذا التصميم.
- لا ينشأ FK من BidRevisionHistory إلى UserManagement وفق DB-ARCH-001 ومنع Cross-Module FKs.
- لا ينشأ سجل مراجعة من دون Bid موجود.
- لا يحذف Bid حذفاً فيزيائياً إذا كان له تاريخ مراجعات؛ ON DELETE RESTRICT يحمي التاريخ.

## 6. ActorUserId وصلاحية المنفذ

- ActorUserId هو UserId للمستخدم الذي نفذ تعديل العرض، وليس ProviderAccountId مالك العرض.
- وفق BR-221، يقتصر التنفيذ في v1 على مالك الحساب؛ يجب أن يتحقق Backend من أن المستخدم المنفذ هو مالك الحساب المرتبط بـBids.ProviderAccountId وأنه مخول بتعديل العرض.
- لا يعني ذلك أن ActorUserId يساوي ProviderAccountId؛ فهما معرفان من نطاقين مختلفين.
- يظل التصميم جاهزاً لتفويض موظفي الحساب في v2 دون إضافة أعمدة أو تغيير بنية سجل المراجعة؛ عند تفعيل ذلك تتوسع قواعد التفويض والتحقق فقط وفق عقد UserManagement المعتمد.
- لا يخزن الجدول ActorName أو ActorRole أو نسخة من ملف المستخدم.

## 7. قواعد الإصدار والتحديث الذري

عند تعديل محتوى Bid بنجاح:

1. يتحقق Backend من أن Bid موجود، وأن Status = Pending، وأن دورة المنافسة ما زالت مفتوحة، وأن الحمولة لم تصل إلى Awarded، وأن جميع شروط التعديل مستوفاة.
2. يتحقق من ExpectedBidVersion المرسل من العميل ومطابقته للإصدار الحالي.
3. يتحقق من أن ActorUserId هو مالك الحساب في v1 وفق BR-221.
4. يقرأ السعر والحقول التجارية الحالية التي سيجري تعديلها.
5. ينشئ سجل مراجعة واحداً يحتوي PreviousBidVersion وNewBidVersion والسعرين وChangedFields وChangeReason وActorUserId وChangedAtUtc.
6. يحدث سجل Bids نفسه، ويرفع BidVersion بمقدار واحد، ويرفع ConcurrencyVersion بمقدار واحد، ويحدث LastModifiedAtUtc وUpdatedAtUtc وفق DB-PH03-001.
7. ينفذ جميع الخطوات في معاملة PostgreSQL ذرية واحدة؛ إما أن ينجح تحديث Bids وإدراج سجل المراجعة معاً، أو يحدث Rollback لكليهما.

### 7.1 Append-Only

- سجلات BidRevisionHistory غير قابلة للتعديل أو الحذف عبر مسارات التطبيق الاعتيادية.
- لا يحدث تصحيح صامت لسجل تاريخي؛ أي معالجة استثنائية تخضع لمسار حوكمة وتدقيق مستقل ولا تغير قاعدة Append-Only التشغيلية.
- لا تستخدم ON DELETE CASCADE؛ الحذف الفيزيائي للعرض ممنوع إذا كان له سجل مراجعات.

### 7.2 التزامن

- يستخدم Bid.ConcurrencyVersion كرمز تزامن وفق DB-PH03-001.
- يستخدم BidVersion لتسلسل تعديلات المحتوى التجاري.
- قيد UNIQUE(BidId, PreviousBidVersion) حاجز إضافي ضد تكرار المراجعة، لكنه لا يحل محل التحقق من ExpectedBidVersion أو معاملة التحديث الذرية.
- عند تعارض النسخة أو السباق، لا يحفظ أي جزء من العملية، وتعود استجابة تعارض مناسبة وفق عقد API؛ لا تنشأ مراجعة يتيمة ولا يتغير Bid.

## 8. قواعد الرؤية والخصوصية

وفق BR-105:

| صاحب الطلب | ما يمكنه رؤيته |
|---|---|
| مقدم العرض/مالك الحساب | كامل سجل مراجعات عروض حسابه المصرح له بها، بما في ذلك الإصدارات والأسعار السابقة واللاحقة وحقول التغيير |
| Admin | سجل المراجعات لأغراض التدقيق ضمن صلاحياته |
| SuperAdmin | سجل المراجعات لأغراض التدقيق ضمن صلاحياته |
| الشاحن | أحدث نسخة Bid الحالية فقط، وشارة «مُعدّل» والتوقيت/المعلومة المسموح بها؛ لا يرى BidRevisionHistory ولا السعر السابق ولا تفاصيل الإصدارات السابقة |

- يجب تطبيق المنع في Backend/API authorization وDTO/query projection؛ لا يكفي إخفاء عناصر الواجهة.
- لا يعاد سجل BidRevisionHistory ولا PreviousOfferedAmount ولا NewOfferedAmount التاريخي للشاحن.
- لا تستنتج صلاحية FinanceAdmin أو أي دور آخر غير منصوص عليه في BR-105.

## 9. سيناريو تشغيلي معتمد

لدى ناقل عرض Pending بسعر 1500.0000 وإصدار BidVersion = 1 وConcurrencyVersion = 1. يخفض السعر إلى 1400.0000 ويضيف توضيحاً في Notes، دون إدخال ChangeReason.

بعد نجاح المعاملة:

**Bids**
- BidVersion = 2.
- ConcurrencyVersion = 2.
- OfferedAmount = 1400.0000.
- Notes = القيمة الجديدة.
- LastModifiedAtUtc وUpdatedAtUtc يعكسان وقت التعديل.

**BidRevisionHistory**
- PreviousBidVersion = 1.
- NewBidVersion = 2.
- PreviousOfferedAmount = 1500.0000.
- NewOfferedAmount = 1400.0000.
- ChangedFields يحتوي Notes فقط مع OldValue وNewValue.
- ChangeReason = NULL.
- ActorUserId = المستخدم المالك المنفذ.
- ChangedAtUtc = وقت نجاح التعديل UTC.

يرى مقدم العرض سجل المراجعات وفق الصلاحية، ويراه Admin/SuperAdmin للتدقيق وفق التفويض. أما الشاحن فيرى Bid بالإصدار 2 والسعر الحالي وشارة «مُعدّل» فقط، ولا يرى سجل المراجعات أو السعر السابق.

## 10. مواءمة اختبارات القبول

- يحدث TC-37 ليعبر عن اشتقاق RevisionNumber من PreviousBidVersion، لا عن عمود مستقل.
- عند أول تعديل: PreviousBidVersion = 1 وNewBidVersion = 2، وتكون RevisionNumber المعروضة في نموذج القراءة = PreviousBidVersion عند الحاجة.
- تغطي اختبارات القبول على الأقل:
  1. تعديل السعر فقط مع ChangedFields = NULL.
  2. تعديل Notes فقط مع السعرين متساويين وChangedFields يتضمن Notes.
  3. تعديل السعر وNotes معاً في سجل مراجعة واحد.
  4. غياب ChangeReason وحفظ NULL.
  5. رفض PreviousBidVersion غير الموجب أو NewBidVersion غير المساوي للسابق + 1.
  6. رفض السعر السابق أو الجديد غير الموجب.
  7. رفض ChangedFields بمفتاح غير مسموح أو قيمة ليست JSON object.
  8. رفض ChangedFields الفارغ عندما لا يتغير السعر.
  9. التحقق من بنية OldValue/NewValue واختلافهما في Backend/Domain.
  10. رفض ActorUserId غير المالك في v1.
  11. إثبات الذرية: فشل إدراج المراجعة لا يغير Bids، وفشل تحديث Bids لا يترك مراجعة.
  12. سباق تعديلين على BidVersion نفسها؛ تنجح عملية واحدة فقط.
  13. رفض حذف Bids عند وجود مراجعات بسبب ON DELETE RESTRICT.
  14. رفض تحديث/حذف سجل مراجعة عبر المسارات الاعتيادية.
  15. رؤية مقدم العرض وAdmin/SuperAdmin، وعدم كشف التاريخ أو السعر السابق للشاحن.
- يظل TC-86..92 متوافقاً مع قواعد التزامن والرؤية والسباقات في كتاب الدورة؛ وتراجع تفاصيل كل اختبار عند توحيد حزمة اختبارات PH03.

## 11. توافق ASP.NET Core وEF Core وNpgsql

| PostgreSQL | CLR / EF Core |
|---|---|
| uuid | Guid |
| integer | int |
| numeric(20,4) | decimal مع HasPrecision(20,4) |
| jsonb | JsonDocument/JsonElement أو نموذج مضبوط عبر ValueConverter/JSON mapping المتوافق مع إصدار Npgsql |
| text | string |
| timestamp with time zone | DateTime UTC أو DateTimeOffset بصفر إزاحة وفق إصدار Npgsql |

إعدادات EF Core الأساسية:
- HasKey(x => x.BidRevisionHistoryId).
- HasOne(x => x.Bid).WithMany(x => x.Revisions).HasForeignKey(x => x.BidId).OnDelete(DeleteBehavior.Restrict).
- HasIndex(x => new { x.BidId, x.PreviousBidVersion }).IsUnique().
- Property(x => x.PreviousOfferedAmount).HasPrecision(20, 4).
- Property(x => x.NewOfferedAmount).HasPrecision(20, 4).
- Property(x => x.ChangedFields).HasColumnType("jsonb").
- Property(x => x.ChangedAtUtc).HasColumnType("timestamp with time zone").
- ActorUserId يبقى Guid مرجعاً منطقياً دون EF relationship/FK إلى موديول UserManagement.
- لا PostgreSQL ENUM؛ لا DDL أو Migration في هذه المرحلة.

## 12. القرارات المستبعدة صراحةً

لا تضاف إلى BidRevisionHistory:
- RevisionNumber كعمود مستقل؛ يستمد عند الحاجة من PreviousBidVersion.
- CurrencyCode أو نسخة من عملة الدورة؛ العملة من PublishingCycle.LoadCurrency.
- ProviderAccountId؛ يستخرج من Bids عند الحاجة.
- ActorName أو بيانات المستخدم الشخصية.
- LoadId أو PublishingCycleId؛ يستخرجان عبر Bids عند الحاجة.
- OfferedAmount داخل ChangedFields.
- Status أو ConcurrencyVersion أو BidVersion كحقول تغيير داخل ChangedFields.
- فهرس منفصل BidId أو GIN على ChangedFields دون حاجة استعلامية مثبتة.
- أي أعمدة خاصة بالحجز الفوري أو الترسية أو الضمان.

## 13. مراجعة القرار وما بعده

يعد DB-PH03-002 مكتملاً ومعتمداً من حيث الأعمدة العشرة والقيود والفهرس والعلاقات والحماية التاريخية والتزامن والرؤية واختبارات القبول. لا يعني ذلك اكتمال PH03 أو اعتماد إغلاق السوق؛ وقد اكتمل قرار الحجز الفوري لاحقاً في DB-PH03-003.

القرارات التالية:
- **DB-PH03-003 — مكتمل ومعتمد:** لا ينشأ جدول مستقل لمحاولات FixedPriceInstantBook في v1؛ يعتمد عقد Idempotency المشترك والحاجز الذري وسجل الترسية المملوك لـ PH04. راجع ملف القرار التفصيلي.
- **DB-PH03-004 — التالي:** تصميم إغلاق السوق وموعد BidClosingAtUtc، والإغلاق اليدوي/التلقائي، وحالات الدورة والعروض وربطها بالترسية.
- ثم مراجعة تكامل PH03 قبل الانتقال إلى PH04.

يبقى PR #23 بحالة Draft وغير مدمج حتى اكتمال تصميم المراحل التسع والمراجعة التكاملية. لا ينشأ DDL أو Migration الآن.

## 14. المراجع

- DB-PH03-001 — تصميم جدول Bids.
- سجل الكيانات المركزي — ENT-035 وENT-036.
- كتاب دورة حياة الحمولة: §5.10، BR-55، BR-57، BR-58، BR-59، BR-103، BR-104، BR-105، BR-221، TC-37، TC-86..92.
- DB-ARCH-001 — حدود ملكية الموديولات ومنع Cross-Module Foreign Keys.
