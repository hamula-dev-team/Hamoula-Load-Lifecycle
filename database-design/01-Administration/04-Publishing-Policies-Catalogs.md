# كتالوجات الإدارة — 4: سياسات خيارات النشر والجمهور ونطاق التوزيع (`administration`)

> **الحالة:** معتمد (`APPROVED` — تم اعتماد تحكم الإدارة بخيارات الظهور مع قصر `PrivateNetworkOnly` و`NetworkThenMarketplace` على شريك النقل فقط)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md) • [01-LoadPublishingCycles-and-Snapshots.md](../03-Marketplace-Awarding/01-LoadPublishingCycles-and-Snapshots.md)  
> **الجداول المشمولة (جدولان):**  
> 1. جدول سياسات جمهور النشر (`PublishingAudiencePolicies` — `administration.publishing_audience_policies`)  
> 2. جدول سياسات نطاق التوزيع (`PublishingDistributionPolicies` — `administration.publishing_distribution_policies`)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الجدول (`C#` / `PostgreSQL`) | الموديول المالك | نوع الجدول | الدور الوظيفي |
|---|---|---|---|
| `PublishingAudiencePolicy` / `administration.publishing_audience_policies` | `Administration` | `Policy Catalog` | يتحكم في إتاحة خيارات الجمهور (`AllProviders`, `IndependentDriversOnly`, `TransportPartnersOnly`) ونصوصها والافتراضي لكل فئة مستخدم (`شاحن فرد`، `شاحن تجاري`، `شريك نقل Outbound`) من `AdminWeb` دون تعديل الكود. |
| `PublishingDistributionPolicy` / `administration.publishing_distribution_policies` | `Administration` | `Policy Catalog` | يتحكم في إتاحة خيارات التوزيع (`OpenMarketplaceOnly`, `PrivateNetworkOnly`, `NetworkThenMarketplace`) ونصوصها — مع قيد صريح يمنع ظهور خيارات الشبكة الخاصة إلا لـ **شريك النقل (`Outbound`) فقط**. |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionaries`)

### أ) جدول سياسات جمهور النشر (`PublishingAudiencePolicies` — `administration.publishing_audience_policies`) — 17 عموداً

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `AudienceCode` | `audience_code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`PK`) | الكود الثابت المربوط بالكود (`AllProviders`, `IndependentDriversOnly`, `TransportPartnersOnly`). |
| **2** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم الظاهر للمستخدم بالعربية (مثل: *«لجميع الناقلين»*). |
| **3** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم الظاهر للمستخدم بالإنجليزية. |
| **4** | `DescriptionAr` | `description_ar` | `text` | `string?` | `NULL` | `NULL` | `Mutable` | نص توضيحي مختصر بالعربية يظهر أسفل الخيار في شاشة النشر. |
| **5** | `DescriptionEn` | `description_en` | `text` | `string?` | `NULL` | `NULL` | `Mutable` | نص توضيحي مختصر بالإنجليزية. |
| **6** | `AllowedForIndividualShipper` | `allowed_for_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | هل يظهر/يُسمح به للشاحن العادي (الفرد)؟ |
| **7** | `IsDefaultForIndividualShipper` | `is_default_for_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | هل هو الخيار الافتراضي للشاحن العادي؟ (بحد أقصى خيار افتراضي واحد). |
| **8** | `AllowedForCommercialShipper` | `allowed_for_commercial_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | هل يظهر/يُسمح به للشاحن التجاري (`CommercialProfile`)؟ |
| **9** | `IsDefaultForCommercialShipper` | `is_default_for_commercial_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | هل هو الخيار الافتراضي للشاحن التجاري؟ |
| **10** | `AllowedForOutboundPartner` | `allowed_for_outbound_partner` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | هل يظهر/يُسمح به لشريك النقل في `Outbound`؟ *(قيد: لا يُسمح بـ `TransportPartnersOnly` في `Outbound`)*. |
| **11** | `IsDefaultForOutboundPartner` | `is_default_for_outbound_partner` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | هل هو الخيار الافتراضي لشريك النقل في `Outbound`؟ |
| **12** | `IconKey` | `icon_key` | `text` | `string?` | `NULL` | `NULL` | `Mutable` | مفتاح الأيقونة في الواجهة. |
| **13** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **14** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | التفعيل العام للخيار على مستوى المنصة. |
| **15** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **16** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل من الإدارة بتوقيت `UTC`. |
| **17** | `UpdatedByAdminUserId` | `updated_by_admin_user_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Mutable` | معرّف الأدمن الذي عدّل السياسة للتدقيق. |

### ب) جدول سياسات نطاق التوزيع (`PublishingDistributionPolicies` — `administration.publishing_distribution_policies`) — 17 عموداً

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# Type` | `Nullable` | `Default` | قابلية التعديل | الدور الوظيفي |
|---:|---|---|---|---|---|---|---|---|
| **1** | `DistributionScopeCode` | `distribution_scope_code` | `text` | `string` | `NOT NULL` | — | `Immutable` (`PK`) | الكود الثابت المربوط بالكود (`OpenMarketplaceOnly`, `PrivateNetworkOnly`, `NetworkThenMarketplace`). |
| **2** | `NameAr` | `name_ar` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم الظاهر بالعربية (مثل: *«شبكتي الخاصة ثم السوق المفتوح»*). |
| **3** | `NameEn` | `name_en` | `text` | `string` | `NOT NULL` | — | `Mutable` | الاسم الظاهر بالإنجليزية. |
| **4** | `DescriptionAr` | `description_ar` | `text` | `string?` | `NULL` | `NULL` | `Mutable` | وصف مختصر بالعربية. |
| **5** | `DescriptionEn` | `description_en` | `text` | `string?` | `NULL` | `NULL` | `Mutable` | وصف مختصر بالإنجليزية. |
| **6** | `AllowedForIndividualShipper` | `allowed_for_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يُسمح فقط لـ `OpenMarketplaceOnly`؛ وممنوع بـ `CHECK` لخيارات الشبكة الخاصة. |
| **7** | `IsDefaultForIndividualShipper` | `is_default_for_individual_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | الافتراضي للشاحن العادي. |
| **8** | `AllowedForCommercialShipper` | `allowed_for_commercial_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | يُسمح فقط لـ `OpenMarketplaceOnly`؛ وممنوع بـ `CHECK` لخيارات الشبكة الخاصة. |
| **9** | `IsDefaultForCommercialShipper` | `is_default_for_commercial_shipper` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | الافتراضي للشاحن التجاري. |
| **10** | `AllowedForOutboundPartner` | `allowed_for_outbound_partner` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | هل يظهر لشريك النقل في `Outbound`؟ (`OpenMarketplaceOnly`, `PrivateNetworkOnly`, `NetworkThenMarketplace`). |
| **11** | `IsDefaultForOutboundPartner` | `is_default_for_outbound_partner` | `boolean` | `bool` | `NOT NULL` | `false` | `Mutable` | الافتراضي لشريك النقل في `Outbound`. |
| **12** | `IconKey` | `icon_key` | `text` | `string?` | `NULL` | `NULL` | `Mutable` | مفتاح الأيقونة في الواجهة. |
| **13** | `SortOrder` | `sort_order` | `integer` | `int` | `NOT NULL` | `0` | `Mutable` | ترتيب العرض. |
| **14** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | `Mutable` | التفعيل العام للخيار. |
| **15** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Immutable` | تاريخ الإضافة بتوقيت `UTC`. |
| **16** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | `Mutable` | تاريخ آخر تعديل بتوقيت `UTC`. |
| **17** | `UpdatedByAdminUserId` | `updated_by_admin_user_id` | `uuid` | `Guid?` | `NULL` | `NULL` | `Mutable` | معرّف الأدمن الذي عدّل السياسة. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **حصر الأكواد بالكود التشغيلي:**
  * `audience_code IN ('AllProviders', 'IndependentDriversOnly', 'TransportPartnersOnly')`.
  * `distribution_scope_code IN ('OpenMarketplaceOnly', 'PrivateNetworkOnly', 'NetworkThenMarketplace')`.
* **منع الافتراضي لخيار غير مسموح به:** `is_default_* = true => allowed_for_* = true`.
* **تفرد الافتراضي (`Partial Unique Indexes`):** لكل فئة مستخدم (`IndividualShipper` / `CommercialShipper` / `OutboundPartner`) خيار افتراضي واحد فقط كحد أقصى في كل جدول.
* **حماية قواعد العمل الثابتة بـ `CHECK`:**
  * **قصر `PrivateNetworkOnly` و`NetworkThenMarketplace` على شريك النقل فقط:**
    `distribution_scope_code = 'OpenMarketplaceOnly' OR (allowed_for_individual_shipper = false AND allowed_for_commercial_shipper = false)` *(فلا يستطيع حتى خطأ إداري إظهار خيارات الشبكة الخاصة للشاحنين!)*.
  * **منع استهداف `TransportPartnersOnly` في `Outbound`:**
    `audience_code <> 'TransportPartnersOnly' OR allowed_for_outbound_partner = false` (`CONF-02`).

---

## 4. العلاقات والكاردينالية

* **`PublishingAudiencePolicies` (`1`) ──▶ `Marketplace.LoadPublishingCycles` (`N`):** ربط `Cross-Schema FK` (`ON DELETE RESTRICT`) وفق `ADR-DB-001`.
* **`PublishingDistributionPolicies` (`1`) ──▶ `Marketplace.LoadPublishingCycles` (`N`):** ربط `Cross-Schema FK` (`ON DELETE RESTRICT`) وفق `ADR-DB-001`.

---

## 5. الفهارس (`Indexes`)

| اسم الفهرس | الجدول والأعمدة | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `uq_pap_default_individual` / `_commercial` / `_outbound` | `publishing_audience_policies` (`WHERE is_default_* = true`) | `Partial UNIQUE` | ضمان وجود خيار جمهور افتراضي واحد فقط لكل فئة |
| `uq_pdp_default_individual` / `_commercial` / `_outbound` | `publishing_distribution_policies` (`WHERE is_default_* = true`) | `Partial UNIQUE` | ضمان وجود نطاق توزيع افتراضي واحد فقط لكل فئة |
| `ix_pap_active_sort` / `ix_pdp_active_sort` | `(is_active, sort_order)` | `Composite B-Tree` | جلب الخيارات المفعلة مرتبة للواجهات وللمزامنة |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| حصر الأكواد، قصر `NetworkThenMarketplace` على شريك النقل، وتفرد الافتراضي | **PostgreSQL (`CHECK` / `Partial UNIQUE` / `FK`)** | حماية قطعية ضد أي خطأ إعداد من لوحة التحكم. |
| إرجاع الخيارات المناسبة لشاشة النشر (`GET /publishing-options`) | **.NET / Backend API** | يفحص نوع الحساب (`IndividualShipper` / `CommercialShipper` / `PartnerOutbound`) ويعيد فقط الصفوف المفعلة (`IsActive = true AND AllowedFor* = true`)، فإذا كان خياراً واحداً فقط يختاره التطبيق تلقائياً ولا يعرض قائمة؛ ومع إغلاق `CONF-01` تتيح البذرة الخيارات الثلاثة للشاحن العادي والتجاري مع بقاء التحكم الكامل لـ `SuperAdmin`. |
| التحقق عند بوابة النشر (`PH02-F02`) ورفع `CatalogVersions` | **.NET / EF Core (`Publish Gate`)** | يرفض الباك اند أي طلب نشر يرسل `Audience` أو `DistributionScope` غير مسموح لفئة حساب المرسل، وترفع الإدارة `catalog_versions` عند أي تعديل في السياسات. |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

| الاستخدام | `Shipper App` | `Shipper Web` | `Partner Web` | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|
| **إدارة سياسات الظهور والافتراضي والنصوص** | `—` | `—` | `—` | `—` | `R/W` |
| **PH02: عرض خيارات الجمهور (`Audience`) عند النشر** | `R` (غالباً تلقائي للفرد أو خيارات للتاجر) | `R` (خيارات التاجر المفعلة) | `R` (خيارات `Outbound` المفعلة فقط) | `—` | `R` |
| **PH02: عرض خيارات التوزيع (`NetworkThenMarketplace`)** | `—` (`OpenMarketplaceOnly` فقط) | `—` (`OpenMarketplaceOnly` فقط) | `R` (يشمل `PrivateNetworkOnly` و`NetworkThenMarketplace`) | `—` | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

```sql
-- 1. Publishing Audience Policies
CREATE TABLE administration.publishing_audience_policies (
    audience_code                   text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    description_ar                  text        NULL,
    description_en                  text        NULL,

    allowed_for_individual_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_individual_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_commercial_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_commercial_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_outbound_partner    boolean     NOT NULL DEFAULT false,
    is_default_for_outbound_partner boolean     NOT NULL DEFAULT false,

    icon_key                        text        NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_by_admin_user_id        uuid        NULL,

    CONSTRAINT pk_publishing_audience_policies PRIMARY KEY (audience_code),
    CONSTRAINT chk_pap_code CHECK (audience_code IN (
        'AllProviders', 'IndependentDriversOnly', 'TransportPartnersOnly'
    )),
    CONSTRAINT chk_pap_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> ''),
    CONSTRAINT chk_pap_default_requires_allowed CHECK (
        (is_default_for_individual_shipper = false OR allowed_for_individual_shipper = true) AND
        (is_default_for_commercial_shipper = false OR allowed_for_commercial_shipper = true) AND
        (is_default_for_outbound_partner   = false OR allowed_for_outbound_partner   = true)
    ),
    CONSTRAINT chk_pap_outbound_forbids_partners CHECK (
        audience_code <> 'TransportPartnersOnly' OR allowed_for_outbound_partner = false
    )
);

CREATE UNIQUE INDEX uq_pap_default_individual
    ON administration.publishing_audience_policies (is_default_for_individual_shipper)
    WHERE is_default_for_individual_shipper = true;

CREATE UNIQUE INDEX uq_pap_default_commercial
    ON administration.publishing_audience_policies (is_default_for_commercial_shipper)
    WHERE is_default_for_commercial_shipper = true;

CREATE UNIQUE INDEX uq_pap_default_outbound
    ON administration.publishing_audience_policies (is_default_for_outbound_partner)
    WHERE is_default_for_outbound_partner = true;

CREATE INDEX ix_pap_active_sort
    ON administration.publishing_audience_policies (is_active, sort_order);

-- 2. Publishing Distribution Scope Policies
CREATE TABLE administration.publishing_distribution_policies (
    distribution_scope_code         text        NOT NULL,
    name_ar                         text        NOT NULL,
    name_en                         text        NOT NULL,
    description_ar                  text        NULL,
    description_en                  text        NULL,

    allowed_for_individual_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_individual_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_commercial_shipper  boolean     NOT NULL DEFAULT false,
    is_default_for_commercial_shipper boolean   NOT NULL DEFAULT false,
    allowed_for_outbound_partner    boolean     NOT NULL DEFAULT false,
    is_default_for_outbound_partner boolean     NOT NULL DEFAULT false,

    icon_key                        text        NULL,
    sort_order                      integer     NOT NULL DEFAULT 0,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_by_admin_user_id        uuid        NULL,

    CONSTRAINT pk_publishing_distribution_policies PRIMARY KEY (distribution_scope_code),
    CONSTRAINT chk_pdp_code CHECK (distribution_scope_code IN (
        'OpenMarketplaceOnly', 'PrivateNetworkOnly', 'NetworkThenMarketplace'
    )),
    CONSTRAINT chk_pdp_names_nonempty CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> ''),
    CONSTRAINT chk_pdp_default_requires_allowed CHECK (
        (is_default_for_individual_shipper = false OR allowed_for_individual_shipper = true) AND
        (is_default_for_commercial_shipper = false OR allowed_for_commercial_shipper = true) AND
        (is_default_for_outbound_partner   = false OR allowed_for_outbound_partner   = true)
    ),
    -- Private network scopes are strictly reserved for Transport Partners only
    CONSTRAINT chk_pdp_network_partners_only CHECK (
        distribution_scope_code = 'OpenMarketplaceOnly'
        OR (allowed_for_individual_shipper = false AND allowed_for_commercial_shipper = false)
    )
);

CREATE UNIQUE INDEX uq_pdp_default_individual
    ON administration.publishing_distribution_policies (is_default_for_individual_shipper)
    WHERE is_default_for_individual_shipper = true;

CREATE UNIQUE INDEX uq_pdp_default_commercial
    ON administration.publishing_distribution_policies (is_default_for_commercial_shipper)
    WHERE is_default_for_commercial_shipper = true;

CREATE UNIQUE INDEX uq_pdp_default_outbound
    ON administration.publishing_distribution_policies (is_default_for_outbound_partner)
    WHERE is_default_for_outbound_partner = true;

CREATE INDEX ix_pdp_active_sort
    ON administration.publishing_distribution_policies (is_active, sort_order);
```
