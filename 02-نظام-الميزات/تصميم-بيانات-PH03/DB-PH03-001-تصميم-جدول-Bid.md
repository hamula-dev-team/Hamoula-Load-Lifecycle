# DB-PH03-001 — التصميم الفيزيائي لجدول Bids

- **المرحلة:** PH03 — السوق والعروض والمنافسة والحجز الفوري وإغلاق السوق.
- **الكيان المنطقي:** Bid.
- **اسم الجدول المقترح:** Bids.
- **المالك المنطقي:** OffersAgreements.
- **الحالة:** APPROVED — اعتماد تصميم جدول Bid وفق القرارات المعتمدة من مالك المنتج.
- **النطاق:** جدول العرض فقط. لا يشمل التصميم الفيزيائي لـ BidRevisionHistory (يصدر في DB-PH03-002)، ولا سجل محاولة الحجز الفوري، ولا جداول الترسية أو الضمان.
- **المنصة المستهدفة:** PostgreSQL مع ASP.NET Core وEF Core وNpgsql.
- **قيد معماري:** لا DDL ولا Migrations في مرحلة التصميم؛ أسماء PostgreSQL Schemas الفيزيائية مؤجلة إلى ما بعد PH09.

## 1. الغرض وحدود المسؤولية

يمثل Bids عرضاً واحداً يقدمه حساب مقدم خدمة لدورة نشر محددة ضمن مسار OpenBidding. يبقى العرض نفسه قائماً عند التعديل؛ ولا ينشأ Bid جديد لكل تعديل.

تُستمد الحمولة من PublishingCycleId، وتُستمد العملة من PublishingCycle.LoadCurrency. لا يكرر الجدول LoadId أو LoadCurrency أو بيانات ملف مقدم الخدمة.

لا يستخدم Bid لمسار FixedPriceInstantBook؛ تفاصيل محاولة الحجز الفوري تُحسم مستقلاً ضمن قرار PH03 الخاص بها.

## 2. الأعمدة المعتمدة

| # | العمود | PostgreSQL Type | Nullability | القيمة الابتدائية / القاعدة |
|---:|---|---|---|---|
| 1 | BidId | uuid | NOT NULL | PK؛ يولده Backend كـ Guid قبل الإدراج |
| 2 | PublishingCycleId | uuid | NOT NULL | مرجع منطقي إلى PublishingCycle؛ لا Cross-Schema FK |
| 3 | ProviderAccountId | uuid | NOT NULL | مرجع منطقي إلى حساب مقدم الخدمة المالك للعرض |
| 4 | TruckTypeId | uuid | NULL | مرجع منطقي اختياري إلى TransportResources؛ إلزامه مشروط بـ CarrierProposed |
| 5 | SelectedTruckId | uuid | NULL | مرجع منطقي إلى المركبة الفعلية المختارة من IndependentDriver وفق BR-151؛ لا Cross-Module FK |
| 6 | OfferedAmount | numeric(20,4) | NOT NULL | يجب أن تكون أكبر من صفر |
| 7 | Notes | text | NULL | ملاحظات عامة اختيارية |
| 8 | OperationalTerms | text | NULL | شروط/توضيحات تشغيلية اختيارية |
| 9 | Status | text | NOT NULL | Backend يضع Pending عند الإنشاء؛ لا يعتمد PostgreSQL ENUM ولا قائمة CHECK نهائية للحالات هنا |
| 10 | BidVersion | integer | NOT NULL | يبدأ من 1؛ يزيد عند تعديل محتوى العرض التجاري |
| 11 | ConcurrencyVersion | integer | NOT NULL | يبدأ من 1؛ يزيد عند كل تحديث ناجح لسجل Bid |
| 12 | CreatedAtUtc | timestamp with time zone | NOT NULL | وقت إنشاء العرض الأولي UTC؛ ثابت |
| 13 | LastModifiedAtUtc | timestamp with time zone | NULL | NULL قبل أول تعديل فعلي لمحتوى العرض؛ ثم وقت آخر تعديل محتوى |
| 14 | UpdatedAtUtc | timestamp with time zone | NOT NULL | يساوي CreatedAtUtc عند الإنشاء، ويتغير عند أي تحديث ناجح للسجل |

### 2.1 قواعد القيم والتطبيع

1. يبدأ كل Bid جديد بالقيم: BidVersion = 1، ConcurrencyVersion = 1، Status = Pending، وUpdatedAtUtc = CreatedAtUtc.
2. LastModifiedAtUtc يكون NULL عند الإنشاء؛ لأنه لا يوجد تعديل سابق على المحتوى التجاري.
3. Backend يحول Notes وOperationalTerms إذا كانتا فارغتين أو تتكونان من Whitespace فقط إلى NULL. لا يضاف CHECK لمنع الفراغ في هذين العمودين في هذا القرار.
4. لا يحدد هذا القرار varchar(n) لحقول النص؛ حدود الإدخال والتحقق من الطول توثق في عقد API.
5. OfferedAmount من numeric(20,4)، ويستخدم EF Core/Npgsql: decimal مع HasPrecision(20,4). يتحقق Backend من عدد المنازل العشرية المسموح به وفق عملة الدورة وكتالوج العملات.
6. لا يضاف CurrencyCode إلى Bids؛ العملة الوحيدة المعتمدة للعرض هي PublishingCycle.LoadCurrency.
7. SelectedTruckId حقل nullable على مستوى الجدول، لكن قواعد BR-150/BR-151 تفرض قيمة فعلية لسائق IndependentDriver بعد اختيار المركبة أو تحديدها تلقائياً عند وجود مركبة مؤهلة واحدة؛ ويبقى NULL لمسار TransportPartner.

## 3. المفاتيح والقيود

### 3.1 المفتاح الأساسي

- PRIMARY KEY (BidId).

### 3.2 القيود

| الاسم المقترح | التعريف | الغرض |
|---|---|---|
| PK_Bids | PRIMARY KEY (BidId) | هوية العرض |
| UQ_Bids_PublishingCycleId_ProviderAccountId | UNIQUE (PublishingCycleId, ProviderAccountId) | عرض واحد فقط للحساب نفسه في دورة النشر، حتى لو سحب عرضه |
| CK_Bids_OfferedAmount_Positive | CHECK (OfferedAmount > 0) | منع السعر الصفري أو السالب |
| CK_Bids_BidVersion_Positive | CHECK (BidVersion >= 1) | ضمان صحة إصدار المحتوى |
| CK_Bids_ConcurrencyVersion_Positive | CHECK (ConcurrencyVersion >= 1) | ضمان صحة رمز التزامن |

لا يضاف CHECK يحصر Status في Pending؛ لأن Pending هي القيمة الابتدائية المعتمدة، بينما قائمة رموز الحالات النهائية يجب أن تتوحد مع آلة حالات PH03 وPH04. ولا يستخدم PostgreSQL ENUM.

لا يضاف CHECK شرطي على TruckTypeId اعتماداً على بيانات PublishingCycle؛ لأن نمط اختيار الشاحنة وبيانات الدورة مملوكة لمجال آخر، ويجري التحقق منها في Backend عبر المرجع والعقد المعتمد.

### 3.3 أثر قيد التفرد

- يمنع القيد تقديم أكثر من Bid واحد من ProviderAccountId نفسه في PublishingCycleId نفسه.
- يظل القيد سارياً بعد Withdrawn أو أي حالة نهائية أخرى؛ لا يعاد استخدام نفس الحساب لتقديم Bid جديد في الدورة نفسها.
- يستطيع مقدم الخدمة تقديم Bid جديد في دورة نشر جديدة لأن PublishingCycleId مختلف.
- أي محاولة إدراج متزامنة مكررة تُرفض من قاعدة البيانات، ويحولها Backend إلى استجابة تعارض مناسبة (409 Conflict أو رمز خطأ أعمال محدد).
- لا يستخدم قيد فريد جزئي على Pending؛ لأن السحب لا يحرر حق الحساب في تقديم عرض ثانٍ ضمن الدورة نفسها.

## 4. الفهارس

| الاسم المقترح | النوع | الأعمدة والترتيب | الغرض |
|---|---|---|---|
| UQ_Bids_PublishingCycleId_ProviderAccountId | UNIQUE B-tree | (PublishingCycleId, ProviderAccountId) | التفرد، ودعم الوصول إلى عروض دورة النشر بحسب بادئة PublishingCycleId |
| IX_Bids_PublishingCycleId_Status_OfferedAmount | B-tree | (PublishingCycleId, Status, OfferedAmount) | جلب عروض دورة محددة بحسب الحالة وترتيبها حسب السعر |
| IX_Bids_ProviderAccountId_CreatedAtUtc | B-tree | (ProviderAccountId, CreatedAtUtc DESC) | عرض سجل العروض الخاصة بمقدم الخدمة زمنياً |

- لا يضاف فهرس منفصل على PublishingCycleId لأن الفهرس الفريد يبدأ به.
- لا يضاف فهرس على BidVersion أو ConcurrencyVersion؛ فهما يستخدمان للتحقق من صف العرض المحدد لا للبحث الجماعي.
- لا يضاف فهرس TruckTypeId أو SelectedTruckId الآن؛ يعاد تقييمهما في PH06 عند تثبيت استعلامات المطابقة والإسناد.
- لا يعتمد فهرس جزئي على Status قبل اكتمال قائمة الحالات والاستعلامات النهائية.

## 5. العلاقات وملكية البيانات

| الطرف الأول | الطرف الثاني | الكاردينالية | نوع العلاقة | FK فيزيائي؟ | القاعدة |
|---|---|---:|---|---|---|
| PublishingCycle | Bids | 1:N | منطقية | لا | PublishingCycleId مرجع منطقي؛ Backend يتحقق من وجود الدورة وصلاحيتها ونمط OpenBidding |
| ProviderAccount في UserManagement | Bids | 1:N | منطقية | لا | ProviderAccountId مرجع منطقي؛ Backend يتحقق من الحساب ونوعه وأهليته وجمهور الدورة |
| TruckTypeCatalog في TransportResources | Bids | 1:N اختيارية | منطقية | لا | TruckTypeId مرجع منطقي؛ Backend يتحقق من وجود النوع وتفعيله وصلاحيته |
| Truck في TransportResources | Bids | 1:N اختيارية | منطقية | لا | SelectedTruckId مرجع منطقي؛ Backend يتحقق من ملكية المركبة وأهليتها وفق BR-150 وBR-151 |
| Bid | BidRevisionHistory | 1:N | منطقية حالياً | يحدد في DB-PH03-002 | سجل المراجعات تابع للعرض؛ تفاصيل FK والحذف والاحتفاظ في قرار الجدول الثاني |

### 5.1 ضوابط FK وحدود الموديولات

وفق DB-ARCH-001:
- لا Cross-Schema Foreign Keys ولا كتابة مباشرة بين الموديولات.
- لا FK من Bids إلى PublishingCycle؛ لأن PublishingCycle مملوك لمجال transport_requests، بينما Bids مملوك منطقياً لـ OffersAgreements.
- لا FK إلى UserManagement أو TransportResources؛ ويشمل ذلك TruckTypeId وSelectedTruckId.
- لا FK مباشر إلى Loads؛ يستخرج LoadId عبر PublishingCycleId عند الحاجة.
- لا يثبت اسم PostgreSQL Schema في هذا القرار.

## 6. قواعد المحتوى والملكية

1. ProviderAccountId هو حساب مقدم الخدمة المالك للعرض، وليس ActorUserId الذي ينفذ الإجراء.
2. لا يضاف ProviderType؛ نوع الحساب وأهليته وجمهور الدورة يتحقق منها Backend عبر UserManagement.
3. لا تنسخ بيانات اسم مقدم الخدمة أو هاتفه أو ملفه التجاري إلى Bids.
4. لا يضاف LoadId؛ العلاقة مع الحمولة تمر عبر PublishingCycleId.
5. لا يضاف LoadCurrency؛ العملة تستمد من PublishingCycle.LoadCurrency.
6. لا يضاف IsEdited أو EditCount؛ تشتق IsEdited = BidVersion > 1 وEditCount = BidVersion - 1.
7. لا يضاف ChangeReason إلى Bids؛ مكانه BidRevisionHistory عند إدخال مقدم العرض له.
8. لا يضاف ActorUserId إلى Bids؛ هوية منفذ التعديل تحفظ في سجل المراجعات/التدقيق وفق DB-PH03-002 والعقود المشتركة.
9. SelectedTruckId يحفظ المركبة الفعلية المختارة من IndependentDriver وقت تقديم العرض وفق BR-151، ولا يضاف عند TransportPartner الذي يؤجل اختيار المركبة والتخصيص إلى PH06 وفق BR-150.

## 7. TruckTypeId — القاعدة الشرطية

- إذا كان اختيار الشاحنة في الحمولة محدداً من الشاحن (Specified)، يكون Bid.TruckTypeId = NULL، ويرفض Backend تمرير نوع شاحنة أو تغييره عبر العرض.
- إذا كان اختيار الشاحنة CarrierProposed، يجب على مقدم الخدمة تحديد TruckTypeId عند تقديم العرض.
- يسمح بتعديل TruckTypeId فقط ما دام العرض Pending ودورة المزايدة مفتوحة، ويزيد BidVersion وConcurrencyVersion ويسجل التغيير في BidRevisionHistory.
- يتحقق Backend لحظياً عبر TransportResources من وجود TruckTypeId وتفعيله وصلاحيته؛ لا ينسخ خصائص الكتالوج ولا ينشئ FK عابراً للموديولات.

### 7.1 SelectedTruckId — اختيار المركبة الفعلية وفق BR-150 وBR-151

- SelectedTruckId يختلف عن TruckTypeId: لا يجوز استخدام نوع الشاحنة بديلاً عن معرف المركبة الفعلية.
- إذا كان مقدم العرض IndependentDriver ولديه مركبة مؤهلة واحدة، يحدد Backend تلك المركبة تلقائياً ويحفظ معرفها في SelectedTruckId.
- إذا كان لديه أكثر من مركبة مؤهلة، يجب أن يختار مركبة واحدة عند تقديم العرض؛ ويحفظ Backend المعرف بعد التحقق من ملكية السائق وأهلية المركبة وصلاحيتها.
- لا يقبل العرض من IndependentDriver مع SelectedTruckId = NULL إذا كان الاختيار مطلوباً ولم توجد مركبة وحيدة يمكن تحديدها تلقائياً.
- إذا كان مقدم العرض TransportPartner، يبقى SelectedTruckId = NULL؛ لأن اختيار المركبة والتخصيص من مسؤولية PH06 وفق BR-150.
- لا ينشأ FK فيزيائي إلى TransportResources. يتحقق Backend عبر عقد الموديول المالك.
- عند ترسية عرض OpenBidding في PH04، ينسخ Bids.SelectedTruckId إلى LoadAwards.SelectedTruckId كما هو، دون إعادة اختيار مركبة أو استبدالها ضمن معاملة الترسية.
- تعديل SelectedTruckId، إذا سمحت قواعد العرض قبل الترسية، يعد تعديلاً في المحتوى التجاري/التشغيلي للعرض؛ يزيد BidVersion وConcurrencyVersion ويسجل في BidRevisionHistory.

## 8. BidVersion وConcurrencyVersion والتوقيت

### 8.1 BidVersion — إصدار المحتوى التجاري

يزيد بمقدار واحد فقط عند تعديل فعلي لأي من:
- OfferedAmount.
- TruckTypeId عندما يكون CarrierProposed.
- SelectedTruckId عندما يكون التغيير مسموحاً قبل الترسية.
- Notes.
- OperationalTerms.

لا يزيد عند تغيير Status وحده. يستخدم ExpectedBidVersion الذي يرسله الشاحن عند قبول العرض؛ إذا لم يطابق النسخة الحالية يرفض Backend القبول بـ 409 Conflict، ويطلب من الشاحن تحديث العرض ومراجعة النسخة الأحدث.

### 8.2 ConcurrencyVersion — رمز التزامن على سجل Bid

- يزيد بمقدار واحد عند كل تحديث ناجح للسجل، بما في ذلك تعديل المحتوى أو انتقال Status أو أي تغيير حالة معتمد.
- يضبط EF Core باستخدام IsConcurrencyToken()، مع زيادة صريحة ومركزية في Domain Entity أو SaveChangesInterceptor/آلية موحدة مكافئة.
- IsConcurrencyToken() وحده لا يزيد القيمة تلقائياً؛ يجب أن تمر جميع مسارات الكتابة عبر آلية الزيادة الموحدة.
- عند تعارض التزامن، لا يسمح بكتابة صامتة أو تجاوز تحديث أحدث؛ يعالج Backend التعارض باستجابة 409 المناسبة.

### 8.3 قواعد التوقيت والتحديث

| العملية | BidVersion | ConcurrencyVersion | LastModifiedAtUtc | UpdatedAtUtc |
|---|---:|---:|---|---|
| إنشاء العرض | 1 | 1 | NULL | وقت الإنشاء |
| تعديل محتوى العرض | +1 | +1 | يتحدث | يتحدث |
| انتقال Status فقط | دون تغيير | +1 | دون تغيير | يتحدث |
| أي تحديث ناجح آخر للسجل | دون تغيير إن لم يتغير المحتوى | +1 | وفق ما إذا تغير المحتوى | يتحدث |

مثال معتمد:
1. الإنشاء: BidVersion=1 وConcurrencyVersion=1 وStatus=Pending.
2. تعديل السعر: BidVersion=2 وConcurrencyVersion=2، مع تحديث LastModifiedAtUtc وUpdatedAtUtc.
3. سحب العرض: ConcurrencyVersion=3 وUpdatedAtUtc يتغير؛ يظل BidVersion=2 وLastModifiedAtUtc كما هو.

## 9. قواعد دورة حياة العرض ذات الصلة بالجدول

- يحتفظ النظام بسجل Bid نفسه عبر التعديلات ولا ينشئ عرضاً جديداً عند كل تعديل.
- لا يسمح بالتعديل إلا ما دام العرض Pending ودورة النشر مفتوحة، والحمولة لم تصل إلى Awarded، ولم تنتهِ أو تغلق المنافسة، ولا يوجد مانع معتمد.
- يسمح بالتعديل حتى آخر لحظة قبل الإغلاق دون فترة تجميد مسبقة؛ تحسم السباقات ذرياً.
- لا يحذف العرض عند السحب أو الرفض أو الإغلاق؛ يحتفظ به تاريخياً.
- لا يستطيع العرض المسحوب أن يعود قابلاً للقبول أو الترسية.
- عند قبول العرض، يرسل الشاحن ExpectedBidVersion؛ يتحقق Backend من النسخة ثم تنفذ الترسية الموحدة في PH04 ذرياً. تفاصيل سجل الترسية في PH04 وليست أعمدة إضافية في Bids.

## 10. توافق ASP.NET Core وEF Core وNpgsql

| PostgreSQL | CLR / EF Core |
|---|---|
| uuid | Guid |
| integer | int |
| text | string |
| numeric(20,4) | decimal مع HasPrecision(20,4) |
| timestamp with time zone | DateTime UTC أو DateTimeOffset بصفر إزاحة وفق Npgsql |

إعدادات EF Core المطلوبة:
- HasKey(x => x.BidId).
- HasIndex(x => new { x.PublishingCycleId, x.ProviderAccountId }).IsUnique().
- HasIndex(x => new { x.PublishingCycleId, x.Status, x.OfferedAmount }).
- HasIndex(x => new { x.ProviderAccountId, x.CreatedAtUtc }).IsDescending(false, true) لتعريف ترتيب CreatedAtUtc تنازلياً؛ أو الإعداد المكافئ المدعوم في إصدار EF Core/Npgsql المستخدم.
- Property(x => x.OfferedAmount).HasPrecision(20, 4).
- Property(x => x.ConcurrencyVersion).IsConcurrencyToken().
- تحويل القيم النصية في التطبيق إلى string؛ لا PostgreSQL native ENUM.

## 11. قرارات مستبعدة صراحةً

لا تضاف الأعمدة/البيانات التالية إلى Bids:
- LoadId.
- LoadCurrency أو CurrencyCode.
- ProviderType.
- ActorUserId.
- IsEdited أو EditCount.
- ChangeReason.
- بيانات اسم مقدم الخدمة أو هاتفه أو ملفه التجاري.
- BodyTypeId أو TrailerTypeId.
- أي FK فيزيائي إلى TransportResources؛ يظل SelectedTruckId مرجعاً منطقياً.
- حقول Pending/Withdrawn timestamps مستقلة لم يعتمدها هذا القرار.
- أي أعمدة تخص محاولة FixedPriceInstantBook أو سجل الترسية أو الضمان المالي.

## 12. المسائل المؤجلة إلى القرارات التالية

| المعرّف | الموضوع | وجهة الحسم |
|---|---|---|
| DB-PH03-002 | التصميم الفيزيائي الكامل لـ BidRevisionHistory وعلاقته بـ Bids، الحقول السابقة/الجديدة، ActorUserId، ChangeReason، القيود والفهارس والاحتفاظ | PH03 |
| DB-PH03-003 | **مكتمل ومعتمد:** لا جدول مستقل لمحاولات FixedPriceInstantBook في v1؛ يعتمد Idempotency المشترك ونطاق التفرد على AccountId وحاجز التنافس الذري وسجل الترسية في PH04. | PH03 |
| DB-PH03-004 | إغلاق السوق وموعد BidClosingAtUtc، الإغلاق اليدوي/التلقائي، حالات الدورة والعروض، وربطها بالترسية | PH03 |
| PH04 | سجل الترسية الموحدة Awarded ومراجع العرض الفائز وتثبيت بيانات الالتزام، مع نسخ SelectedTruckId من العرض الفائز | PH04 |
| PH05 | حجز 100% Escrow Hold، Atomic Balance Re-Verification، Ledger Commit، DeadlineAtUtc، PaymentTimeout وPaymentExpired | PH05 |
| PH06 | المطابقة النهائية للسائق والمركبة واستعلامات TruckTypeId وفهارسها عند ثبوت الحاجة | PH06 |

## 13. مراجعة قرار DB-PH03-001

يعد هذا القرار مكتملاً من ناحية التصميم الفيزيائي لجدول Bids وحدوده وعلاقاته وفهارسه وقيوده وتزامنه. لا يعني ذلك اكتمال PH03 أو اعتماد إغلاق السوق؛ وقد اكتمل تصميم BidRevisionHistory في DB-PH03-002 وقرار الحجز الفوري في DB-PH03-003.

لا ينشأ DDL أو Migration الآن. يبقى PR #23 Draft وغير مدمج حتى اكتمال المراحل التسع ومراجعة التصميم المركزي.

## 14. مراجع القرار

- كتاب دورة حياة الحمولة: §5.10، BR-102 إلى BR-108، BR-111 إلى BR-125، و§8.3–§8.4.
- DB-ARCH-001: ملكية الموديولات ومنع Cross-Schema Foreign Keys.
- DB-PH01-092: PublishingCycle وحقول PricingMode وLoadCurrency وAudience.
- DB-PH02-001 وDB-PH02-002: القرارات الفيزيائية السابقة في PH02.
