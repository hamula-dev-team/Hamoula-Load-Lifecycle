# مواصفة الجدول المركزي: `transport_requests.partner_clients` (`PartnerClients`)

> **الحالة:** معتمد (`APPROVED` — تم حسم قرارات `/grill-me`)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md)  
> **الجدول المرتبط:** [01-Loads.md](./01-Loads.md) (`loads.external_client_id`)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الخاصية | القيمة |
|---|---|
| **الاسم المنطقي (`C# Entity`)** | `PartnerClient` |
| **الاسم الفيزيائي (`PostgreSQL`)** | `transport_requests.partner_clients` |
| **الموديول المالك (`Bounded Context`)** | `TransportRequests` (`PartnerPortal` / `Outbound`) |
| **تصنيف الجدول** | `Transactional Master Data (Partner-Isolated)` |
| **الدور الوظيفي** | دفتر عملاء شريك النقل المعزول كلياً؛ يتيح للمكتب اختيار عملائه المتكررين بضغطة زر في وضع `Outbound` وتنظيم الفوترة وكشوفات الحساب. |
| **عدد الأعمدة** | **12 عموداً** (مطابقة كاملة للقاموس الأساسي المعتمد) |

---

## 2. قاموس الأعمدة المفكك (`Decomposed Column Dictionary`)

| # | `C# Property` | `PostgreSQL Column` | `PostgreSQL Type` | `C# / EF Core Type` | `Nullable` | `Default` | من يولده | قابلية التعديل | الخصوصية | الدور الوظيفي والقاعدة |
|---:|---|---|---|---|---|---|---|---|---|---|
| **1** | `PartnerClientId` | `partner_client_id` | `uuid` | `Guid` | `NOT NULL` | `gen_random_uuid()` | Backend (`UUIDv7`) / DB | `Immutable` | `OwnerOnly` | هوية العميل في دفتر الشريك (`PK`)؛ يُخزن في `Loads.ExternalClientId`. |
| **2** | `PartnerAccountId` | `partner_account_id` | `uuid` | `Guid` | `NOT NULL` | — | Backend (Auth Context) | `Immutable` | `OwnerOnly` | حساب شريك النقل المالك للسجل لضمان العزل التام لبيانات كل مكتب عن غيره (مرجع منطقي لـ `identity.accounts`). |
| **3** | `ClientName` | `client_name` | `text` | `string` | `NOT NULL` | — | User | `Mutable` | `OwnerOnly` | الاسم التجاري أو الشخصي للعميل الخارجي (مثل: *«مصنع أسمنت الوحدة»*)؛ ممنوع الفراغ (`btrim(client_name) <> ''`). يُنسخ كـ Snapshot إلى `Loads.ExternalClientName`. |
| **4** | `ClientCode` | `client_code` | `text` | `string?` | `NULL` | `NULL` | User | `Mutable` | `OwnerOnly` | كود العميل المختصر في سجلات المكتب الداخلية (مثل `CL-104`)؛ فريد داخل دفتر نفس الشريك فقط عند إدخاله. |
| **5** | `CommercialRegistrationNumber` | `commercial_registration_number` | `text` | `string?` | `NULL` | `NULL` | User | `Mutable` | `OwnerOnly` | رقم السجل التجاري أو الضريبي للعميل لأغراض الفوترة الرسمية؛ فريد داخل دفتر نفس الشريك عند إدخاله. |
| **6** | `PrimaryContactName` | `primary_contact_name` | `text` | `string?` | `NULL` | `NULL` | User | `Mutable` | `OwnerOnly` | اسم المنسق الإداري/المالي لدى العميل (مختلف عن أمين المخزن الميداني في `LoadLocations`). |
| **7** | `PrimaryContactPhone` | `primary_contact_phone` | `text` | `string?` | `NULL` | `NULL` | User | `Mutable` | `OwnerOnly` | هاتف المنسق الإداري/المالي للتواصل الإداري والمالي بين المكتب وعميله. |
| **8** | `DefaultCityId` | `default_city_id` | `uuid` | `Guid?` | `NULL` | `NULL` | User | `Mutable` | `OwnerOnly` | مدينة المقر الإداري الرئيسي للعميل (`FK -> administration.cities`) لتنظيم كشوفات الحساب (لا تقيّد نقاط التحميل والتفريغ). |
| **9** | `Notes` | `notes` | `text` | `string?` | `NULL` | `NULL` | User | `Mutable` | `OwnerOnly` | ملاحظات داخلية لمكتب النقل (شروط الدفع أو تفضيلات الشحن الخاصة بهذا العميل). |
| **10** | `IsActive` | `is_active` | `boolean` | `bool` | `NOT NULL` | `true` | User / Backend | `Mutable` | `OwnerOnly` | حالة التفعيل؛ `false` لأرشفة العميل ومنع اختياره في شحنات جديدة دون كسر ارتباطه بالشحنات التاريخية. |
| **11** | `CreatedAtUtc` | `created_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | Backend / DB | `Immutable` | `OwnerOnly` | تاريخ إضافة العميل بتوقيت `UTC`. |
| **12** | `UpdatedAtUtc` | `updated_at_utc` | `timestamptz` | `DateTimeOffset` | `NOT NULL` | `now()` | Backend Interceptor | `Mutable` | `OwnerOnly` | تاريخ آخر تعديل بتوقيت `UTC`. |

---

## 3. القيود الفيزيائية (`Physical Constraints`)

* **المفتاح الأساسي (`PK`):** `pk_partner_clients` على `partner_client_id`.
* **المفاتيح الخارجية (`FKs`):**
  * `fk_partner_clients_default_city`: `default_city_id` ← `administration.cities(city_id)` — **`ON DELETE RESTRICT`** (`ADR-DB-001`).
* **المراجع المنطقية المعزولة (`Logical Refs` — بدون `FK`):**
  * `partner_account_id` ← `identity.accounts(account_id)`.
* **قيود التفرد (`Partial Unique Indexes`):**
  * `uq_partner_clients_partner_code`: تفرد جزئي مطبّع على `(partner_account_id, upper(btrim(client_code))) WHERE client_code IS NOT NULL` لمنع تكرار الكود داخل دفتر المكتب نفسه.
  * `uq_partner_clients_partner_cr`: تفرد جزئي مطبّع على `(partner_account_id, upper(btrim(commercial_registration_number))) WHERE commercial_registration_number IS NOT NULL` لمنع تسجيل نفس السجل التجاري مرتين لنفس المكتب.
* **قيود التحقق (`CHECK Constraints`):**
  * `chk_partner_clients_name_nonempty`: `btrim(client_name) <> ''`.
  * `chk_partner_clients_code_nonempty`: `client_code IS NULL OR btrim(client_code) <> ''`.
  * `chk_partner_clients_cr_nonempty`: `commercial_registration_number IS NULL OR btrim(commercial_registration_number) <> ''`.

---

## 4. العلاقات والكاردينالية (`Relationships & Aggregate Boundaries`)

* **`PartnerClients` (`1`) ──▶ `Loads` (`N` عبر `external_client_id`):** علاقة مرجعية اختيارية في وضع `Outbound` فقط، ومحمية بـ **`ON DELETE RESTRICT`** على `loads.external_client_id` بحيث يُمنع الحذف الفيزيائي لأي عميل استُخدم في شحنة، ويُكتفى بأرشفته (`is_active = false`).
* **`Administration.Cities` (`1`) ──▶ `PartnerClients` (`N` عبر `default_city_id`):** علاقة مرجعية وفق `ADR-DB-001`.

---

## 5. الفهارس (`Indexes`) وأنماط الاستعلام

| اسم الفهرس | الأعمدة والشرط | النوع | الاستعلام الذي يخدمه |
|---|---|---|---|
| `uq_partner_clients_partner_code` | `(partner_account_id, upper(btrim(client_code))) WHERE client_code IS NOT NULL` | `Partial UNIQUE` | منع تكرار كود العميل والبحث السريع بالكود داخل دفتر المكتب |
| `uq_partner_clients_partner_cr` | `(partner_account_id, upper(btrim(commercial_registration_number))) WHERE commercial_registration_number IS NOT NULL` | `Partial UNIQUE` | منع تكرار رقم السجل التجاري داخل دفتر المكتب |
| `ix_partner_clients_partner_active` | `(partner_account_id, is_active, client_name)` | `Composite B-Tree` | قائمة عملاء المكتب النشطين في شاشة اختيار العميل وشاشة إدارة الدفتر |

---

## 6. توزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| المسؤولية | أين تُنفذ؟ | التفصيل الهندسي |
|---|---|---|
| عزل بيانات كل مكتب ومنع تكرار `ClientCode` و`CR` ومنع حذف عميل مرتبط بشحنة | **PostgreSQL (`Partial UNIQUE` + `ON DELETE RESTRICT`)** | ضمان ذري في القاعدة حتى عند التزامن من أكثر من موظف داخل المكتب نفسه. |
| فرض العزل بالهوية (`PartnerAccountId == CurrentUser.AccountId`) | **.NET / EF Core (`Query Filter / Handler`)** | يمنع أي مكتب من قراءة أو ربط عميل مملوك لمكتب آخر. |
| نسخ لقطة `ClientName` إلى `Loads.ExternalClientName` | **.NET / EF Core (`Create/Update Load`)** | عند ربط `ExternalClientId`، ينسخ الباك اند `ClientName` إلى `Loads.ExternalClientName` كـ Snapshot تاريخي لا يتأثر بتعديل اسم العميل مستقبلاً. |
| سياسة الحذف الهجينة (حذف فعلي لغير المستخدم / أرشفة للمستخدم) | **.NET / EF Core (`DeletePartnerClientCommand`)** | يتحقق هل يوجد `Loads` مرتبطة بالعميل؛ إن وُجدت يرفض الحذف الفعلي ويعرض خيار الأرشفة (`IsActive = false`). |

---

## 7. مصفوفة المراحل والمنصات الخمس (`Phase & 5-Platform Matrix`)

> **الرموز:** `R` قراءة • `W` إنشاء/تعديل • `M` **محجوب (`Masked`)** • `—` غير متاح.

| المرحلة | الحقول | `Shipper App` | `Shipper Web` | `Partner Web` (`Outbound`) | `Driver App` | `Admin Web` |
|---|---|---|---|---|---|---|
| **خارج الدورة: إدارة دفتر العملاء** | كامل بيانات العميل | `—` | `—` | `R/W` (عملاء مكتبه فقط) | **`M`** | `R` (عند المراجعة/الدعم) |
| **PH01: إنشاء شحنة `Outbound`** | اختيار عميل من الدفتر (`IsActive = true`) | `—` | `—` | `R` + ربط `ExternalClientId` | **`M`** | `R` |
| **PH03–PH09: السوق والتنفيذ والإغلاق** | كافة بيانات `PartnerClients` | `—` | `—` | `R` (المالك فقط) | **`M` دائماً 100%** | `R` |

---

## 8. سكريبت `PostgreSQL DDL` المرجعي

```sql
CREATE TABLE transport_requests.partner_clients (
    partner_client_id               uuid        NOT NULL DEFAULT gen_random_uuid(),
    partner_account_id              uuid        NOT NULL,
    client_name                     text        NOT NULL,
    client_code                     text        NULL,
    commercial_registration_number  text        NULL,
    primary_contact_name            text        NULL,
    primary_contact_phone           text        NULL,
    default_city_id                 uuid        NULL,
    notes                           text        NULL,
    is_active                       boolean     NOT NULL DEFAULT true,
    created_at_utc                  timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_partner_clients PRIMARY KEY (partner_client_id),

    CONSTRAINT fk_partner_clients_default_city FOREIGN KEY (default_city_id)
        REFERENCES administration.cities (city_id) ON DELETE RESTRICT,

    CONSTRAINT chk_partner_clients_name_nonempty CHECK (btrim(client_name) <> ''),
    CONSTRAINT chk_partner_clients_code_nonempty CHECK (client_code IS NULL OR btrim(client_code) <> ''),
    CONSTRAINT chk_partner_clients_cr_nonempty CHECK (
        commercial_registration_number IS NULL OR btrim(commercial_registration_number) <> ''
    )
);

-- Normalized Partner-Scoped Uniqueness & Lookup Indexes
CREATE UNIQUE INDEX uq_partner_clients_partner_code
    ON transport_requests.partner_clients (partner_account_id, upper(btrim(client_code)))
    WHERE client_code IS NOT NULL;

CREATE UNIQUE INDEX uq_partner_clients_partner_cr
    ON transport_requests.partner_clients (partner_account_id, upper(btrim(commercial_registration_number)))
    WHERE commercial_registration_number IS NOT NULL;

CREATE INDEX ix_partner_clients_partner_active
    ON transport_requests.partner_clients (partner_account_id, is_active, client_name);
```
