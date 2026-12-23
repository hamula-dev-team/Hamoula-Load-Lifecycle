# موديول المالية والضمان — 2: عمليات الحجز والضمان وآلية التعويض (`finance`)

> **الحالة:** معتمد (`APPROVED` — متوافق مع الحجز الاحترازي، المنع قبل الترسية في `OpenBidding`، `DB-PH05-001/004/005`، والربط المرجعي للعملات مع `administration.currencies`)  
> **المرجع الأساسي:** [01-Wallets-and-Ledger.md](./01-Wallets-and-Ledger.md) • [01-LoadPublishingCycles-and-Snapshots.md](../03-Marketplace-Awarding/01-LoadPublishingCycles-and-Snapshots.md) • [03-LoadAwards-and-Reversals.md](../03-Marketplace-Awarding/03-LoadAwards-and-Reversals.md)  
> **الجداول المشمولة (6 جداول):**  
> 1. جدول عمليات الحجز الاحترازي والضمان (`EscrowOperations` — `finance.escrow_operations`)  
> 2. جدول عمليات التصرف المالي بالضمان (`EscrowDispositionOperations` — `finance.escrow_disposition_operations`)  
> 3. جدول توزيع مبالغ التصرف بالضمان (`EscrowDispositionAllocations` — `finance.escrow_disposition_allocations`)  
> 4. جدول ملاحق التعويض الآلي (`CompensationSagas` — `finance.compensation_sagas`)  
> 5. جدول محاولات تنفيذ التعويض (`SagaExecutionAttempts` — `finance.saga_execution_attempts`)  
> 6. جدول صندوق المراسلات المضمون (`OutboxMessages` — `finance.outbox_messages`)

---

## 1. الهوية والدور التشغيلي

* **`finance.escrow_operations`:** يمثّل ملف الأمانة المالية لكل دورة/ترسية (ارتباط `1:1` نظيف مع دورة النشر عند `PublishPreHold` كما تقرر في المحطة 3: عند تعديل سعر أو إغلاق الدورة ينفك الحجز الاحترازي القديم تلقائياً، ويُنشأ سجل جديد عند إعادة النشر):
  * في **الحجز الفوري (`FixedPriceInstantBook`):** يبدأ بحالة `PublishPreHold` لحظة النشر (ينقل `FreightAmount + OwnerFeeAmount` من `Available` إلى `Held`)؛ ثم يتحول فور ضغط السائق «احجز فوراً» إلى `ActiveEscrowHeld`، أو إلى `PreHoldReleased` إذا أُغلقت الدورة دون حجز.
  * في **المزايدة المفتوحة (`OpenBidding`):** ينشأ مباشرة بحالة `ActiveEscrowHeld` لحظة الترسية بعد توفر الرصيد.
  * عند التسليم السليم يُفرج دفعة واحدة (`ReleasedToProvider`)؛ وعند إلغاء الترسية أو النزاعات يُطلق عبر `EscrowDispositionOperations` مراحل `DispositionPending -> DispositionProcessing -> Dispositioned` (مرتبطة بـ `RefundedToOwner` / `SplitSettled` وقيد `EscrowDisposition`)؛ وعند فشل التنسيق المالي يدخل في `CompensationPending` ثم `Compensated`.
* **`finance.escrow_disposition_operations` و`finance.escrow_disposition_allocations`:** يربطان قرارات `SuperAdmin` الصادرة من `LoadReversalRequests` أو `LoadDisputes` في `/operations/loads-marketplace` بترحيل القيد المحاسبي المزدوج من نوع `EscrowDisposition` مع توزيع المبالغ بين الشاحن والناقل ورسوم المنصة ومنع التكرار لنفس القرار (`UNIQUE(source_decision_type, source_decision_id)`).
* **الترابط المرجعي للعملات (`Currencies FK`):** كافة الجداول المالية ترتبط بجدول `administration.currencies(currency_code)` بمفتاح خارجي بدون قيد نصي صلب على قائمة عملات مغلقة، مما يضمن توافقها التلقائي مع إضافة أو تفعيل أي عملة مستقبلية مثل `AED`.
* **`finance.compensation_sagas` و`finance.saga_execution_attempts`:** يديران إعادة محاولة استرداد المبالغ العالقة تلقائياً حتى `saga_max_auto_retries` (مضبوطة من `SystemSettings` — افتراضياً `5`) قبل التصعيد إلى قائمة `ManualReview` لدى `FinanceAdmin`، مع حفظ تاريخ المحاولات في جدول `Append-Only` (`attempt_trigger`: `Initial`/`AutomaticRetry`/`AdminRetry`/`LeaseRecovery`) دون حشو زائد أو قابلية للتعديل.
* **`finance.outbox_messages`:** صندوق مراسلات موثوق قابل للتوسع (`Pending`, `Publishing`, `RetryScheduled`, `Published`, `DeadLetter`) يضمن إرسال أحداث التسوية والإشعارات بعد إتمام معاملة قاعدة البيانات دون فقدان، مع إمكانية إعادة جدولة رسائل `DeadLetter` من `AdminWeb`.

---

## 2. القيود والحماية الرئيسية

* فهرس تفرد جزئي `uq_escrow_active_per_cycle` على `(publishing_cycle_id) WHERE operation_stage IN ('PublishPreHold', 'ActiveEscrowHeld')` يمنع تعدد الحجوزات النشطة لنفس دورة النشر.
* فهرس تفرد جزئي `uq_escrow_award` على `(load_award_id) WHERE load_award_id IS NOT NULL`.
* تحقق حسابي صارم: `total_hold_amount = freight_amount + owner_fee_amount`، مع حفظ `settings_snapshot_version` ونسبتَي العمولة الملتقطتين لمنع الأثر الرجعي.
* قيود `CHECK` على `compensation_sagas` لضمان تطابق حالة الـ `Lease` رباعية الأعمدة أثناء `Processing`.

---

## 3. سكريبت `PostgreSQL DDL` المرجعي

```sql
-- انظر التنفيذ الموحّد الكامل في: database-design/sql/04-init-finance.sql
```
