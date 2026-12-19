# موديول المالية والضمان — 1: المحافظ الداخلية ودفتر القيود المزدوج (`finance`)

> **الحالة:** معتمد (`APPROVED` — متوافق مع `DB-PH05-002` و`DB-PH05-003` وقرارات المحطتين 2 و4)  
> **المرجع الأساسي:** [00-Architecture-and-ADR-DB-001.md](../00-Architecture-and-ADR-DB-001.md) • [DEC-FIN-001](../../02-نظام-الميزات/تصميم-بيانات-PH05/DEC-FIN-001-فصل-المحفظة-عن-حسابات-الصرف-الخارجية.md)  
> **الجداول المشمولة (4 جداول):**  
> 1. جدول المحافظ الداخلية (`Wallets` — `finance.wallets`)  
> 2. جدول دليل الحسابات المحاسبية (`LedgerAccounts` — `finance.ledger_accounts`)  
> 3. جدول رؤوس القيود المحاسبية (`LedgerCommits` — `finance.ledger_commits`)  
> 4. جدول سطور القيد المزدوج (`LedgerEntries` — `finance.ledger_entries`)

---

## 1. الهوية والملكية (`Identity & Ownership`)

| الجدول (`C#` / `PostgreSQL`) | الموديول المالك | التصنيف | الدور الوظيفي |
|---|---|---|---|
| `Wallet` / `finance.wallets` | `Finance` | `Operational Balance Projection` | محفظة داخلية واحدة لكل حساب مالك لكل عملة (`YER`, `SAR`, `USD` — بدون تحويل عملات تلقائي في `v1`، وممنوعة عن `FleetDriver`). تحفظ `AvailableBalance` و`HeldBalance`. |
| `LedgerAccount` / `finance.ledger_accounts` | `Finance` | `Ledger Master Account` | يفتح حساب أستاذ لكل محفظة (`Wallet`) ولحسابات المنصة النظامية (`System` مثل حسابات البنوك/المحافظ الاستلامية وإيراد العمولة). |
| `LedgerCommit` / `finance.ledger_commits` | `Finance` | `Ledger Header (Append-Only When Posted)` | سند القيد المحاسبي المعتمد وبصمة `Idempotency` التي تمنع تكرار أي خصم أو إيداع أو استرداد. |
| `LedgerEntry` / `finance.ledger_entries` | `Finance` | `Double-Entry Line (Append-Only)` | سطور `Debit` و`Credit` المتوازنة دائماً؛ مصدر الحقيقة الرسمي الذي يُعاد بناء أرصدة المحافظ منه عند التدقيق. |

---

## 2. قاموس الأعمدة والخصائص الرئيسية

* **`finance.wallets` (17 عموداً):** `wallet_id (PK)`, `owner_account_id`, `currency_code`, `available_balance >= 0`, `held_balance >= 0`, `wallet_status (Active/Frozen/Closed)`, `frozen_at_utc`, `frozen_by_actor_user_id`, `freeze_reason`, `closed_at_utc`, `closed_by_actor_user_id`, `close_reason`, `last_applied_ledger_sequence`, `created_at_utc`, `updated_at_utc`, `concurrency_version`, `balance_updated_at_utc`.
* **`finance.ledger_accounts` (12 عموداً):** `ledger_account_id (PK)`, `account_code`, `account_name`, `account_type (Wallet/System)`, `wallet_id`, `currency_code`, `normal_balance (Credit/Debit)`, `account_status`, `created_at_utc`, `updated_at_utc`, `created_by_actor_user_id`, `concurrency_version`.
* **`finance.ledger_commits` (19 عموداً):** `ledger_commit_id (PK)`, `commit_reference`, `idempotency_scope`, `idempotency_key`, `request_hash (32B SHA-256)`, `request_hash_version`, `source_operation_type`, `source_operation_id`, `commit_type` (`WalletTopUp`, `PublishPreHold`, `PublishPreHoldRelease`, `EscrowHold`, `EscrowRelease`, `EscrowCompensation`, `EscrowDisposition`, `PayoutHold`, `PayoutSettled`, `PayoutReleasedBack`, `Adjustment`), `currency_code`, `total_debit_amount`, `total_credit_amount`, `commit_status` (`Posted` فقط؛ لا تُحفظ قيود فاشلة في الدفتر), `posted_sequence`, `reverses_ledger_commit_id` (عكس صريح مع فهرس منع عكس نفس القيد مرتين), `created_by_actor_user_id`, `created_at_utc`, `posted_at_utc`, `notes`.
* **`finance.ledger_entries` (12 عموداً):** `ledger_entry_id (PK)`, `ledger_commit_id (FK)`, `line_number`, `ledger_account_id`, `wallet_id`, `balance_bucket (Available/Held/NotApplicable)`, `entry_side (Debit/Credit)`, `amount > 0`, `currency_code`, `ledger_sequence`, `entry_memo`, `created_at_utc`.

---

## 3. القيود الفيزيائية والحماية (`Physical Constraints & Triggers`)

* **تفرد المحافظ والعملات:** `uq_wallets_owner_currency` يضمن محفظة واحدة لكل `(owner_account_id, currency_code)`، وقيد `chk_wallets_currency` يحصر العملة في `YER`، `SAR`، `USD` مع `FK` إلى `administration.currencies`.
* **قيد التوازن المزدوج:** `chk_lc_balanced` يتحقق من `total_debit_amount = total_credit_amount` و`> 0` عند كل `LedgerCommit`.
* **منع التعديل والحذف (`Append-Only`):** Trigger `trg_ledger_entries_append_only` يمنع أي `UPDATE/DELETE` على `ledger_entries`، و`trg_ledger_commits_posted_immutable` يمنع تعديل أو حذف أي `LedgerCommit` حالته `Posted`.
* **سلامة التجميد والأرصدة:** `chk_wallets_balances` (`available_balance >= 0 AND held_balance >= 0`) و`chk_wallets_frozen_metadata`.

---

## 4. العلاقات والفهارس ومسؤوليات التطبيق (`PostgreSQL vs .NET / EF Core`)

* `Wallets (1) ──▶ LedgerAccounts (1)`، و`LedgerAccounts (1) ──▶ LedgerEntries (N)` عبر `FK` مركب `(ledger_account_id, wallet_id)` عند ربط المحافظ.
* ينفذ الباك إند الحركات المالية بترتيب أقفال حتمي وتحديث متفائل (`ConcurrencyVersion`) ويُصدر `IdempotencyKey` فريداً لكل محاولة منطقية.

---

## 5. مصفوفة المنصات الخمس (`5-Platform Matrix`)

* **`Shipper App` / `Shipper Web` / `Partner Web` / `Independent Driver (Driver App)`:** قراءة أرصدة محفظته وسجل حركاته فقط.
* **`FleetDriver` (`Driver App`):** محجوب تماماً وممنوع على مستوى API وقاعدة البيانات (`—`).
* **`Admin Web`:** قراءة ومراجعة وتجميد/فك تجميد (`FinanceAdmin` / `SuperAdmin` فقط).

---

## 6. سكريبت `PostgreSQL DDL` المرجعي

```sql
-- انظر التنفيذ الموحّد الكامل في: database-design/sql/04-init-finance.sql
```
