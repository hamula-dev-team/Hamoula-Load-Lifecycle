# مواصفة الجدول المركزي: `transport_requests.load_attachments` (`LoadAttachments` — `PH01-F06`)

> **الحالة:** معتمد (`APPROVED` — تم حسم قرارات `/grill-me` ومواءمة التصعيد #5 من المرجع الوظيفي)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md)  
> **جدول الجذر المرتبط:** [01-Loads.md](./01-Loads.md) (`transport_requests.loads`)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الخاصية | القيمة |
|---|---|
| **الاسم المنطقي (`C# Entity`)** | `LoadAttachment` |
| **الاسم الفيزيائي (`PostgreSQL`)** | `transport_requests.load_attachments` |
| **الموديول المالك (`Bounded Context`)** | `TransportRequests` (`PH01-F06`) |
| **الدور في الـ `Aggregate`** | كيان تابع لـ `Load` (`Child Entity`, `1:N`) — يدير كلاً من **صور البضاعة (`CargoPhoto`)** الظاهرة في السوق و**الوثائق الداعمة (`SupportingDocument`)** المحجوبة حتى اكتمال `100% Escrow Hold`. |
| **تصنيف الجدول** | `Transactional Child Metadata (Object Storage Backed)` |
| **عدد الأعمدة** | **23 عموداً** *(شاملة 3 أعمدة للعزل الإداري للمرفقات المخالفة)* |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionary`)

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# / EF Core Type` | `Nullable` | `Default` | من يولده | قابلية التعديل | الخصوصية | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|---|---|
| **1** | `AttachmentId` | `attachment_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | Backend (`UUIDv7`) / DB | `Immutable` | `Conditional` | هوية المرفق الرسمية (`PK`). |
| **2** | `LoadId` | `load_id` | `uuid` | `Guid` | `NOT NULL` | — | Backend | `Immutable` | `Conditional` | رابط الشحنة (`FK -> transport_requests.loads`). |
| **3** | `UploadedByAccountId` | `uploaded_by_account_id` | `uuid` | `Guid` | `NOT NULL` | — | Backend (Auth Context) | `Immutable` | `Internal` | الحساب الذي رفع المرفق (مرجع منطقي لـ `identity.accounts`). |
| **4** | `AttachmentCategory` | `attachment_category` | `text` | `AttachmentCategory` (enum) | `NOT NULL` | — | User / Backend | `Immutable` | `Conditional` | الفئة الفاصلة في الأمان: `CargoPhoto` (صورة بضاعة عامة في السوق) أو `SupportingDocument` (وثيقة سرية محجوبة قبل الضمان 100%). |
| **5** | `DocumentTypeId` | `document_type_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PostEscrow` | نوع الوثيقة (`FK -> administration.document_types`: إذن صرف، إذن تسليم حاوية `DO`، تصريح ميناء `GatePass`، قائمة تعبئة، بيان جمركي، تصريح مرور، فاتورة تشغيلية، أو `OTHER`). إلزامي مع `SupportingDocument` و`NULL` مع `CargoPhoto`. |
| **6** | `CustomDocumentTypeName` | `custom_document_type_name` | `text` | `string?` | `NULL` | `NULL` | User | `DraftOrPreAward` | `PostEscrow` | اسم نوع الوثيقة المخصص؛ يُملأ إجبارياً فقط عند اختيار `DocumentType = OTHER` (`RequiresCustomDescription = true`). |
| **7** | `DisplayOrder` | `display_order` | `integer` | `int` | `NOT NULL` | `1` | Backend / User | `DraftOrPreAward` | `Conditional` | ترتيب العرض (`>= 1`)؛ في `CargoPhoto` تمثل الصورة رقم `1` صورة الغلاف في بطاقة السوق. |
| **8** | `OriginalFileName` | `original_file_name` | `text` | `string` | `NOT NULL` | — | Client / Backend | `Immutable` | `Conditional` | اسم الملف الأصلي للعرض بعد تنظيفه من المسارات والمحارف الخطرة. |
| **9** | `MimeType` | `mime_type` | `text` | `string` | `NOT NULL` | — | Backend (`Magic Bytes`) | `Immutable` | `Internal` | نوع المحتوى التقني المتحقق منه: `image/jpeg`, `image/png`, `image/webp` للصور؛ أو `application/pdf`, `image/jpeg`, `image/png` للوثائق. |
| **10** | `FileExtension` | `file_extension` | `text` | `string` | `NOT NULL` | — | Backend | `Immutable` | `Internal` | الامتداد المطابق بأحرف صغيرة (`jpg`, `jpeg`, `png`, `webp`, `pdf`). |
| **11** | `FileSizeBytes` | `file_size_bytes` | `bigint` | `long` | `NOT NULL` | — | Backend / Storage | `Immutable` | `Internal` | حجم الملف بالبايت (`> 0` وبحد أقصى `10 MB` = `10,485,760` لـ `CargoPhoto` و`25 MB` = `26,214,400` لـ `SupportingDocument`). |
| **12** | `FileHashSha256` | `file_hash_sha256` | `char(64)` | `string?` | `NULL` | `NULL` | Storage / Backend | `SetOnce` | `Internal` | بصمة الملف `SHA-256` تُثبّت بعد اكتمال الرفع لمنع تكرار رفع نفس الملف في نفس الشحنة والتحقق من سلامته. |
| **13** | `StorageBucket` | `storage_bucket` | `text` | `string` | `NOT NULL` | — | Backend Config | `Immutable` | `Internal` | اسم حاوية/مخزن الملفات السحابي الخاص (`Private S3 / R2 / Azure Blob`). |
| **14** | `StorageObjectKey` | `storage_object_key` | `text` | `string` | `NOT NULL` | — | Backend | `Immutable` | `Internal` | المفتاح الفريد للملف داخل المخزن السحابي (لا تُخزن روابط عامة دائمة؛ بل يولّد الباك اند روابط `Pre-Signed URLs` مؤقتة عند الطلب). |
| **15** | `UploadStatus` | `upload_status` | `text` | `AttachmentUploadStatus` | `NOT NULL` | `'PendingUpload'` | Backend / Callback | `Mutable` | `Internal` | مرحلة الرفع: `PendingUpload` ← `Uploaded` ← `Failed`. لا يُعرض أو يُحسب في الجاهزية أي مرفق لم يصل إلى `Uploaded`. |
| **16** | `ScanStatus` | `scan_status` | `text` | `AttachmentScanStatus` | `NOT NULL` | `'Pending'` | Security Scanner / Admin | `Mutable` | `Internal` | حالة الفحص والرقابة: `Pending` ← `Clean` ← `Quarantined`. يُمنع عرض الملف في السوق أو للسائق إلا إذا كان `Clean`؛ ومع `Quarantined` يُلزم توثيق `QuarantinedReason`. |
| **17–19** | `QuarantinedReason` / `ModeratedByAdminUserId` / `ModeratedAtUtc` | `quarantined_reason`, `moderated_by_admin_user_id`, `moderated_at_utc` | `text`, `uuid`, `timestamptz` | `string?`, `Guid?`, `DateTimeOffset?` | `NULL` | `NULL` | Admin Moderation | `Mutable` | `Internal` | حقول العزل الإداري للمرفقات المخالفة أو المزورة (`QuarantinedReason` إلزامي مع `Quarantined`). |
| **17** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | Backend / DB | `Immutable` | `Conditional` | وقت تسجيل طلب الرفع بتوقيت `UTC`. |
| **18** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | Backend Interceptor | `Mutable` | `Internal` | وقت آخر تحديث لحالة الرفع أو الفحص أو الترتيب. |
| **19** | `IsDeleted` | `is_deleted` | `boolean` | `bool` | `NOT NULL` | `false` | Backend | `Mutable` | `Internal` | الحذف المنطقي للمرفقات الملغاة أو المحذوفة من شحنات سبق نشرها (مع تنظيف الكائن السحابي وفق سياسة الاحتفاظ). |
| **20** | `DeletedAtUtc` | `deleted_at_utc` | `timestamptz` | `DateTimeOffset?` | `NULL` | `NULL` | Backend | `Mutable` | `Internal` | وقت الحذف المنطقي بتوقيت `UTC`. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **المفتاح الأساسي (`PK`):** `pk_load_attachments` على `attachment_id`.
* **المفاتيح الخارجية (`FKs`):**
  * `fk_load_attachments_load`: `load_id` ← `transport_requests.loads(load_id)` — **`ON DELETE CASCADE`** *(عند `Hard Delete` لمسودة لم تُنشر)*.
  * `fk_load_attachments_doc_type`: `document_type_id` ← `administration.document_types(document_type_id)` — **`ON DELETE RESTRICT`** (`ADR-DB-001`).
* **المراجع المنطقية المعزولة (`Logical Refs` — بدون `FK`):**
  * `uploaded_by_account_id` ← `identity.accounts(account_id)`.
* **قيود التفرد (`Unique & Partial Unique Indexes`):**
  * `uq_load_attachments_storage_object`: تفرد تام على `(storage_bucket, storage_object_key)`.
  * `uq_load_attachments_load_hash`: تفرد جزئي على `(load_id, file_hash_sha256) WHERE file_hash_sha256 IS NOT NULL AND is_deleted = false` لمنع تكرار نفس الملف داخل نفس الشحنة.
  * `uq_load_attachments_display_order`: تفرد جزئي على `(load_id, attachment_category, display_order) WHERE is_deleted = false`.
* **قيود التحقق (`CHECK Constraints`):**
  * `chk_load_attachments_category`: `attachment_category IN ('CargoPhoto', 'SupportingDocument')`.
  * `chk_load_attachments_doc_type_rule`: ربط إلزامية `document_type_id` بفئة `SupportingDocument` ومنعها تماماً مع `CargoPhoto`.
  * `chk_load_attachments_mime_by_category`: حصر `CargoPhoto` في (`image/jpeg`, `image/png`, `image/webp`) وحصر `SupportingDocument` في (`application/pdf`, `image/jpeg`, `image/png`) مع تطابق الامتداد.
  * `chk_load_attachments_file_size`: `file_size_bytes > 0` مع `10 MB` (`10485760`) لـ `CargoPhoto` و`25 MB` (`26214400`) لـ `SupportingDocument`.
  * `chk_load_attachments_upload_status`: `upload_status IN ('PendingUpload', 'Uploaded', 'Failed')`.
  * `chk_load_attachments_scan_status`: `scan_status IN ('Pending', 'Clean', 'Quarantined')`.
  * `chk_load_attachments_moderation`: إلزامية `quarantined_reason` عند الحالة `Quarantined`.
  * `chk_load_attachments_soft_delete`: `(is_deleted = false AND deleted_at_utc IS NULL) OR (is_deleted = true AND deleted_at_utc IS NOT NULL)`.

---

## 4. العلاقات والكاردينالية (`Relationships & Aggregate Boundaries`)

* **`Loads` (`1`) ──▶ `LoadAttachments` (`N`):** كل شحنة قد تحتوي على `0..N` صور بضاعة و`0..N` وثائق داعمة.
* **`Administration.DocumentTypes` (`1`) ──▶ `LoadAttachments` (`N`):** علاقة مرجعية اختيارية وفق `ADR-DB-001` للوثائق الداعمة.
* **`Administration.CargoCategories` (`IsPhotoRequired`) ──▶ قاعدة النشر لـ `LoadAttachments`:** اشتراط وجود صورة واحدة صالحة على الأقل (`CargoPhoto` + `Uploaded` + `Clean`) يُفحص ديناميكياً من `CargoCategories.IsPhotoRequired`.

---

## 5. الفهارس (`Indexes`) وأنماط الاستعلام

| اسم الفهرس | الأعمدة والشرط | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `uq_load_attachments_storage_object` | `(storage_bucket, storage_object_key)` | `UNIQUE B-Tree` | ضمان عدم تصادم مفاتيح الكائنات في المخزن السحابي |
| `uq_load_attachments_load_hash` | `(load_id, file_hash_sha256) WHERE file_hash_sha256 IS NOT NULL AND is_deleted = false` | `Partial UNIQUE` | منع تكرار رفع نفس الملف داخل الشحنة |
| `uq_load_attachments_display_order` | `(load_id, attachment_category, display_order) WHERE is_deleted = false` | `Partial UNIQUE` | ضمان ترتيب سليم لصور الغلاف والوثائق |
| `ix_load_attachments_active_read` | `(load_id, attachment_category, upload_status, scan_status, display_order) WHERE is_deleted = false` | `Partial Composite` | جلب المرفقات الجاهزة والسليمة (`Uploaded` + `Clean`) في بطاقة السوق وبعد الضمان |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| مطابقة الفئة مع الصيغ والامتدادات (`MimeType`) وقواعد `DocumentTypeId` والـ Hash | **PostgreSQL (`CHECK` / `Partial UNIQUE`)** | حماية ذرية تمنع حفظ وثيقة بدون نوعها أو صورة بصيغة `PDF`. |
| توليد روابط الرفع المباشر ثم التحقق من البصمة (`Magic Bytes`) وحساب `SHA-256` | **.NET / Storage Worker** | استلام إشعار اكتمال الرفع، فحص البصمة الحقيقية للملف، وتشغيل الفحص الأمني قبل الترقية إلى `Clean`. |
| شرط إلزامية الصور (`CargoCategories.IsPhotoRequired`) وحدود العدد/الحجم | **.NET / EF Core (`PH02-F01 Validator`)** | عند محاولة النشر، يتحقق من `CargoCategories.IsPhotoRequired`: إن كانت `true` يشترط وجود `>= 1` صف بحالة `CargoPhoto + Uploaded + Clean`. |
| توليد روابط التحميل المؤقتة وسحب الوصول (`Pre-Signed URLs & Revocation`) | **.NET / API Endpoint** | * لـ `CargoPhoto`: تُمنح روابط عرض في السوق وبعد الترسية.<br>* لـ `SupportingDocument`: **لا تُمنح أي روابط** قبل تحقق `Awarded + 100% Escrow Hold` (ولـ `FleetDriver` بعد تأكيد استلامه المعتمد)، وتُرفض الطلبات فوراً عند إلغاء الإسناد أو استبدال السائق أو `PendingAdminReview`. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

> **الرموز:** `R` قراءة • `W` رفع/حذف • `M` **محجوب (`Masked` — لا يظهر ولا تُمنح روابطه)** • `—` غير متاح.

| المرحلة | الفئة | `Shipper App` (فرد/تاجر) | `Shipper Web` (تاجر) | `Partner Web` (`Outbound` / شريك) | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|---|
| **PH01: الإنشاء والمسودة** | `CargoPhoto` | `R/W` | `R/W` | `R/W` | `—` | `R` |
| **PH01: الإنشاء والمسودة** | `SupportingDocument` | `R/W` (اختياري) | `R/W` (اختياري) | `R/W` (اختياري) | `—` | `R` |
| **PH02–PH04: السوق والترسية وقبل الضمان** | `CargoPhoto` (`Clean`) | `R` (المالك) | `R` (المالك) | `R` (المالك/المنافس) | `R` (تظهر في السوق وبعد `Awarded`) | `R` |
| **PH02–PH04: السوق والترسية وقبل الضمان** | `SupportingDocument` | `R` (المالك) | `R` (المالك) | `R` (المالك فقط في `Outbound`) | **`M` محجوب 100%** | `R` |
| **PH05–PH08: بعد `100% Escrow Hold`** | `SupportingDocument` (`Clean`) | `R` | `R` | `R` | `R` (روابط مؤقتة للسائق الفائز/المسند فقط، وتُسحب عند الإلغاء/الاستبدال) | `R` |
| **PH09: الإغلاق والأرشفة** | كافة المرفقات السليمة | `R` | `R` | `R` | `R` (ضمن صلاحية أرشيف رحلته وفق السياسة) | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

```sql
CREATE TABLE transport_requests.load_attachments (
    attachment_id               uuid        NOT NULL DEFAULT gen_random_uuid(),
    load_id                     uuid        NOT NULL,
    uploaded_by_account_id      uuid        NOT NULL,
    attachment_category         text        NOT NULL,
    document_type_id            uuid        NULL,
    custom_document_type_name   text        NULL,
    display_order               integer     NOT NULL DEFAULT 1,

    -- File Metadata & Security Validation
    original_file_name          text        NOT NULL,
    mime_type                   text        NOT NULL,
    file_extension              text        NOT NULL,
    file_size_bytes             bigint      NOT NULL,
    file_hash_sha256            char(64)    NULL,

    -- Private Cloud Object Storage Reference (No Public Permanent URLs)
    storage_bucket              text        NOT NULL,
    storage_object_key          text        NOT NULL,
    upload_status               text        NOT NULL DEFAULT 'PendingUpload',
    scan_status                 text        NOT NULL DEFAULT 'Pending',
    quarantined_reason          text        NULL,
    moderated_by_admin_user_id  uuid        NULL,
    moderated_at_utc            timestamptz NULL,

    -- Audit & Soft Delete
    created_at_utc              timestamptz NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz NOT NULL DEFAULT now(),
    is_deleted                  boolean     NOT NULL DEFAULT false,
    deleted_at_utc              timestamptz NULL,

    CONSTRAINT pk_load_attachments PRIMARY KEY (attachment_id),

    CONSTRAINT fk_load_attachments_load FOREIGN KEY (load_id)
        REFERENCES transport_requests.loads (load_id) ON DELETE CASCADE,
    CONSTRAINT fk_load_attachments_doc_type FOREIGN KEY (document_type_id)
        REFERENCES administration.document_types (document_type_id) ON DELETE RESTRICT,

    CONSTRAINT chk_load_attachments_category CHECK (
        attachment_category IN ('CargoPhoto', 'SupportingDocument')
    ),
    CONSTRAINT chk_load_attachments_doc_type_rule CHECK (
        (attachment_category = 'CargoPhoto' AND document_type_id IS NULL AND custom_document_type_name IS NULL)
        OR
        (attachment_category = 'SupportingDocument' AND document_type_id IS NOT NULL)
    ),
    CONSTRAINT chk_load_attachments_display_order CHECK (display_order >= 1),
    CONSTRAINT chk_load_attachments_filename_nonempty CHECK (btrim(original_file_name) <> ''),
    CONSTRAINT chk_load_attachments_mime_by_category CHECK (
        (
            attachment_category = 'CargoPhoto'
            AND mime_type IN ('image/jpeg', 'image/png', 'image/webp')
            AND file_extension IN ('jpg', 'jpeg', 'png', 'webp')
        )
        OR
        (
            attachment_category = 'SupportingDocument'
            AND mime_type IN ('application/pdf', 'image/jpeg', 'image/png')
            AND file_extension IN ('pdf', 'jpg', 'jpeg', 'png')
        )
    ),
    CONSTRAINT chk_load_attachments_file_size CHECK (
        file_size_bytes > 0
        AND (
            (attachment_category = 'CargoPhoto' AND file_size_bytes <= 10485760)
            OR
            (attachment_category = 'SupportingDocument' AND file_size_bytes <= 26214400)
        )
    ),
    CONSTRAINT chk_load_attachments_upload_status CHECK (
        upload_status IN ('PendingUpload', 'Uploaded', 'Failed')
    ),
    CONSTRAINT chk_load_attachments_scan_status CHECK (
        scan_status IN ('Pending', 'Clean', 'Quarantined')
    ),
    CONSTRAINT chk_load_attachments_moderation CHECK (
        scan_status <> 'Quarantined' OR btrim(COALESCE(quarantined_reason, '')) <> ''
    ),
    CONSTRAINT chk_load_attachments_soft_delete CHECK (
        (is_deleted = false AND deleted_at_utc IS NULL) OR
        (is_deleted = true  AND deleted_at_utc IS NOT NULL)
    )
);

-- Indexes
CREATE UNIQUE INDEX uq_load_attachments_storage_object
    ON transport_requests.load_attachments (storage_bucket, storage_object_key);

CREATE UNIQUE INDEX uq_load_attachments_load_hash
    ON transport_requests.load_attachments (load_id, file_hash_sha256)
    WHERE file_hash_sha256 IS NOT NULL AND is_deleted = false;

CREATE UNIQUE INDEX uq_load_attachments_display_order
    ON transport_requests.load_attachments (load_id, attachment_category, display_order)
    WHERE is_deleted = false;

CREATE INDEX ix_load_attachments_active_read
    ON transport_requests.load_attachments (load_id, attachment_category, upload_status, scan_status, display_order)
    WHERE is_deleted = false;

CREATE INDEX ix_load_attachments_custom_doc_type
    ON transport_requests.load_attachments (load_id)
    WHERE custom_document_type_name IS NOT NULL AND is_deleted = false;
```
