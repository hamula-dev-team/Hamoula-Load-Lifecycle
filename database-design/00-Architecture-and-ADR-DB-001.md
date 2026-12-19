# المرجع التأسيسي لمعايير قاعدة البيانات المركزية (`PostgreSQL + EF Core`)

> **الحالة:** معتمد (`APPROVED`)  
> **النطاق:** كافة موديولات وجداول منصة **حمولة (`Hamoola`)**  
> **المرجع المعماري الأعلى:** `hamoola-for-me/.agent/rules/01-backend-architecture.md`

---

## 1. المبادئ التأسيسية (`Database-First Standards`)

1. **تسمية الجداول والأعمدة (`Naming Convention`):**
   * في **PostgreSQL:** تُكتب أسماء الـ Schemas والجداول والأعمدة والقيود والفهارس بصيغة `snake_case` (مثل `transport_requests.loads`، `load_id`، `owner_account_id`) لتفادي الحاجة لعلامات الاقتباس المزدوجة في استعلامات SQL.
   * في **C# / EF Core:** تُكتب الكيانات والخصائص بصيغة `PascalCase` (مثل `Load`، `LoadId`، `OwnerAccountId`) ويُربطان تلقائياً عبر `UseSnakeCaseNamingConvention()` في `DbContext`.
   * تُوثَّق الأسماء في القواميس بالصيغتين (`Logical C# Name` + `Physical PostgreSQL Name`) لمنع أي التباس.

2. **توزيع الـ `Schemas` (عزل الموديولات — `Modular Monolith`):**
   | الموديول (`Bounded Context`) | `PostgreSQL Schema` | الجداول الرئيسية (أمثلة) |
   |---|---|---|
   | `Administration` (الكتالوجات والإعدادات المرجعية) | `administration` | `catalog_versions`, `countries`, `regions`, `cities`, `districts`, `cargo_categories`, `measurement_units`, `packaging_units`, `document_types`, `truck_types`, `body_types`, `trailer_types`, `vehicle_presets`, `handling_requirements`, `handling_requirement_body_types`, `currencies`, `publishing_audience_policies`, `publishing_distribution_policies`, `pricing_mode_policies`, `actor_operation_policies`, `system_settings`, `system_settings_audit_log` |
   | `TransportRequests` | `transport_requests` | `loads`, `load_items`, `load_locations`, `load_handling_requirements`, `load_status_history`, `load_attachments`, `partner_clients` |
   | `Marketplace` (`PH02–PH04`) | `marketplace` | `load_publishing_cycles`, `load_publishing_snapshots`, `bids`, `bid_revision_history`, `load_awards`, `load_reversal_requests` |
   | `Finance` (`PH05 & PH08` — معتمد) | `finance` | `wallets`, `ledger_accounts`, `ledger_commits`, `ledger_entries`, `compensation_sagas`, `saga_execution_attempts`, `outbox_messages`, `escrow_operations`, `financial_providers`, `financial_provider_configurations`, `platform_financial_accounts`, `user_financial_accounts`, `wallet_topup_requests`, `payout_requests` |
   | `Execution` (قيد التوثيق) | `execution` | `trips`, `trip_stops`, `driver_assignments`, `epod_records` |
   | `PartnerNetwork` (قيد التوثيق) | `partner_network` | `driver_network_invitations`, `driver_network_memberships` |

3. **المفاتيح والتوقيت والتزامن:**
   * **المفاتيح الأساسية (`PK`):** `uuid` — يُفضّل توليد **`UUIDv7`** من الباك اند (للحفاظ على ترتيب الإدراج ومنع تشتت الفهارس B-Tree في PostgreSQL، مع بقاء `gen_random_uuid()` متاحاً كاحتياط في قاعدة البيانات عند اللزوم).
   * **التوقيت:** جميع الأعمدة الزمنية من نوع `timestamptz` وبتوقيت `UTC` حصراً (`*_utc`).
   * **قيم الـ Enum:** تُخزن كـ `text` مع `CHECK constraint` بدلاً من PostgreSQL Native `ENUM` لتسهيل إضافة حالات جديدة في `Migrations` دون قفل أو إعادة بناء النوع في PostgreSQL.
   * **التزامن التفاؤلي (`Optimistic Concurrency`):** يُستخدم `draft_version` (`integer >= 1` وموسوم بـ `[ConcurrencyCheck]` في EF Core) مع عمود النظام `xmin` عند الحاجة.
   * **الجغرافيا:** تفعيل إضافة **`PostGIS`** (`GEOGRAPHY(Point, 4326)`) مع فهرس `GIST` لنقاط المحطات في `LoadLocations` لدعم البحث الجغرافي السريع (رادار السائقين ورحلات العودة).

---

## 2. القرار المعماري المعتمد `ADR-DB-001`: سياسة `Cross-Schema Foreign Keys`

* **الحالة:** `APPROVED` (معتمد بتاريخ 2026-12-14)
* **المشكلة:** تنص قاعدة `01-backend-architecture.md` على عزل الموديولات بـ `Schema` و`DbContext` مستقل ومنع `Cross-Schema FK` و`Cross-Schema JOIN` إلا بموافقة `ADR`. وفي الوقت نفسه يعتمد جدول `Loads` وحده على 8 مراجع كتالوج ثابتة من موديول `Administration` (تصل إلى 12 مرجعاً مع `LoadItems` و`LoadLocations`).
* **القرار:**
  1. **يُسمح بـ `Cross-Schema FK` (`ON DELETE RESTRICT`)** حصراً من الجداول التشغيلية (مثل `transport_requests.*`) نحو **جداول الكتالوجات المرجعية الثابتة أو بطيئة التغير** التي تديرها الإدارة في `administration.*`:
     * `countries`, `regions`, `cities`, `districts`, `cargo_categories`, `measurement_units`, `packaging_units`, `document_types`, `truck_types`, `body_types`, `trailer_types`, `vehicle_presets`, `handling_requirements`, `currencies`, `publishing_audience_policies`, `publishing_distribution_policies`, `pricing_mode_policies`, `actor_operation_policies`.
  2. **يُمنع منعاً باتاً أي `Cross-Schema FK`** نحو الموديولات التشغيلية والحساسة (`identity/accounts`, `finance`, `execution/trips`, `partner_network`)؛ وتُحفظ مراجعها كـ `uuid` منطقي مع التحقق عبر عقود التطبيق (`I*Reader`, `I*Gate`).
  3. **منع الحذف الكاسر للكتالوج:** يُعطّل أي عنصر كتالوج عبر `is_active = false` ولا يُحذف فيزيائياً إذا ارتبطت به شحنات تاريخية (`ON DELETE RESTRICT`).

---

## 3. القاعدة الذهبية لتوزيع المسؤوليات (`PostgreSQL vs .NET / EF Core`)

| الطبقة | ما يُنفذ فيها | ما لا يُنفذ فيها |
|---|---|---|
| **PostgreSQL** | قيود `PK`, `FK`, `NOT NULL`, `UNIQUE`, `Partial Unique Indexes`, `CHECK` المحلية والشرطية بالحالة، الفهارس (`B-Tree`, `GIN`, `GIST`, `Partial`)، التحديث الذري/القفل (`FOR UPDATE`) عند الترسية والحجز الفوري، و`Triggers` الميكانيكية المحدودة جداً (مثل حماية جداول `Append-Only` كـ `load_status_history` و`ledger_entries` من `UPDATE/DELETE`). | منطق الأعمال المتشعب، التحقق عبر الجداول (`OTHER` أو `RequiresTemperatureControl`)، قواعد الشاحن العادي مقابل التجاري، وإخفاء الحقول حسب الدور. |
| **.NET / EF Core** | التحقق العابر للجداول، حساب المشتقات واللقطات (`EstimatedTotalWeightKg`, `ExternalClientName`, `RoutePolyline`)، مزامنة ملخص النوافذ من `LoadLocations` إلى `Loads`، تطبيق قواعد الحجب والإسقاط (`DTO Projections`) لكل منصة ولكل مرحلة، و`Transactional Outbox`. | الاعتماد على التطبيق وحده دون قيود `CHECK` و`UNIQUE` في قاعدة البيانات لحماية النطاقات والتفرد. |
