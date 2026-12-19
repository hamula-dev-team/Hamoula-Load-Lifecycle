# موديول المالية والضمان — 3: البنوك والمحافظ وحسابات المنصة والشحن والسحب (`finance`)

> **الحالة:** معتمد (`APPROVED` — متوافق مع `DEC-FIN-001` وقائمة البنوك والمحافظ المستكشفة عبر `/browser` وحسابات حمولة الاستلامية)  
> **المرجع الأساسي:** [01-Wallets-and-Ledger.md](./01-Wallets-and-Ledger.md) • [DEC-FIN-001](../../02-نظام-الميزات/تصميم-بيانات-PH05/DEC-FIN-001-فصل-المحفظة-عن-حسابات-الصرف-الخارجية.md)  
> **الجداول المشمولة (6 جداول):**  
> 1. جدول البنوك والمحافظ ومزودي الدفع (`FinancialProviders` — `finance.financial_providers`)  
> 2. جدول إعدادات المزودين المؤرخة (`FinancialProviderConfigurations` — `finance.financial_provider_configurations`)  
> 3. جدول حسابات منصة حمولة الاستلامية (`PlatformFinancialAccounts` — `finance.platform_financial_accounts`)  
> 4. جدول حسابات المستخدمين البنكية والمحافظ (`UserFinancialAccounts` — `finance.user_financial_accounts`)  
> 5. جدول طلبات شحن المحفظة (`WalletTopUpRequests` — `finance.wallet_topup_requests`)  
> 6. جدول طلبات السحب الخارجي (`PayoutRequests` — `finance.payout_requests`)

---

## 1. التصميم الفعلي لقنوات الدفع اليمنية والإقليمية

* **في `v1` (إطلاق سريع وآمن عبر القنوات اليدوية بالإيصال والمرجع):**
  * يدعم `financial_providers` **كافة البنوك والمحافظ الإلكترونية وشبكات الصرافة اليمنية** (الباقة التأسيسية الـ 16: *بنك الكريمي/إم فلوس، جوالي، ون كاش، جيب، فلوسك، كاك بنك/موبايل موني، التضامن/محفظتي، كاش باي، بيس، سبأكاش، الشامل*، بالإضافة إلى شبكات الحوالات: *النجم، الامتياز، الكريمي إكسبرس، يمن إكسبرس، الحزمي*) وتضبطها `FinanceAdmin` من `AdminWeb` بوضع **`ManualReceiptOnly`** (`is_api_enabled = false`) ودون حفظ أي أسرار أو مفاتيح حية في المستودع وفق `DEC-FIN-001`.
  * مع جاهزية إضافة بقية البنوك اليمنية والقنوات السعودية (`SARIE`, `mada`, `STC Bank`, `Moyasar`, `HyperPay`) والانتقال مستقبلاً إلى `ApiGateway` أو `Hybrid` من لوحة الإدارة دون أي تعديل في قاعدة البيانات.

---

## 2. قاموس العلاقات وحماية الإيداع والسحب (التماثل بين القنوات)

1. **`PlatformFinancialAccounts` (حسابات حمولة الاستلامية):**
   * يحتوي على حسابات شركة حمولة الرسمية لدى كل بنك ومحفظة وشبكة ولكل عملة (`YER`, `SAR`, `USD`) مع تحديد نوع المعرّف **`identifier_type`** (`BankAccountNumber`, `WalletMobileNumber`, `AlternativeAlias` «الرقم البديل», `MerchantPosCode` «نقطة البيع/حاسب», `RemittanceRecipient`, `IBAN`)، ومربوطة مباشرة بحساب أستاذ (`linked_ledger_account_id` في `ledger_accounts`) لتحقيق المطابقة المحاسبية 1:1.
   * تُفرض قاعدة **9 أرقام كحد أقصى** في `SQL` و`AdminWeb` على نوعَي الهاتف والرقم البديل وهاتف الحوالات (`^[0-9]{1,9}$`) دون تضييق أرقام الحسابات البنكية أو `IBAN`.
2. **`UserFinancialAccounts` (تعدد حسابات المستخدمين وتنسيق التوثيق):**
   * يستطيع كل مستخدم مؤهل (عدا `FleetDriver`) تسجيل أكثر من بنك ومحفظة إلكترونية أو قناة حوالة صرافة، مع تحديد **`identifier_type`** بما فيه **`AlternativeAlias` (الرقم البديل للخصوصية)** أو **`RemittanceRecipient`** (يتطلب **الاسم الرباعي الكامل** + رقم الجوال بحد أقصى 9 أرقام).
   * **قيد المحطة 4 وحدود الفريق:** لا يُقبل طلب سحب (`payout_requests`) إلا إلى وسيلة حالتها **`Verified`** (`SupportsPayout = true`) وبنفس عملة المحفظة، مع التنسيق مع فريق الحسابات (`KYC`) حول مطابقة الاسم الرباعي للهوية الموثقة.
3. **`WalletTopUpRequests` و`PayoutRequests` (تماثل طرق الشحن والسحب):**
   * يتماثل الجدولان في القنوات الخمس الموحّدة (`topup_method` و`payout_method`): **`BankTransfer`** (تحويل بنكي)، **`WalletTransfer`** (تحويل محفظة/الرقم البديل)، **`MerchantPosPayment`** (دفع مشتريات/نقطة بيع/حاسب)، **`RemittanceTransfer`** (حوالة شبكة صرافة)، و**`AutomatedGateway`** (ربط آلي مستقبلاً).
   * في الشحن اليدوي: يلزم المرجع (`external_reference_number`) وصورة الإيصال (`receipt_attachment_key`) مع حقول مساعدة لمطابقة الوكلاء (`sender_reference_hint`, `user_notes`)؛ ولا يضاف الرصيد إلى `wallets.available_balance` إلا بعد اعتماد `FinanceAdmin` وتثبيت `credit_ledger_commit_id`، كما يمنع `uq_wtr_platform_ext_ref` تكرار المرجع نفسه لحساب حمولة مرتين.
   * في السحب: يُحجز المبلغ فوراً بقيد `hold_ledger_commit_id`؛ وعند الصرف (`Disbursed`) يُلزم الموظف بالرقم المرجعي للحوالة الصادرة (`external_payout_reference`) بينما يبقى إرفاق صورة الإشعار (`payout_receipt_attachment_key`) اختيارياً مع توليد سند الصرف الرقمي تلقائياً من بيانات العملية.

---

## 3. مصفوفة المنصات الخمس

* **`Shipper App` / `Shipper Web` / `Partner Web` / `Independent Driver (Driver App)`:** إدارة حساباته الخارجية، رفع طلبات الشحن بالإيصال، وتقديم طلبات السحب لحساباته الموثقة.
* **`FleetDriver`:** محجوب كلياً من الواجهة وBackend (`—`).
* **`FinanceAdmin` & `SuperAdmin` (`Admin Web`):** إدارة المزودين وإعداداتهم وحسابات حمولة الاستلامية، توثيق حسابات المستخدمين، مراجعة إيصالات الشحن، واعتماد طلبات السحب.
