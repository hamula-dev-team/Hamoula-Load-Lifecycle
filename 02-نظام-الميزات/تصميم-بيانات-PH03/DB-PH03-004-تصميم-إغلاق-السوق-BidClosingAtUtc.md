# DB-PH03-004 — التصميم الفيزيائي لإغلاق السوق وموعد BidClosingAtUtc

- **المرحلة:** PH03 — السوق والعروض والمنافسة والحجز الفوري وإغلاق السوق.
- **الكيان:** PublishingCycle (ENT-029)؛ لا ينشأ كيان دورة موازٍ.
- **الجدول:** PublishingCycle — استكمال التصميم المعتمد في DB-PH01-092.
- **الحالة:** APPROVED — التصميم الفيزيائي وفق موافقة مالك المنتج بتاريخ 2026-12-12.
- **المنصة:** PostgreSQL + ASP.NET Core + EF Core + Npgsql.
- **النطاق:** موعد إغلاق OpenBidding، الإغلاق اليدوي والتلقائي، حالات الدورة، فهارس منع تعدد الدورات، التزامن مع Bids والترسية والحجز الفوري، وعقود الاختبار.
- **حدود التنفيذ:** توثيق فقط. لا DDL، لا EF Core Migrations، لا كود، ولا تقسيم PostgreSQL Schemas قبل اكتمال PH01–PH09 والمراجعة المركزية. *(ملاحظة حالة Git: تم دمج PR #23 في `main` عبر `9149bf5`، وتظل قيود عدم التنفيذ سارية).*

---

## 1. القرار التنفيذي

يعتمد التصميم توسيع جدول `PublishingCycle` من 13 إلى 17 عموداً، مع الإبقاء على الهوية والملكية القائمة. لا ينشأ جدول مستقل لنافذة المزايدة أو سجل إغلاق موازٍ.

القرارات المحورية:

1. `BidClosingAtUtc` هو الاسم الموحد لموعد انتهاء استقبال العروض في `OpenBidding`. أي ظهور سابق لـ`BiddingDeadlineUtc` في اختبارات أو إحالات يعد اسماً تاريخياً يحتاج توحيداً إلى `BidClosingAtUtc`، ولا يمثل عموداً ثانياً.
2. `PickupWindowStartUtc` نسخة تشغيلية ثابتة من موعد بداية نافذة التحميل في Load/بيانات الجدول الزمني داخل Snapshot، لتكون متاحة مباشرة في فحص الموعد دون استخراج JSON.
3. `ClosedAtUtc` يسجل وقت انتقال الدورة إلى حالة إغلاق نهائية مما حُسم حالياً.
4. `ConcurrencyVersion` رمز تزامن لانتقالات صف الدورة، وليس عداداً يزداد مع كل تعديل عرض.
5. العروض تُقدم وتُعدل بقفل `SELECT ... FOR SHARE` على PublishingCycle أولاً، ثم قفل صف Bid عند وجوده؛ يمنع ذلك اختناق جميع الناقلين على تحديث حصري متكرر لصف الدورة.
6. يستخدم `clock_timestamp()` للفحص الحاسم بعد الحصول على القفل. يمكن استخدام `statement_timestamp()` أو `now()` للبحث الأولي المدعوم بالفهرس فقط.
7. لا يحدث تحديث جماعي لصفوف Bids عند إغلاق الدورة؛ تبقى العروض ومراجعاتها محفوظة للقراءة والتاريخ.
8. يمتلك `PublishingCycle.Status` دورة حياة مستقلة عن `Loads.Status`؛ لا يعاد استخدام حالة الحمولة لتغيير تاريخ دورة نشر سابقة عند إعادة النشر.
9. حالات الدورة غير النهائية هي `Active` و`Suspended`، وكلتاهما تتطلب `ClosedAtUtc IS NULL`.
10. الحالات النهائية المعتمدة هي `BiddingExpired` و`BiddingClosed` و`Awarded` و`AdminClosed` و`Superseded`، وكلها تتطلب `ClosedAtUtc IS NOT NULL`.
11. لا تضيف هذه القيم أي حالات جديدة إلى `Loads.Status`؛ تظل حالة الحمولة مستقلة وفق DEC-BE-001 §9.1.

## 2. الأعمدة الكاملة — 17 عموداً

الجدول التالي يجمع الأعمدة الثلاثة عشر المعتمدة في DB-PH01-092 مع أربعة أعمدة إضافية معتمدة هنا.

| # | العمود | PostgreSQL Type | Nullability | المعنى والقاعدة |
|---:|---|---|---|---|
| 1 | PublishingCycleId | uuid | NOT NULL | PK؛ معرف الدورة |
| 2 | LoadId | uuid | NOT NULL | مرجع الحمولة المالكة؛ FK وفق حد الملكية المعتمد |
| 3 | CycleNumber | integer | NOT NULL | رقم متزايد لكل حمولة؛ يبدأ من 1 |
| 4 | Status | text | NOT NULL | حالة دورة النشر المستقلة عن Loads.Status؛ القيم السبع المعتمدة موضحة في القسم 3.3؛ text مع CHECK شامل للقيم المعتمدة عند التنفيذ، لا Native ENUM |
| 5 | PublishedAtUtc | timestamptz | NOT NULL | وقت النشر الفعلي UTC |
| 6 | CreatedAtUtc | timestamptz | NOT NULL | وقت إنشاء سجل الدورة UTC |
| 7 | PricingMode | text | NOT NULL | OpenBidding أو FixedPriceInstantBook |
| 8 | FixedPrice | numeric(20,4) | NULL | الأجرة الثابتة لمسار FixedPriceInstantBook وفق القيود السابقة |
| 9 | IndicativeBudget | numeric(20,4) | NULL | الميزانية الاسترشادية لمسار OpenBidding وفق القيود السابقة |
| 10 | LoadCurrency | text | NOT NULL | رمز عملة الدورة؛ لا يكرر في Bids |
| 11 | Audience | text | NOT NULL | جمهور الدورة؛ ثابت كما اعتمد في PH02 |
| 12 | DistributionScope | text | NULL | نطاق توزيع Outbound وفق DB-PH01-092 |
| 13 | TransitionAtUtc | timestamptz | NULL | وقت انتقال نطاق التوزيع وفق القواعد السابقة |
| 14 | PickupWindowStartUtc | timestamptz | NOT NULL | نسخة تشغيلية ثابتة من موعد بداية التحميل المعتمد عند النشر؛ مصدرها Load schedule وتطابق SnapshotData.schedule |
| 15 | BidClosingAtUtc | timestamptz | NULL | موعد إغلاق استقبال العروض لمسار OpenBidding فقط؛ NULL في FixedPriceInstantBook |
| 16 | ClosedAtUtc | timestamptz | NULL | وقت إغلاق الدورة؛ يظل NULL في Active وSuspended، ويكون NOT NULL في الحالات النهائية المحددة في CHECK الحالي |
| 17 | ConcurrencyVersion | integer | NOT NULL | يبدأ من 1؛ يزداد عند انتقال حالة الدورة أو أي تحديث مباشر معتمد لصف PublishingCycle، ولا يزداد مع تعديل/تقديم Bid |

### 2.1 قواعد إنشاء القيم

- تُنشأ `PickupWindowStartUtc` من القيمة المعتمدة في Load عند إنشاء الدورة، وتثبت مع Snapshot في المعاملة نفسها.
- في `OpenBidding` يجب أن يكون `BidClosingAtUtc` محدداً بعد النشر وقبل بداية نافذة التحميل.
- في `FixedPriceInstantBook` يكون `BidClosingAtUtc = NULL`؛ الحجز الفوري لا يستخدم نافذة عروض.
- يبدأ `ClosedAtUtc = NULL` و`ConcurrencyVersion = 1`.
- لا يسمح بتعديل `PickupWindowStartUtc` أو `BidClosingAtUtc` بعد النشر على نحو يغير شروط الدورة التاريخية. أي دورة جديدة تنشأ وفق بوابة PH02 تأخذ نسخة جديدة من إعدادات Load.
- كل الأوقات UTC محفوظة في PostgreSQL كـ`timestamptz`.

## 3. المفاتيح والقيود

### 3.1 المفاتيح والقيود القائمة التي تبقى

- `PK_PublishingCycle (PublishingCycleId)`.
- `UQ_PublishingCycle_Load_CycleNumber UNIQUE (LoadId, CycleNumber)`.
- `CK_PublishingCycle_CycleNumber_Positive CHECK (CycleNumber >= 1)`.
- قيود PricingMode وFixedPrice وIndicativeBudget وLoadCurrency وAudience وDistributionScope كما هي في DB-PH01-092.
- لا يضاف Cross-Schema FK من PublishingCycle إلى Bids أو Finance أو UserManagement.

### 3.2 القيود الجديدة/المعدلة

**أ. قيد موعد المزايدة حسب PricingMode — جديد**

اسم مقترح: `CK_PublishingCycle_BidClosingAtUtc_ByPricingMode`.

**القاعدة المنطقية للقيد:**
- عندما تكون `PricingMode = 'OpenBidding'`، يجب أن يكون `BidClosingAtUtc` غير NULL، وأكبر من `PublishedAtUtc`، وأصغر من `PickupWindowStartUtc`.
- عندما تكون `PricingMode = 'FixedPriceInstantBook'`، يجب أن يكون `BidClosingAtUtc = NULL`.

وجود `PricingMode` كعمود صريح في PublishingCycle مؤكد في DB-PH01-092؛ أما `PickupWindowStartUtc` فيضاف هنا صراحةً حتى لا يعتمد CHECK على JSON أو JOIN. ويظل التحقق من اكتمال موعد التحميل وصحة مصدره ضمن Backend وبوابة النشر.

**ب. قيد ClosedAtUtc حسب حالة الدورة — جديد**

اسم مقترح: `CK_PublishingCycle_ClosedAtUtc_ByStatus`.

**القاعدة المنطقية للقيد:**
- إذا كانت `Status` تساوي `Active` أو `Suspended`، فيجب أن يكون `ClosedAtUtc = NULL`.
- إذا كانت `Status` تساوي `BiddingExpired` أو `BiddingClosed` أو `Awarded` أو `AdminClosed` أو `Superseded`، فيجب أن يكون `ClosedAtUtc` غير NULL.
- يجب أن تنتمي `Status` إلى مصفوفة الحالات المعتمدة في القسم 3.3؛ ولا تمثل هذه القيم حالات جديدة في `Loads.Status`.

القيم `Active` و`Suspended` تتطلب `ClosedAtUtc IS NULL`. القيم النهائية الخمس `BiddingExpired` و`BiddingClosed` و`Awarded` و`AdminClosed` و`Superseded` تتطلب `ClosedAtUtc IS NOT NULL`. `Awarded` نتيجة ترسية يملكها PH04، و`AdminClosed` و`Superseded` حالتا دورة نشر فقط؛ ولا تضيف أي منها قيمة إلى `Loads.Status`.

**ج. قيد زمن الإغلاق — جديد**

اسم مقترح: `CK_PublishingCycle_ClosedAtUtc_NotBeforePublished`.

**القاعدة المنطقية للقيد:** إما أن يكون `ClosedAtUtc = NULL`، أو أن يكون `ClosedAtUtc >= PublishedAtUtc`.

**د. قيد ConcurrencyVersion الموجب — جديد**

اسم مقترح: `CK_PublishingCycle_ConcurrencyVersion_Positive`.

**القاعدة المنطقية للقيد:** يجب أن تكون قيمة `ConcurrencyVersion` أكبر من أو تساوي 1.

### 3.3 مصفوفة PublishingCycle.Status المعتمدة

اعتمد مالك المنتج دورة حياة مستقلة تماماً عن `Loads.Status`، حفاظاً على تاريخ كل دورة نشر وعدم تغيير حالة الدورة السابقة عند إعادة النشر.

| القيمة | التصنيف | ClosedAtUtc | سبب/مالك الانتقال |
|---|---|---|---|
| `Active` | غير نهائية | NULL | دورة منشورة تستقبل العمليات وفق PricingMode |
| `Suspended` | غير نهائية | NULL | تعليق دورة النشر وفق PH02-F04 أو أسباب التعليق النشطة |
| `BiddingExpired` | نهائية | NOT NULL | انتهاء الموعد تلقائياً دون ترسية؛ BR-26 |
| `BiddingClosed` | نهائية | NOT NULL | إغلاق يدوي من مالك الحمولة قبل الموعد؛ BR-27 |
| `Awarded` | نهائية | NOT NULL | إغلاق الدورة بالترسية الموحدة التي يملكها PH04 |
| `AdminClosed` | نهائية | NOT NULL | إغلاق إداري استثنائي لحمولة Outbound قبل Awarded؛ BR-109–BR-110 |
| `Superseded` | نهائية | NOT NULL | إغلاق الدورة السابقة/المعلقة بسبب Material Edit وإنشاء دورة نشر جديدة؛ DEC-BE-001 §5.14 |

هذه القيم تخص `PublishingCycle.Status` حصراً. لا تضيف حالات إلى `Loads.Status` ولا تستبدل مصفوفتها المستقلة المحكومة بـDEC-BE-001 §9.1. عند إعادة النشر بعد دورة منتهية، تبقى الدورة القديمة في حالتها النهائية و`ClosedAtUtc` الأصلي، وتعود الحمولة إلى `Loads.Status = Published` مع إنشاء دورة جديدة `Active` و`CycleNumber` تالٍ.

### 3.4 حدود المصفوفة

- لا توجد حالة `PendingEscrow` في `PublishingCycle.Status`؛ بعد `Awarded` تكون الدورة نهائية وتظل مهلة الضمان ضمن PH05 دون إضافة حالة وسيطة للدورة.
- لا يغير `PaymentTimeout` حالة الدورة `Awarded` إلى `PaymentExpired`؛ `PaymentExpired` حالة حمولة وفق DEC-BE-001 §5.16 و§9.1، وتظل دورة الترسية السابقة محفوظة `Awarded`.
- `AdminClosed` لا يساوي `BiddingClosed`: الأول إغلاق إداري استثنائي لـOutbound، والثاني إغلاق يدوي من مالك الحمولة.
- `Superseded` لا يساوي `BiddingClosed` أو `BiddingExpired`؛ إنه إغلاق استبدال بسبب Material Edit.

## 4. الفهارس

### 4.1 الفهارس القائمة

- `UQ_PublishingCycle_Load_CycleNumber` على `(LoadId, CycleNumber)`.
- `IX_PublishingCycle_Status_Audience` على `(Status, Audience)`.
- أي فهارس أخرى معتمدة سابقاً تبقى دون تغيير.

### 4.2 الفهرس الفريد الجزئي المعدل لمنع أكثر من دورة غير نهائية

اسم: `UX_PublishingCycle_OneNonTerminalPerLoad`.

**تعريف الفهرس:** فهرس فريد على `PublishingCycle(LoadId)`، ويطبق فقط عندما تكون `Status` إحدى القيمتين `Active` أو `Suspended`.

يغطي الفهرس حالتي `Active` و`Suspended` معاً؛ فلا يمكن إنشاء دورة أخرى للحمولة نفسها أثناء وجود دورة نشطة أو معلقة. عند الإغلاق النهائي تصبح الدورة خارج Predicate، وتظل قيود CycleNumber والتاريخ محفوظة. لا يفترض الفهرس أن حالة Active وحدها هي الحالة الحاجزة.

### 4.3 فهرس المجدول

اسم: `IX_PublishingCycle_DueForBidClosing`.

**تعريف الفهرس:** فهرس على `PublishingCycle(BidClosingAtUtc, PublishingCycleId)`، ويطبق فقط عندما تكون `Status = 'Active'` و`BidClosingAtUtc` غير NULL.

يخدم التقاط الدورات النشطة التي حان موعد إغلاقها. لا تدخل الدورات Suspended في هذا الفهرس؛ تعالج محاولة استئنافها بفحص الموعد الحاسم.

## 5. علاقات البيانات وملكية الجداول

| الطرف الأول | الطرف الثاني | الكاردينالية | نوع العلاقة | FK فيزيائي؟ | القاعدة |
|---|---|---:|---|---|---|
| Load | PublishingCycle | 1:N | داخل Load/Publishing boundary | وفق DB-ARCH-001 وحدود المخطط | دورة واحدة أو أكثر تاريخياً لكل حمولة |
| PublishingCycle | PublishingSnapshot | 1:1 | داخل Load/Publishing | نعم، PublishingSnapshot.PublishingCycleId PK/FK، ON DELETE RESTRICT | لقطة واحدة ثابتة لكل دورة |
| PublishingCycle | PublishingCycleAttachment | 1:N | تاريخي | وفق قرار PH01 وملكية الجداول | مرفقات الدورة المثبتة لا تتغير |
| PublishingCycle | Bids | 1:N | عبر حدود الموديولات | لا | PublishingCycleId مرجع منطقي في Bids؛ Backend ينسق العقد |
| PublishingCycle | BidRevisionHistory | 1:N عبر Bids | عبر حدود الموديولات | لا Cross-Module FK | المراجعات تتبع Bid وتحفظ Append-Only |
| PublishingCycle | AdminAuditLog | 1:N | سجل مشترك/إداري | لا Cross-Module FK | تفاصيل المنفذ والسبب للإغلاق الإداري تحفظ في السجل المشترك |

**حدود الملكية:** PublishingCycle جزء من Load/Publishing domain؛ Bids وBidRevisionHistory ضمن OffersAgreements؛ الترسية ضمن PH04؛ الضمان وLedger ضمن Finance/PH05. لا تنشأ جداول موازية ولا Cross-Schema FKs أو كتابة غير منضبطة بين الموديولات.

## 6. قواعد دورة حياة الدورة والإغلاق

### 6.1 حالات التشغيل والإغلاق

| الحالة | المعنى | ClosedAtUtc | تدخل الفهرس الجزئي؟ |
|---|---|---|---|
| Active | دورة منشورة تستقبل العمليات وفق PricingMode | NULL | نعم |
| Suspended | دورة معلقة وفق PH02؛ لا تستقبل تقديم/تعديل العروض أو الحجز | NULL | نعم |
| BiddingExpired | انتهاء تلقائي دون ترسية | NOT NULL | لا |
| BiddingClosed | إغلاق يدوي من مالك الحمولة | NOT NULL | لا |
| Awarded | إغلاق المنافسة بالترسية الموحدة PH04 | NOT NULL | لا |
| AdminClosed | إغلاق إداري استثنائي لـOutbound | NOT NULL | لا |
| Superseded | استبدال الدورة بسبب Material Edit | NOT NULL | لا |

هذه هي المصفوفة المعتمدة لـ`PublishingCycle.Status`، ولا تمثل مصفوفة `Loads.Status`.

### 6.2 الإغلاق اليدوي بواسطة Shipper

- يستطيع الشاحن إغلاق مزايدة OpenBidding يدوياً قبل `BidClosingAtUtc` وفق الصلاحية وقواعد دورة الحياة.
- ينفذ الانتقال إلى `BiddingClosed` ويضبط `ClosedAtUtc` في معاملة ذرية على صف PublishingCycle.
- يعاد التحقق من `Status = 'Active'` ومن أن وقت الإغلاق لم يحن باستخدام `clock_timestamp()` بعد الحصول على قفل الصف.
- إذا كان الموعد قد انقضى بالفعل، لا يسجل النظام إغلاقاً يدوياً متأخراً على أنه إغلاق مبكر؛ يوجه المسار إلى حسم الانتهاء وفق قواعد الحالة.
- تبقى Bids وBidRevisionHistory محفوظة للقراءة والتاريخ؛ لا يحدث تحديث جماعي لصفوف Bids.
- إعادة النشر ليست إعادة فتح للدورة المغلقة؛ تتم عبر بوابة PH02 وإنشاء PublishingCycle جديدة برقم دورة تالٍ.

### 6.3 الإغلاق التلقائي بواسطة المجدول

1. يبدأ المجدول باستعلام أولي عن الدورات `Active` التي `BidClosingAtUtc <= statement_timestamp()` أو باستخدام `now()` في مرحلة البحث الأولي المدعومة بالفهرس.
2. يلتقط الصفوف على دفعات باستخدام `FOR UPDATE SKIP LOCKED` حتى لا يعالج أكثر من عامل الصف نفسه، ولا يحتجز دفعة ضخمة من الصفوف.
3. بعد الحصول على قفل الصف، يعيد التحقق من الحالة والموعد باستخدام `clock_timestamp()`؛ لأن `now()` في PostgreSQL ثابت عند بداية المعاملة ولا يعكس مرور الوقت أثناء انتظار القفل.
4. إذا بقيت الدورة `Active` وحان الموعد، يحولها إلى `BiddingExpired`، ويضبط `ClosedAtUtc` إلى الوقت الحاسم، ويزيد `ConcurrencyVersion`.
5. إذا تغيرت الحالة قبل الحسم أو لم يعد الموعد مستحقاً، يتجاوز الصف دون كتابة.
6. لا ينفذ المجدول تحديثاً جماعياً على Bids ولا ينشئ مراجعات Bid اصطناعية.

### 6.4 التعليق والاستئناف — PH02-F04

- عند تعليق دورة تصبح `Suspended` و`ClosedAtUtc = NULL`، وتبقى حاجزة لإنشاء دورة جديدة عبر الفهرس الجزئي.
- لا تستقبل الدورة المعلقة عروضاً جديدة أو تعديلات عروض أو قبولاً أو حجزاً فورياً.
- الاستثناء الوظيفي الموثق في PH02-F04: يجوز لمقدم العرض سحب عرضه المعلق إلى `Withdrawn` أثناء التعليق؛ لا يعد السحب إعادة فتح للسوق ولا يغير `ClosedAtUtc`.
- عند محاولة Resume، يفحص Backend `BidClosingAtUtc` بعد الحصول على القفل باستخدام `clock_timestamp()`.
- إذا لم يحن الموعد وكانت شروط PH02-F04 مستوفاة، يمكن استئنافها إلى `Active` وتظل `ClosedAtUtc = NULL`.
- إذا انتهى الموعد أثناء التعليق، يرفض الاستئناف إلى Active، وتحول الدورة إلى `BiddingExpired` مع ضبط `ClosedAtUtc`. لا يعاد فتح السوق بعد انتهاء الموعد.
- لا يحدث تحديث جماعي للعروض عند التعليق أو الاستئناف أو الانتهاء.

### 6.5 الإغلاق الإداري لحمولات Outbound

- ينطبق الإغلاق الإداري الاستثنائي على حمولة `Outbound` المنشورة التي لم تصل إلى `Awarded` فقط، وفق `BR-109` و`BR-110`.
- حدود الأدوار صريحة: `Admin` للأسباب التشغيلية أو مخالفات النشر؛ `SuperAdmin` لجميع الحالات المسموح بها قبل `Awarded`؛ `FinanceAdmin` لسبب مالي صريح فقط. لا تنشأ أدوار إدارية جديدة.
- يجب أن يكون سبب الإغلاق موثقاً وإلزامياً، وأن يتحقق Backend من نوع الحمولة والمرحلة والسبب وصلاحية الدور قبل أي انتقال.
- يسجل `AdminAuditLog` المشترك هوية المنفذ ودوره والسبب والتوقيت وتصنيف الإجراء. لا تضاف `ClosedByUserId` أو `ClosureReason` إلى `PublishingCycle`.
- وفق `BR-110`، يُشعَر شريك النقل المنشئ وجميع المتقدمين بالعروض عبر منظومة الإشعارات المشتركة (`Communication`/Notification Log). لا ينشأ جدول إشعارات أو سجل مستلمين موازٍ داخل `PublishingCycle`، ولا تنفذ نداءات إرسال خارجية داخل معاملة قفل الدورة.
- الإغلاق الإداري ينهي دورة السوق الحالية ولا يحذف الحمولة ولا يعيدها إلى السوق تلقائياً، ولا ينشئ دورة جديدة عند رفض محاولة النشر. يظل النشر ممنوعاً ما دام سبب الإغلاق أو التعليق أو `LoadHold` النشط قائماً؛ وبعد زوال السبب يستطيع مالك حساب شريك النقل طلب إعادة النشر صراحةً عبر بوابة PH02 بدورة جديدة.
- الإغلاق الإداري مستقل عن `Admin Hold` (`LoadHolds`) وليس ترسية ولا قبولاً لأي عرض ولا إنهاءً نهائياً بعد `Awarded`.
- لا يحدد هذا القرار اسم قيمة `PublishingCycle.Status` النهائية الخاصة بالإغلاق الإداري؛ تبقى تسمية الحالة وتمثيل `ClosedAtUtc` لها مفتوحين إلى حين حسم مصفوفة الحالات وفق DEC-BE-001 §9.2.
- عند غياب السبب أو الصلاحية أو عدم انطباق شرط Outbound/المرحلة، يرفض الطلب دون تعديل الدورة أو إنشاء دورة جديدة.

## 7. التزامن مع تقديم وتعديل Bids والترسية

### 7.1 قفل تقديم/تعديل العرض

تعتمد جميع عمليات تقديم العرض أو تعديله في OpenBidding النمط التالي داخل معاملة PostgreSQL قصيرة:

1. الحصول على صف PublishingCycle باستخدام `SELECT ... FOR SHARE`.
2. فحص `Status = 'Active'` و`PricingMode = 'OpenBidding'` و`BidClosingAtUtc` في SQL بعد الحصول على القفل.
3. تنفيذ الفحص الحاسم للموعد باستخدام `clock_timestamp()`، مع اشتراط أن يكون الوقت الحالي أصغر من `BidClosingAtUtc`.
4. بعد ذلك فقط، قفل صف Bid المستهدف عند التعديل باستخدام قفل الصف المناسب، ثم التحقق من ملكية العرض ونسخته وحالته.
5. إدراج/تعديل Bid، وإدراج BidRevisionHistory عند انطباق تعديل المحتوى، ثم Commit.

**ترتيب الأقفال الحتمي:** `PublishingCycle FOR SHARE` أولاً، ثم صف `Bid` ثانياً. يجب أن تلتزم به جميع مسارات PH03/PH04 التي تحتاج القفلين؛ لا يجوز لمسار أن يقفل Bid أولاً ثم ينتظر PublishingCycle. هذا الترتيب يقلل مخاطر Deadlocks ويجعل نقطة التنافس واضحة.

- لا تنفذ أي نداءات HTTP خارجية أو استدعاءات شبكية أو انتظار خدمة خارجية داخل هذه المعاملة.
- تنفذ الفحوص التي تتطلب UserManagement أو TransportResources قبل المعاملة أو عبر بيانات محلية/عقود مثبتة، ثم يعاد التحقق من الحقائق الحرجة القابلة للتغير داخل المعاملة حيث يلزم.
- `FOR SHARE` يسمح لعدة عمليات تقديم/تعديل عروض بالتوازي على الدورة نفسها، لكنه يتعارض مع قفل الإغلاق/الترسية الذي يحتاج إلى تعديل صف PublishingCycle.
- لا تزيد `PublishingCycle.ConcurrencyVersion` مع كل Bid؛ فهذا يحول صف الدورة إلى نقطة كتابة حصرية ويخلق اختناقاً لجميع الناقلين.
- يظل `Bids.ConcurrencyVersion` و`BidVersion` قائمين وفق DB-PH03-001، ويظل سجل المراجعات Append-Only وفق DB-PH03-002.

### 7.2 حسم سباق الموعد

- أي تقديم أو تعديل يصل إلى نقطة التحقق الحاسمة بعد `BidClosingAtUtc` يرفض فوراً، حتى لو لم يعمل المجدول بعد وما زالت Status تساوي Active.
- لا يعتمد Backend على المجدول لإيقاف استقبال العروض؛ المجدول يغير الحالة ويغلق الدورة تاريخياً، أما شرط الوقت فيفرضه مسار الكتابة نفسه.
- إذا حصلت معاملة تقديم/تعديل على قفل SHARE وفحصت الوقت قبل الموعد، فإنها تنهي كتابتها القصيرة وتحرر القفل؛ بعدها يستطيع الإغلاق أو الترسية الحصول على القفل الحصري. لا يسمح ببدء كتابة جديدة بعد الموعد.
- أي تعارض في نسخة Bid يعالج وفق ConcurrencyVersion/ExpectedBidVersion في DB-PH03-001، ولا يسمح بالكتابة الصامتة.

### 7.3 سباق الإغلاق اليدوي/التلقائي/الترسية

- تتطلب عمليات إغلاق الدورة أو انتقالها إلى Awarded تحديثاً شرطياً لصف PublishingCycle، مع التحقق من الحالة والنسخة الحالية وزيادة `ConcurrencyVersion`.
- يجب أن يتم قفل PublishingCycle قبل قفل Bid أو سجل الترسية عند الحاجة إلى الاثنين، وفق ترتيب الأقفال الحتمي أعلاه.
- الإغلاق اليدوي يشترط الحالة النشطة وشرط الموعد المناسب، والإغلاق التلقائي يشترط `BidClosingAtUtc <= clock_timestamp()` بعد القفل.
- الترسية الموحدة مملوكة لـPH04؛ يجب أن تتنافس على صف PublishingCycle نفسه، وألا تنشئ مساراً موازياً أو تتجاوز شرط حالة الدورة والموعد.
- أول انتقال صالح يحصل على قفل/تحديث الصف ويثبت النتيجة؛ العمليات المتعارضة تعيد قراءة الحالة الجديدة ثم ترفض أو تعيد نتيجة متوافقة مع عقد العملية.
- لا يسمح بترسية بعد BiddingClosed أو BiddingExpired، ولا بإغلاق دورة سبق أن انتقلت إلى Awarded.
- لا ينفذ أي من هذه المسارات تحديثاً جماعياً لجدول Bids.

## 8. علاقات PH03/PH04/PH05/PH06

| المرحلة | المسؤولية |
|---|---|
| PH03 | استقبال وتعديل عروض OpenBidding، قبول/رفض الحجز الفوري وفق DB-PH03-003، فرض BidClosingAtUtc، الإغلاق اليدوي/التلقائي، وحفظ تاريخ Bids |
| PH04 | المالك الوحيد للترسية الموحدة لمساري OpenBidding وFixedPriceInstantBook؛ ينشئ سجل الترسية ويثبت الفائز والسعر والعملة وشروط الالتزام ويغلق المنافسة إلى Awarded |
| PH05 | بعد Awarded، يفرض 100% Escrow Hold وAtomic Balance Re-Verification وLedger Commit قبل DeadlineAtUtc؛ عند فشل المهلة يطبق PaymentTimeout/PaymentExpired وفق DEC-BE-001 |
| PH06 | بعد تأكيد الضمان، يملك Assignment الفعلي للسائق والشاحنة وإعادة فحوص الجاهزية |

لا يحفظ PH03 تفاصيل Award أو Escrow أو Assignment داخل PublishingCycle. لا تضيف هذه الوثيقة FK عابراً للموديولات أو كتابة مباشرة غير منضبطة إلى جداول PH04/PH05/PH06.

## 9. توافق EF Core وNpgsql

| PostgreSQL | CLR / EF Core |
|---|---|
| uuid | Guid |
| integer | int |
| text | string |
| numeric(20,4) | decimal مع HasPrecision(20,4) |
| timestamptz | DateTime UTC أو DateTimeOffset بصفر إزاحة |

إعدادات التوافق المطلوبة عند التنفيذ لاحقاً:

- `HasKey(x => x.PublishingCycleId)`.
- `HasIndex(x => new { x.LoadId, x.CycleNumber }).IsUnique()`.
- الفهرس الجزئي الفريد عبر `HasFilter("Status IN ('Active', 'Suspended')")`.
- فهرس المجدول عبر `HasIndex(x => new { x.BidClosingAtUtc, x.PublishingCycleId }).HasFilter("Status = 'Active' AND BidClosingAtUtc IS NOT NULL")`.
- `ConcurrencyVersion` يعامل كـConcurrency Token عبر `IsConcurrencyToken()`، مع زيادة صريحة ومركزية عند تحديث صف PublishingCycle؛ لا تزيده عمليات Bid.
- النصوص تبقى `text` مع CHECK/تحقق Backend؛ لا PostgreSQL Native ENUM.
- لا DDL ولا Migration الآن؛ هذه أسماء وخرائط تصميمية فقط.

## 10. سيناريوهات التحقق ومعايير القبول

جميع السيناريوهات أدناه مواصفات قبول توثيقية؛ لم تُشغّل اختبارات تنفيذية ولم تنشأ قاعدة بيانات أو Migrations.

### 10.1 بصفتي شاحناً (Shipper)

1. أستطيع إغلاق المزايدة يدوياً قبل انتهاء الموعد فتنتقل الدورة إلى `BiddingClosed`.
2. أرى تمييزاً واضحاً بين `BiddingClosed` و`BiddingExpired`.
3. تبقى العروض محفوظة للقراءة والتاريخ، بما فيها مراجعاتها، ولا تنفذ عملية تحديث جماعي على Bids.
4. أستطيع إعادة النشر بدورة جديدة عبر بوابة `PH02`، ولا يعاد فتح الدورة القديمة.

### 10.2 بصفتي ناقلاً أو سائقاً (Carrier / Driver)

1. أستطيع تقديم أو تعديل عرضي حتى آخر لحظة قبل `BidClosingAtUtc` دون اختناق تزامني؛ تتشارك عمليات العروض قفل `FOR SHARE` على صف الدورة.
2. يرفض أي تقديم أو تعديل بعد الموعد فوراً حتى لو تأخر المجدول وكانت Status لا تزال Active.
3. تبقى مراجعاتي في `BidRevisionHistory` محفوظة Append-Only، ولا تحذف بسبب الإغلاق.
4. إذا تنافست عملية تعديل مع الإغلاق أو الترسية، يحسم القفل/التحديث الشرطي النتيجة دون قبول كتابة بعد إغلاق الدورة.

### 10.3 بصفتي مشرفاً إدارياً مخوّلاً (Admin / SuperAdmin / FinanceAdmin)

1. أستطيع إغلاق حمولة `Outbound` قبل `Awarded` وفق حدود صلاحياتي.
2. يوثق سبب الإغلاق والمنفذ في `AdminAuditLog` دون تكرار هذه الحقول داخل `PublishingCycle`.
3. يرفض النظام الإغلاق غير المصرح به أو الذي لا تنطبق عليه حالة/مرحلة Outbound المطلوبة، دون تعديل جزئي.

### 10.4 اختبارات التوقيت والتزامن والمجدول

| ID | الحالة | النتيجة المتوقعة |
|---|---|---|
| TC-01 | OpenBidding مع BidClosingAtUtc بعد PublishedAtUtc وقبل PickupWindowStartUtc | يقبل |
| TC-02 | OpenBidding مع BidClosingAtUtc = NULL | يرفضه CHECK |
| TC-03 | BidClosingAtUtc <= PublishedAtUtc | يرفضه CHECK |
| TC-04 | BidClosingAtUtc >= PickupWindowStartUtc | يرفضه CHECK |
| TC-05 | FixedPriceInstantBook مع BidClosingAtUtc = NULL | يقبل |
| TC-06 | FixedPriceInstantBook مع BidClosingAtUtc غير NULL | يرفضه CHECK |
| TC-07 | Status Active أو Suspended مع ClosedAtUtc غير NULL | يرفضه CHECK |
| TC-08 | Status BiddingClosed/BiddingExpired/Awarded/AdminClosed/Superseded مع ClosedAtUtc = NULL | يرفضه CHECK |
| TC-08A | Status خارج القيم السبع المعتمدة | يرفضه CHECK الخاص بمصفوفة Status |
| TC-09 | ClosedAtUtc قبل PublishedAtUtc | يرفضه CHECK |
| TC-10 | ConcurrencyVersion أقل من 1 | يرفضه CHECK |
| TC-11 | وجود دورة Active للحمولة ثم إنشاء دورة ثانية | يمنعه الفهرس الجزئي |
| TC-12 | وجود دورة Suspended للحمولة ثم إنشاء دورة ثانية | يمنعه الفهرس الجزئي |
| TC-13 | وجود دورة BiddingClosed أو BiddingExpired ثم إعادة نشر جديدة عبر PH02 | يسمح بدورة جديدة برقم أعلى، مع بقاء حالة الدورة القديمة وClosedAtUtc دون تغيير |
| TC-13A | إعادة نشر حمولة انتهت دورتها الأولى بـBiddingExpired | تعود Loads.Status إلى Published وتنشأ دورة ثانية Active؛ تبقى الدورة الأولى BiddingExpired تاريخياً |
| TC-13B | إغلاق Outbound إدارياً قبل Awarded | تصبح PublishingCycle.Status = AdminClosed، ويظل السبب والمنفذ في AdminAuditLog |
| TC-14 | التقاط المجدول للدورات المستحقة على دفعات مع عاملين | FOR UPDATE SKIP LOCKED يمنع معالجة الصف نفسه بالتوازي |
| TC-15 | بدأ transaction قبل الموعد وانتظر القفل حتى بعده | clock_timestamp بعد القفل يرفض الإغلاق/الكتابة وفق الشرط الحاسم |
| TC-16 | Bid جديد بعد الموعد وقبل تشغيل المجدول | يرفض رغم Status=Active |
| TC-17 | تعديل Bid بعد الموعد وقبل تشغيل المجدول | يرفض ويحافظ على BidRevisionHistory السابق |
| TC-18 | تعليق الدورة قبل الموعد ثم Resume قبل الموعد | يسمح بالاستئناف إذا استوفيت شروط PH02 |
| TC-19 | انتهاء الموعد أثناء Suspended ثم Resume | يرفض الاستئناف إلى Active ويحول إلى BiddingExpired مع ClosedAtUtc |
| TC-19A | سحب ناقل لعرض Pending أثناء Suspended | يسمح بتحويل عرضه هو فقط إلى Withdrawn وفق PH02-F04؛ لا يسمح بتقديم/تعديل/قبول عروض أخرى |
| TC-20 | سباق Shipper manual close مع تقديم Bid | عملية واحدة تحسم صف الدورة؛ لا يقبل عرض بعد انتقالها إلى BiddingClosed |
| TC-21 | سباق scheduler expiry مع تقديم Bid | لا يقبل العرض بعد الموعد؛ وتنتقل الدورة إلى BiddingExpired |
| TC-22 | سباق Awarding في PH04 مع تعديل Bid | ترتيب الأقفال الحتمي والانتقال الشرطي يمنع Deadlock أو تعديل بعد Awarded |
| TC-23 | سباق Awarding في PH04 مع الإغلاق التلقائي | انتقال واحد صالح فقط؛ لا يحدث Award بعد BiddingExpired |
| TC-24 | عدة عمليات عروض متزامنة على دورة واحدة | FOR SHARE يسمح بالتوازي ولا يزيد ConcurrencyVersion للدورة |
| TC-25 | إغلاق دورة | لا يحدث UPDATE جماعي لجدول Bids؛ تبقى Bids وBidRevisionHistory تاريخية |
| TC-26 | إغلاق إداري لحمولة Outbound من Admin مخول | يقبل للأسباب التشغيلية أو مخالفات النشر فقط، ويسجل السبب والمنفذ في AdminAuditLog |
| TC-26A | إغلاق إداري من FinanceAdmin لسبب غير مالي | يرفض الطلب ولا يعدل الدورة |
| TC-26B | إغلاق إداري من FinanceAdmin لسبب مالي صريح | يقبل إذا استوفيت بقية شروط BR-109/BR-110 |
| TC-26C | إغلاق إداري من SuperAdmin قبل Awarded | يقبل ضمن حدود الحالات المسموح بها، مع Audit Log |
| TC-26D | إغلاق إداري ناجح لـOutbound | ينشئ إشعارات للشريك المنشئ وجميع المتقدمين عبر Communication دون تخزينها في PublishingCycle |
| TC-26E | محاولة Republish مع بقاء سبب الإغلاق أو Admin Hold نشطاً | ترفض بوابة PH02 ولا تنشئ PublishingCycle جديدة |
| TC-27 | إغلاق Outbound من دور غير مخول | يرفض دون تعديل الدورة |
| TC-28 | محاولة إغلاق Outbound بعد Awarded | ترفض وفق ملكية PH04 والحالة النهائية |
| TC-29 | دورة قديمة تستبدل بسبب Material Edit | لا تصنف BiddingClosed أو BiddingExpired تلقائياً؛ حالة Superseded تبقى OPEN حتى قرار الحالة |
| TC-30 | فحص اتساق تسمية موعد إغلاق العروض في جميع العقود والاختبارات | يستخدم BidClosingAtUtc وحده، ولا تبقى إحالة BiddingDeadlineUtc |

## 11. المسائل المفتوحة والمراجع

### 11.1 مسائل مفتوحة

| الرمز | المسألة | الحالة |
|---|---|---|
| PH03-004-OPEN-01 | المصفوفة الشاملة لقيم PublishingCycle.Status وعلاقاتها بجميع حالات Load | CLOSED — اعتمدت دورة مستقلة بسبع قيم؛ لا تضاف الحالات النهائية إلى Loads.Status |
| PH03-004-OPEN-02 | اعتماد Superseded كحالة صريحة لإغلاق الدورة بسبب Material Edit | CLOSED — حالة نهائية معتمدة وتتطلب ClosedAtUtc IS NOT NULL |
| PH03-004-OPEN-03 | مواءمة إحالة اختبار TC-40 التاريخية من BiddingDeadlineUtc إلى BidClosingAtUtc | CLOSED — تم توحيد الاسم في كتاب دورة حياة الحمولة؛ لا يوجد عمود ثانٍ |
| PH03-004-OPEN-04 | الحالة الفيزيائية النهائية لإغلاق Outbound الإداري | CLOSED — PublishingCycle.Status = AdminClosed وClosedAtUtc NOT NULL؛ السبب والمنفذ في AdminAuditLog |
| PH03-004-OPEN-05 | التمييز بين حالات Loads.Status وحالات PublishingCycle.Status | CLOSED — PublishingCycle لها المصفوفة المستقلة ذات سبع قيم؛ Loads.Status تبقى وفق §9.1 |
| PH03-004-OPEN-06 | عقد إشعارات الإغلاق الإداري لـOutbound | BR-110 يوجب إشعار الشريك المنشئ وجميع أصحاب العروض؛ التنفيذ عبر Communication/Notification Log المشترك، وتفاصيل القنوات وإعادة المحاولة ليست جزءاً من هذا الجدول | PH03/Communication قبل التنفيذ |

### 11.2 المراجع

- DB-PH01-092 — التصميم الفيزيائي الأساسي لPublishingCycle.
- DB-PH02-001 — PublishingSnapshot وعلاقة 1:1.
- DB-PH02-002 — أسباب تعليق دورة النشر.
- PH02-F02 — إنشاء دورة النشر وعقد Idempotency.
- PH02-F04 — تعليق واستئناف النشر بسبب صلاحية السجل التجاري.
- DB-PH03-001 — Bids وBidVersion وConcurrencyVersion.
- DB-PH03-002 — BidRevisionHistory وAppend-Only.
- DB-PH03-003 — الحجز الفوري ومنع التكرار والتنافس.
- DEC-BE-001 §5.8 و§5.15 و§9.2.
- BR-26–35 وBR-102–125 وBR-109 وBR-110 وBR-150–152 وBR-221.
- DB-ARCH-001 — حدود الموديولات ومنع Cross-Schema FKs.

---

## 12. حالة الجاهزية

التصميم الفيزيائي لـDB-PH03-004 ومصفوفة PublishingCycle.Status ذات القيم السبع معتمدان توثيقياً. أُغلقت المراجعة التكاملية لـPH03 بعد التحقق من الفصل بين دورة النشر وحالة الحمولة، واستقلال السجلات التاريخية عند إعادة النشر، وحدود PH04/PH05/PH06. البنود المؤجلة للمراجعة الشاملة النهائية موضحة في القسم 11. لا DDL ولا EF Core Migrations ولا تقسيم Schemas في هذه المرحلة.

لا DDL ولا EF Core Migrations ولا تقسيم Schemas في هذه المرحلة.
