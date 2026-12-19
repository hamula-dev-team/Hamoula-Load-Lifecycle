# فهرس تصميم قاعدة البيانات المركزية (`Database-First: PostgreSQL + EF Core`)

> **الحالة:** المراحل **`PH01–PH05` و`PH08`** (`Administration` + `TransportRequests` + `Marketplace` + `Finance`) **مكتملة ومعتمدة ومختبرة على `PostgreSQL 18.7`** (إجمالي **49 جدولاً**).

---

## 1. المعايير والقرارات المعمارية
* [00-Architecture-and-ADR-DB-001.md](./00-Architecture-and-ADR-DB-001.md) — التسمية (`snake_case` / `PascalCase`)، عزل الـ Schemas، `UUIDv7`، `PostGIS`، وقرار `ADR-DB-001`.

## 2. موديول الإدارة والكتالوجات والسياسات (`administration` — 22 جدولاً)
1. [01-Geography-Catalogs.md](./01-Administration/01-Geography-Catalogs.md) — `catalog_versions`, `countries`, `regions`, `cities`, `districts`.
2. [02-Cargo-Units-Documents-Catalogs.md](./01-Administration/02-Cargo-Units-Documents-Catalogs.md) — `cargo_categories` (`IsPhotoRequired`), `measurement_units`, `packaging_units`, `document_types`.
3. [03-Vehicles-Handling-Currencies-Catalogs.md](./01-Administration/03-Vehicles-Handling-Currencies-Catalogs.md) — `truck_types`, `body_types`, `trailer_types`, `vehicle_presets`, `handling_requirements`, `handling_requirement_body_types`, `currencies` (`min_freight_amount`, `min_topup_amount`).
4. [04-Publishing-Policies-Catalogs.md](./01-Administration/04-Publishing-Policies-Catalogs.md) — `publishing_audience_policies`, `publishing_distribution_policies` (قصر خيارات الشبكة على شريك النقل فقط).
5. [05-SystemSettings-and-ActorPolicies.md](./01-Administration/05-SystemSettings-and-ActorPolicies.md) — `pricing_mode_policies`, `actor_operation_policies`, `system_settings` (`Settings Snapshot`), `system_settings_audit_log` (`Append-Only`).

## 3. موديول طلبات النقل (`transport_requests` — 7 جداول)
1. [04-PartnerClients.md](./02-TransportRequests/04-PartnerClients.md) — `partner_clients` (دفتر عملاء شريك النقل).
2. [01-Loads.md](./02-TransportRequests/01-Loads.md) — `loads` (الجذر الموحد — 48 عموداً)، `load_status_history` (`Append-Only`)، `load_handling_requirements`.
3. [02-LoadLocations.md](./02-TransportRequests/02-LoadLocations.md) — `load_locations` (مع `PostGIS GEOGRAPHY(Point, 4326)`).
4. [03-LoadItems.md](./02-TransportRequests/03-LoadItems.md) — `load_items` (مع تهيئة `Multi-Stop` والأبعاد و`IsStackable`).
5. [05-LoadAttachments.md](./02-TransportRequests/05-LoadAttachments.md) — `load_attachments` (`PH01-F06`: `CargoPhoto` مقابل `SupportingDocument`).

---

## 4. موديول السوق والترسية (`marketplace` — 6 جداول)
1. [01-LoadPublishingCycles-and-Snapshots.md](./03-Marketplace-Awarding/01-LoadPublishingCycles-and-Snapshots.md) — `load_publishing_cycles`، `load_publishing_snapshots` (`PostGIS` + `jsonb` + `Immutable Trigger`).
2. [02-Bids-and-RevisionHistory.md](./03-Marketplace-Awarding/02-Bids-and-RevisionHistory.md) — `bids`، `bid_revision_history` (`Append-Only`).
3. [03-LoadAwards-and-Reversals.md](./03-Marketplace-Awarding/03-LoadAwards-and-Reversals.md) — `load_awards` (منع الترسية المزدوجة ذرياً)، `load_reversal_requests` (`§5.24` + تصعيد عدم الرد).

---

## 5. موديول المالية والضمان والشحن (`finance` — 14 جدولاً)
1. [01-Wallets-and-Ledger.md](./04-Finance-Escrow/01-Wallets-and-Ledger.md) — `wallets`, `ledger_accounts`, `ledger_commits`, `ledger_entries` (`Double-Entry Append-Only`).
2. [02-EscrowOperations-and-SagaOutbox.md](./04-Finance-Escrow/02-EscrowOperations-and-SagaOutbox.md) — `escrow_operations` (`PublishPreHold -> ActiveEscrowHeld`), `compensation_sagas`, `saga_execution_attempts`, `outbox_messages`.
3. [03-Providers-PlatformAccounts-and-TopUps.md](./04-Finance-Escrow/03-Providers-PlatformAccounts-and-TopUps.md) — `financial_providers`, `financial_provider_configurations`, `platform_financial_accounts`, `user_financial_accounts`, `wallet_topup_requests`, `payout_requests`.

---

## 6. سكريبتات SQL الموحدة والجاهزة للتشغيل الفعلي
* **[01-init-ph01-and-catalogs.sql](./sql/01-init-ph01-and-catalogs.sql)** — السكريبت الموحد لـ **29 جدولاً** (`administration` 22 + `transport_requests` 7) مع الفهارس وإضافتَي `PostGIS` و`pg_trgm` والـ Triggers.
* **[02-seed-catalogs-baseline.sql](./sql/02-seed-catalogs-baseline.sql)** — بيانات البذر الأساسية للكتالوجات والسياسات والإصدار الأول من `system_settings`.
* **[03-init-marketplace.sql](./sql/03-init-marketplace.sql)** — السكريبت الموحد لـ **6 جداول** موديول السوق والترسية (`marketplace`).
* **[04-init-finance.sql](./sql/04-init-finance.sql)** — السكريبت الموحد لـ **14 جدولاً** لموديول المالية والضمان والمحافظ وبوابات البنوك/المحافظ (`finance`).

---

## 7. المراحل القادمة قيد الاستكمال (`PH06–PH07` & `PartnerNetwork`)
* `05-Execution-Trips` (`PH06–PH07`): `trips`, `trip_stops`, `driver_assignments`, `epod_records`.
* `06-PartnerNetwork`: `driver_network_invitations`, `driver_network_memberships`.
