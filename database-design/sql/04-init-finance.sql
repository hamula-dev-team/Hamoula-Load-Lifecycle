-- ============================================================================
-- Hamoola Central Database Schema — Finance, Escrow, Ledger & TopUp/Payout DDL
-- Target Engine: PostgreSQL 18
-- Total Tables: 16 (finance.*)
-- Alignment: DB-PH05-001..004, DEC-FIN-001, ADR-DB-001, & Approved Pre-Hold Rules
-- ============================================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS finance;

-- 1. finance.wallets (17 Columns — Operational Balance Projection)
CREATE TABLE finance.wallets (
    wallet_id                   uuid            NOT NULL DEFAULT gen_random_uuid(),
    owner_account_id            uuid            NOT NULL,
    currency_code               char(3)         NOT NULL,
    available_balance           numeric(20,4)   NOT NULL DEFAULT 0,
    held_balance                numeric(20,4)   NOT NULL DEFAULT 0,
    wallet_status               text            NOT NULL DEFAULT 'Active',

    frozen_at_utc               timestamptz     NULL,
    frozen_by_actor_user_id     uuid            NULL,
    freeze_reason               text            NULL,
    closed_at_utc               timestamptz     NULL,
    closed_by_actor_user_id     uuid            NULL,
    close_reason                text            NULL,

    last_applied_ledger_sequence bigint         NOT NULL DEFAULT 0,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz     NOT NULL DEFAULT now(),
    concurrency_version         integer         NOT NULL DEFAULT 1,
    balance_updated_at_utc      timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_wallets PRIMARY KEY (wallet_id),
    CONSTRAINT fk_wallets_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT uq_wallets_owner_currency UNIQUE (owner_account_id, currency_code),

    CONSTRAINT chk_wallets_balances CHECK (available_balance >= 0 AND held_balance >= 0),
    CONSTRAINT chk_wallets_status CHECK (wallet_status IN ('Active', 'Frozen', 'Closed')),
    CONSTRAINT chk_wallets_sequence CHECK (last_applied_ledger_sequence >= 0),
    CONSTRAINT chk_wallets_version CHECK (concurrency_version >= 1),
    CONSTRAINT chk_wallets_frozen_metadata CHECK (
        (wallet_status = 'Active' AND frozen_at_utc IS NULL AND frozen_by_actor_user_id IS NULL AND freeze_reason IS NULL)
        OR
        (wallet_status = 'Frozen' AND frozen_at_utc IS NOT NULL AND frozen_by_actor_user_id IS NOT NULL AND freeze_reason IS NOT NULL AND btrim(freeze_reason) <> '')
        OR
        (
            wallet_status = 'Closed' AND (
                (frozen_at_utc IS NULL AND frozen_by_actor_user_id IS NULL AND freeze_reason IS NULL)
                OR
                (frozen_at_utc IS NOT NULL AND frozen_by_actor_user_id IS NOT NULL AND freeze_reason IS NOT NULL AND btrim(freeze_reason) <> '')
            )
        )
    ),
    CONSTRAINT chk_wallets_closed_metadata CHECK (
        (wallet_status <> 'Closed' AND closed_at_utc IS NULL AND closed_by_actor_user_id IS NULL AND close_reason IS NULL)
        OR
        (wallet_status = 'Closed' AND closed_at_utc IS NOT NULL AND closed_by_actor_user_id IS NOT NULL AND close_reason IS NOT NULL AND btrim(close_reason) <> '')
    )
);

CREATE INDEX ix_wallets_status
    ON finance.wallets (wallet_status, currency_code);

-- 2. finance.ledger_accounts (12 Columns)
CREATE TABLE finance.ledger_accounts (
    ledger_account_id           uuid        NOT NULL DEFAULT gen_random_uuid(),
    account_code                text        NOT NULL,
    account_name                text        NOT NULL,
    account_type                text        NOT NULL,
    wallet_id                   uuid        NULL,
    currency_code               char(3)     NOT NULL,
    normal_balance              text        NOT NULL,
    account_status              text        NOT NULL DEFAULT 'Active',
    created_at_utc              timestamptz NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz NOT NULL DEFAULT now(),
    created_by_actor_user_id    uuid        NULL,
    concurrency_version         integer     NOT NULL DEFAULT 1,

    CONSTRAINT pk_ledger_accounts PRIMARY KEY (ledger_account_id),
    CONSTRAINT fk_la_wallet FOREIGN KEY (wallet_id)
        REFERENCES finance.wallets (wallet_id) ON DELETE RESTRICT,
    CONSTRAINT fk_la_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT uq_la_account_code_currency UNIQUE (account_code, currency_code),
    CONSTRAINT uq_la_id_wallet UNIQUE (ledger_account_id, wallet_id),

    CONSTRAINT chk_la_code_name CHECK (btrim(account_code) <> '' AND btrim(account_name) <> ''),
    CONSTRAINT chk_la_type CHECK (account_type IN ('Wallet', 'System')),
    CONSTRAINT chk_la_normal_balance CHECK (normal_balance IN ('Credit', 'Debit')),
    CONSTRAINT chk_la_status CHECK (account_status IN ('Active', 'Frozen', 'Closed')),
    CONSTRAINT chk_la_wallet_rules CHECK (
        (account_type = 'Wallet' AND wallet_id IS NOT NULL AND normal_balance = 'Credit')
        OR
        (account_type = 'System' AND wallet_id IS NULL)
    ),
    CONSTRAINT chk_la_version CHECK (concurrency_version >= 1)
);

CREATE UNIQUE INDEX uq_la_wallet_id
    ON finance.ledger_accounts (wallet_id)
    WHERE wallet_id IS NOT NULL;

CREATE INDEX ix_la_status_type
    ON finance.ledger_accounts (account_status, account_type);

-- 3. finance.ledger_commits (19 Columns — Header with Idempotency & Balanced Totals)
CREATE SEQUENCE IF NOT EXISTS finance.seq_ledger_sequence
    AS BIGINT
    START WITH 1
    INCREMENT BY 1;

CREATE TABLE finance.ledger_commits (
    ledger_commit_id            uuid            NOT NULL DEFAULT gen_random_uuid(),
    commit_reference            text            NOT NULL,
    idempotency_scope           text            NOT NULL,
    idempotency_key             text            NOT NULL,
    request_hash                bytea           NOT NULL,
    request_hash_version        smallint        NOT NULL DEFAULT 1,
    source_operation_type       text            NOT NULL,
    source_operation_id         uuid            NOT NULL,
    commit_type                 text            NOT NULL,
    currency_code               char(3)         NOT NULL,
    total_debit_amount          numeric(20,4)   NOT NULL,
    total_credit_amount         numeric(20,4)   NOT NULL,
    commit_status               text            NOT NULL DEFAULT 'Posted',
    posted_sequence             bigint          NOT NULL DEFAULT nextval('finance.seq_ledger_sequence'),
    reverses_ledger_commit_id   uuid            NULL,
    created_by_actor_user_id    uuid            NOT NULL,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),
    posted_at_utc               timestamptz     NOT NULL DEFAULT now(),
    notes                       text            NULL,

    CONSTRAINT pk_ledger_commits PRIMARY KEY (ledger_commit_id),
    CONSTRAINT fk_lc_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_lc_reverses FOREIGN KEY (reverses_ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,
    CONSTRAINT uq_lc_commit_reference UNIQUE (commit_reference),
    CONSTRAINT uq_lc_idempotency UNIQUE (idempotency_scope, idempotency_key),

    CONSTRAINT chk_lc_nonempty_refs CHECK (
        btrim(commit_reference) <> '' AND btrim(idempotency_scope) <> '' AND btrim(idempotency_key) <> ''
    ),
    CONSTRAINT chk_lc_request_hash_len CHECK (octet_length(request_hash) = 32 AND request_hash_version >= 1),
    CONSTRAINT chk_lc_commit_type CHECK (commit_type IN (
        'WalletTopUp', 'PublishPreHold', 'PublishPreHoldRelease',
        'EscrowHold', 'EscrowRelease', 'EscrowCompensation', 'EscrowDisposition',
        'PayoutHold', 'PayoutSettled', 'PayoutReleasedBack', 'Adjustment'
    )),
    CONSTRAINT chk_lc_balanced CHECK (
        total_debit_amount > 0 AND total_credit_amount > 0 AND total_debit_amount = total_credit_amount
    ),
    CONSTRAINT chk_lc_status CHECK (commit_status = 'Posted' AND posted_at_utc >= created_at_utc),
    CONSTRAINT chk_lc_no_self_reverse CHECK (
        reverses_ledger_commit_id IS NULL OR reverses_ledger_commit_id <> ledger_commit_id
    )
);

CREATE INDEX ix_lc_source_op
    ON finance.ledger_commits (source_operation_type, source_operation_id);

CREATE UNIQUE INDEX uq_lc_source_operation_commit
    ON finance.ledger_commits (source_operation_type, source_operation_id, commit_type)
    WHERE reverses_ledger_commit_id IS NULL;

CREATE UNIQUE INDEX uq_lc_reverses_commit
    ON finance.ledger_commits (reverses_ledger_commit_id)
    WHERE reverses_ledger_commit_id IS NOT NULL;

CREATE OR REPLACE FUNCTION finance.fn_prevent_posted_commit_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.commit_status = 'Posted' THEN
        RAISE EXCEPTION 'Posted LedgerCommit % is immutable; % operations are forbidden.', OLD.ledger_commit_id, TG_OP;
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;

CREATE TRIGGER trg_ledger_commits_posted_immutable
    BEFORE UPDATE OR DELETE ON finance.ledger_commits
    FOR EACH ROW
    EXECUTE FUNCTION finance.fn_prevent_posted_commit_mutation();

-- 4. finance.ledger_entries (12 Columns — Strictly Append-Only Double-Entry Lines)
CREATE TABLE finance.ledger_entries (
    ledger_entry_id     uuid            NOT NULL DEFAULT gen_random_uuid(),
    ledger_commit_id    uuid            NOT NULL,
    line_number         integer         NOT NULL,
    ledger_account_id   uuid            NOT NULL,
    wallet_id           uuid            NULL,
    balance_bucket      text            NOT NULL,
    entry_side          text            NOT NULL,
    amount              numeric(20,4)   NOT NULL,
    currency_code       char(3)         NOT NULL,
    ledger_sequence     bigint          NOT NULL,
    entry_memo          text            NULL,
    created_at_utc      timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_ledger_entries PRIMARY KEY (ledger_entry_id),
    CONSTRAINT fk_le_commit FOREIGN KEY (ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,
    CONSTRAINT fk_le_account FOREIGN KEY (ledger_account_id)
        REFERENCES finance.ledger_accounts (ledger_account_id) ON DELETE RESTRICT,
    CONSTRAINT fk_le_account_wallet FOREIGN KEY (ledger_account_id, wallet_id)
        REFERENCES finance.ledger_accounts (ledger_account_id, wallet_id) ON DELETE RESTRICT,
    CONSTRAINT fk_le_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT uq_le_commit_line UNIQUE (ledger_commit_id, line_number),

    CONSTRAINT chk_le_line_positive CHECK (line_number >= 1 AND amount > 0 AND ledger_sequence >= 1),
    CONSTRAINT chk_le_bucket CHECK (balance_bucket IN ('Available', 'Held', 'NotApplicable')),
    CONSTRAINT chk_le_bucket_wallet_pair CHECK (
        (wallet_id IS NULL AND balance_bucket = 'NotApplicable')
        OR
        (wallet_id IS NOT NULL AND balance_bucket IN ('Available', 'Held'))
    ),
    CONSTRAINT chk_le_side CHECK (entry_side IN ('Debit', 'Credit'))
);

CREATE INDEX ix_le_wallet_seq
    ON finance.ledger_entries (wallet_id, ledger_sequence)
    WHERE wallet_id IS NOT NULL;

CREATE INDEX ix_le_account_time
    ON finance.ledger_entries (ledger_account_id, created_at_utc DESC);

CREATE OR REPLACE FUNCTION finance.fn_prevent_ledger_entry_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Table %.% is append-only; % operations are forbidden.', TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP;
END;
$$;

CREATE TRIGGER trg_ledger_entries_append_only
    BEFORE UPDATE OR DELETE ON finance.ledger_entries
    FOR EACH ROW
    EXECUTE FUNCTION finance.fn_prevent_ledger_entry_mutation();

-- 5. finance.compensation_sagas (22 Columns)
CREATE TABLE finance.compensation_sagas (
    compensation_saga_id        uuid        NOT NULL DEFAULT gen_random_uuid(),
    saga_status                 text        NOT NULL DEFAULT 'Queued',
    attempt_count               integer     NOT NULL DEFAULT 0,
    max_attempts                integer     NOT NULL DEFAULT 5,
    next_retry_at_utc           timestamptz NULL,
    last_attempt_at_utc         timestamptz NULL,
    lease_token                 uuid        NULL,
    lease_acquired_at_utc       timestamptz NULL,
    lease_expires_at_utc        timestamptz NULL,
    worker_id                   text        NULL,
    created_at_utc              timestamptz NOT NULL DEFAULT now(),
    updated_at_utc              timestamptz NOT NULL DEFAULT now(),
    completed_at_utc            timestamptz NULL,
    manual_review_at_utc        timestamptz NULL,
    escalation_reason_code      text        NULL,
    escalated_by_actor_user_id  uuid        NULL,
    reviewed_at_utc             timestamptz NULL,
    reviewed_by_actor_user_id   uuid        NULL,
    admin_resolution_code       text        NULL,
    admin_resolution_notes      text        NULL,
    admin_resolution_at_utc     timestamptz NULL,
    concurrency_version         integer     NOT NULL DEFAULT 1,

    CONSTRAINT pk_compensation_sagas PRIMARY KEY (compensation_saga_id),
    CONSTRAINT chk_cs_status CHECK (saga_status IN ('Queued', 'Processing', 'RetryScheduled', 'Completed', 'ManualReview')),
    CONSTRAINT chk_cs_attempts CHECK (attempt_count >= 0 AND max_attempts >= 1 AND attempt_count <= max_attempts),
    CONSTRAINT chk_cs_timestamps CHECK (updated_at_utc >= created_at_utc),
    CONSTRAINT chk_cs_version CHECK (concurrency_version >= 1),
    CONSTRAINT chk_cs_admin_res CHECK (admin_resolution_code IS NULL OR admin_resolution_code = 'Retry'),
    CONSTRAINT chk_cs_retry_schedule CHECK (
        (saga_status IN ('Queued', 'RetryScheduled') AND next_retry_at_utc IS NOT NULL)
        OR
        (saga_status NOT IN ('Queued', 'RetryScheduled') AND next_retry_at_utc IS NULL)
    ),
    CONSTRAINT chk_cs_completed_ts CHECK (
        (saga_status = 'Completed' AND completed_at_utc IS NOT NULL)
        OR
        (saga_status <> 'Completed' AND completed_at_utc IS NULL)
    ),
    CONSTRAINT chk_cs_manual_review CHECK (
        saga_status <> 'ManualReview'
        OR (manual_review_at_utc IS NOT NULL AND escalation_reason_code IS NOT NULL AND btrim(escalation_reason_code) <> '')
    ),
    CONSTRAINT chk_cs_lease_rule CHECK (
        (
            saga_status = 'Processing'
            AND lease_token IS NOT NULL
            AND lease_acquired_at_utc IS NOT NULL
            AND lease_expires_at_utc IS NOT NULL
            AND worker_id IS NOT NULL AND btrim(worker_id) <> ''
            AND lease_expires_at_utc > lease_acquired_at_utc
        )
        OR
        (
            saga_status <> 'Processing'
            AND lease_token IS NULL
            AND lease_acquired_at_utc IS NULL
            AND lease_expires_at_utc IS NULL
            AND worker_id IS NULL
        )
    )
);

CREATE INDEX ix_cs_due_work
    ON finance.compensation_sagas (saga_status, next_retry_at_utc)
    WHERE saga_status IN ('Queued', 'RetryScheduled');

CREATE INDEX ix_cs_manual_review
    ON finance.compensation_sagas (manual_review_at_utc ASC)
    WHERE saga_status = 'ManualReview';

-- 6. finance.saga_execution_attempts (Pragmatic Scalable Append-Only Attempt History)
CREATE TABLE finance.saga_execution_attempts (
    attempt_id              uuid        NOT NULL DEFAULT gen_random_uuid(),
    compensation_saga_id    uuid        NOT NULL,
    attempt_number          integer     NOT NULL,
    attempt_trigger         text        NOT NULL DEFAULT 'Initial',
    lease_token             uuid        NULL,
    worker_id               text        NOT NULL,
    attempt_outcome         text        NOT NULL,
    is_transient_failure    boolean     NOT NULL DEFAULT false,
    failure_code            text        NULL,
    failure_message         text        NULL,
    started_at_utc          timestamptz NOT NULL DEFAULT now(),
    finished_at_utc         timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_saga_execution_attempts PRIMARY KEY (attempt_id),
    CONSTRAINT fk_sea_saga FOREIGN KEY (compensation_saga_id)
        REFERENCES finance.compensation_sagas (compensation_saga_id) ON DELETE RESTRICT,
    CONSTRAINT uq_sea_saga_attempt UNIQUE (compensation_saga_id, attempt_number),
    CONSTRAINT chk_sea_number CHECK (attempt_number >= 1 AND finished_at_utc >= started_at_utc),
    CONSTRAINT chk_sea_trigger CHECK (attempt_trigger IN ('Initial', 'AutomaticRetry', 'AdminRetry', 'LeaseRecovery')),
    CONSTRAINT chk_sea_outcome CHECK (attempt_outcome IN (
        'Succeeded', 'RetryableFailure', 'PermanentFailure', 'LeaseExpired', 'ReconciliationRequired'
    )),
    CONSTRAINT chk_sea_failure_rules CHECK (
        (attempt_outcome = 'Succeeded' AND failure_code IS NULL AND is_transient_failure = false)
        OR
        (attempt_outcome <> 'Succeeded' AND failure_code IS NOT NULL AND btrim(failure_code) <> '')
    )
);

CREATE OR REPLACE FUNCTION finance.fn_prevent_saga_attempt_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Table %.% is append-only; % operations are forbidden.', TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP;
END;
$$;

CREATE TRIGGER trg_saga_execution_attempts_append_only
    BEFORE UPDATE OR DELETE ON finance.saga_execution_attempts
    FOR EACH ROW
    EXECUTE FUNCTION finance.fn_prevent_saga_attempt_mutation();

-- 7. finance.outbox_messages (Scalable Transactional Outbox with DeadLetter & Retries)
CREATE TABLE finance.outbox_messages (
    outbox_message_id   uuid        NOT NULL DEFAULT gen_random_uuid(),
    message_id          uuid        NOT NULL DEFAULT gen_random_uuid(),
    event_type          text        NOT NULL,
    destination         text        NOT NULL DEFAULT 'Internal',
    source_operation_type text      NOT NULL,
    source_operation_id uuid        NOT NULL,
    payload_json        jsonb       NOT NULL,
    message_status      text        NOT NULL DEFAULT 'Pending',
    attempt_count       integer     NOT NULL DEFAULT 0,
    max_attempts        integer     NOT NULL DEFAULT 5,
    next_retry_at_utc   timestamptz NULL,
    last_attempt_at_utc timestamptz NULL,
    lease_token         uuid        NULL,
    lease_expires_at_utc timestamptz NULL,
    worker_id           text        NULL,
    published_at_utc    timestamptz NULL,
    dead_lettered_at_utc timestamptz NULL,
    last_error_code     text        NULL,
    last_error_message  text        NULL,
    concurrency_version integer     NOT NULL DEFAULT 1,
    created_at_utc      timestamptz NOT NULL DEFAULT now(),
    updated_at_utc      timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_outbox_messages PRIMARY KEY (outbox_message_id),
    CONSTRAINT uq_outbox_message_id UNIQUE (message_id),
    CONSTRAINT chk_outbox_status CHECK (message_status IN ('Pending', 'Publishing', 'RetryScheduled', 'Published', 'DeadLetter')),
    CONSTRAINT chk_outbox_attempts CHECK (attempt_count >= 0 AND max_attempts >= 1 AND attempt_count <= max_attempts),
    CONSTRAINT chk_outbox_payload CHECK (jsonb_typeof(payload_json) = 'object'),
    CONSTRAINT chk_outbox_retry_ts CHECK (
        (message_status = 'RetryScheduled' AND next_retry_at_utc IS NOT NULL)
        OR
        (message_status <> 'RetryScheduled' AND next_retry_at_utc IS NULL)
    ),
    CONSTRAINT chk_outbox_dead_letter_ts CHECK (
        (message_status = 'DeadLetter' AND dead_lettered_at_utc IS NOT NULL)
        OR
        (message_status <> 'DeadLetter' AND dead_lettered_at_utc IS NULL)
    ),
    CONSTRAINT chk_outbox_version CHECK (concurrency_version >= 1)
);

CREATE INDEX ix_outbox_pending
    ON finance.outbox_messages (created_at_utc)
    WHERE message_status = 'Pending';

CREATE INDEX ix_outbox_retry_due
    ON finance.outbox_messages (next_retry_at_utc)
    WHERE message_status = 'RetryScheduled';

CREATE INDEX ix_outbox_dead_letter
    ON finance.outbox_messages (dead_lettered_at_utc ASC)
    WHERE message_status = 'DeadLetter';

-- 8. finance.escrow_operations (Supports Pre-Hold on Instant Book + Award Escrow)
CREATE TABLE finance.escrow_operations (
    escrow_operation_id                 uuid            NOT NULL DEFAULT gen_random_uuid(),
    load_id                             uuid            NOT NULL,
    publishing_cycle_id                 uuid            NOT NULL,
    load_award_id                       uuid            NULL,
    owner_account_id                    uuid            NOT NULL,
    owner_wallet_id                     uuid            NOT NULL,
    confirmed_by_actor_user_id          uuid            NULL,

    operation_stage                     text            NOT NULL,
    freight_amount                      numeric(20,4)   NOT NULL,
    owner_fee_amount                    numeric(20,4)   NOT NULL DEFAULT 0,
    provider_commission_amount          numeric(20,4)   NOT NULL DEFAULT 0,
    total_hold_amount                   numeric(20,4)   NOT NULL,
    currency_code                       char(3)         NOT NULL,

    settings_snapshot_version           integer         NOT NULL,
    owner_commission_rate_snapshot      numeric(5,4)    NOT NULL DEFAULT 0,
    provider_commission_rate_snapshot   numeric(5,4)    NOT NULL DEFAULT 0,

    hold_ledger_commit_id               uuid            NULL,
    held_at_utc                         timestamptz     NULL,
    promoted_to_award_at_utc            timestamptz     NULL,
    settled_ledger_commit_id            uuid            NULL,
    settled_at_utc                      timestamptz     NULL,

    compensation_saga_id                uuid            NULL,
    compensation_ledger_commit_id       uuid            NULL,
    compensated_at_utc                  timestamptz     NULL,
    reversal_request_id                 uuid            NULL,
    dispute_id                          uuid            NULL,
    disposition_operation_id            uuid            NULL,
    settled_by_actor_user_id          uuid            NULL,
    settlement_notes                    text            NULL,

    idempotency_key                     text            NOT NULL,
    concurrency_version                 integer         NOT NULL DEFAULT 1,
    last_failure_code                   text            NULL,
    created_at_utc                      timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_escrow_operations PRIMARY KEY (escrow_operation_id),
    CONSTRAINT fk_eo_wallet FOREIGN KEY (owner_wallet_id)
        REFERENCES finance.wallets (wallet_id) ON DELETE RESTRICT,
    CONSTRAINT fk_eo_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_eo_hold_commit FOREIGN KEY (hold_ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,
    CONSTRAINT fk_eo_settled_commit FOREIGN KEY (settled_ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,
    CONSTRAINT fk_eo_comp_saga FOREIGN KEY (compensation_saga_id)
        REFERENCES finance.compensation_sagas (compensation_saga_id) ON DELETE RESTRICT,
    CONSTRAINT fk_eo_comp_commit FOREIGN KEY (compensation_ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,

    CONSTRAINT chk_eo_stage CHECK (operation_stage IN (
        'PublishPreHold', 'PreHoldReleased', 'ActiveEscrowHeld',
        'ReleasedToProvider', 'RefundedToOwner', 'SplitSettled',
        'CompensationPending', 'Compensated',
        'DispositionPending', 'DispositionProcessing', 'Dispositioned'
    )),
    CONSTRAINT chk_eo_amounts CHECK (
        freight_amount > 0
        AND owner_fee_amount >= 0
        AND provider_commission_amount >= 0
        AND total_hold_amount = freight_amount + owner_fee_amount
        AND settings_snapshot_version >= 1
        AND owner_commission_rate_snapshot BETWEEN 0 AND 1
        AND provider_commission_rate_snapshot BETWEEN 0 AND 1
    ),
    CONSTRAINT chk_eo_commit_stage_consistency CHECK (
        (operation_stage <> 'ActiveEscrowHeld' OR hold_ledger_commit_id IS NOT NULL)
        AND
        (operation_stage NOT IN ('ReleasedToProvider', 'RefundedToOwner', 'SplitSettled', 'Dispositioned') OR settled_ledger_commit_id IS NOT NULL)
        AND
        (operation_stage <> 'Compensated' OR compensation_ledger_commit_id IS NOT NULL)
    ),
    CONSTRAINT chk_eo_award_stage CHECK (
        operation_stage IN ('PublishPreHold', 'PreHoldReleased') OR load_award_id IS NOT NULL
    ),
    CONSTRAINT chk_eo_version CHECK (concurrency_version >= 1 AND btrim(idempotency_key) <> '')
);

CREATE UNIQUE INDEX uq_eo_active_per_cycle
    ON finance.escrow_operations (publishing_cycle_id)
    WHERE operation_stage IN ('PublishPreHold', 'ActiveEscrowHeld');

CREATE UNIQUE INDEX uq_eo_award_id
    ON finance.escrow_operations (load_award_id)
    WHERE load_award_id IS NOT NULL;

CREATE UNIQUE INDEX uq_eo_owner_idempotency
    ON finance.escrow_operations (owner_account_id, idempotency_key);

CREATE INDEX ix_eo_load_id
    ON finance.escrow_operations (load_id);

CREATE INDEX ix_eo_stage_queue
    ON finance.escrow_operations (operation_stage, updated_at_utc ASC);

-- 8b. finance.escrow_disposition_operations (Links SuperAdmin Reversal/Dispute Decisions to Ledger EscrowDisposition)
CREATE TABLE finance.escrow_disposition_operations (
    disposition_operation_id        uuid            NOT NULL DEFAULT gen_random_uuid(),
    escrow_operation_id             uuid            NOT NULL,
    load_id                         uuid            NOT NULL,
    load_award_id                   uuid            NOT NULL,
    source_decision_type            text            NOT NULL,
    source_decision_id              uuid            NOT NULL,
    disposition_type                text            NOT NULL,
    disposition_status              text            NOT NULL DEFAULT 'Pending',

    currency_code                   char(3)         NOT NULL,
    total_escrow_amount             numeric(20,4)   NOT NULL,
    owner_refund_amount             numeric(20,4)   NOT NULL DEFAULT 0,
    provider_payout_amount          numeric(20,4)   NOT NULL DEFAULT 0,
    platform_fee_retained_amount    numeric(20,4)   NOT NULL DEFAULT 0,

    ledger_commit_id                uuid            NULL,
    compensation_saga_id            uuid            NULL,
    decided_by_super_admin_user_id  uuid            NOT NULL,
    decision_notes                  text            NOT NULL,
    attempt_count                   integer         NOT NULL DEFAULT 0,
    completed_at_utc                timestamptz     NULL,
    concurrency_version             integer         NOT NULL DEFAULT 1,
    created_at_utc                  timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_escrow_disposition_operations PRIMARY KEY (disposition_operation_id),
    CONSTRAINT fk_edo_escrow_op FOREIGN KEY (escrow_operation_id)
        REFERENCES finance.escrow_operations (escrow_operation_id) ON DELETE RESTRICT,
    CONSTRAINT fk_edo_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_edo_ledger_commit FOREIGN KEY (ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,
    CONSTRAINT fk_edo_saga FOREIGN KEY (compensation_saga_id)
        REFERENCES finance.compensation_sagas (compensation_saga_id) ON DELETE RESTRICT,
    CONSTRAINT uq_edo_source_decision UNIQUE (source_decision_type, source_decision_id),

    CONSTRAINT chk_edo_source_type CHECK (source_decision_type IN ('LoadReversalRequest', 'LoadDispute', 'AwardValidityReview')),
    CONSTRAINT chk_edo_type CHECK (disposition_type IN ('NoFinancialImpact', 'FullRefundToOwner', 'FullReleaseToProvider', 'SplitSettlement')),
    CONSTRAINT chk_edo_status CHECK (disposition_status IN ('Pending', 'Processing', 'RetryScheduled', 'Completed', 'ManualReview')),
    CONSTRAINT chk_edo_amounts CHECK (
        total_escrow_amount > 0
        AND owner_refund_amount >= 0
        AND provider_payout_amount >= 0
        AND platform_fee_retained_amount >= 0
        AND (owner_refund_amount + provider_payout_amount + platform_fee_retained_amount) <= total_escrow_amount
    ),
    CONSTRAINT chk_edo_completed_commit CHECK (
        disposition_status <> 'Completed' OR (completed_at_utc IS NOT NULL AND (disposition_type = 'NoFinancialImpact' OR ledger_commit_id IS NOT NULL))
    ),
    CONSTRAINT chk_edo_notes CHECK (btrim(decision_notes) <> '' AND attempt_count >= 0 AND concurrency_version >= 1)
);

CREATE INDEX ix_edo_status_queue
    ON finance.escrow_disposition_operations (disposition_status, created_at_utc ASC);

-- 8c. finance.escrow_disposition_allocations (Per-Beneficiary Disposition Breakdown)
CREATE TABLE finance.escrow_disposition_allocations (
    allocation_id               uuid            NOT NULL DEFAULT gen_random_uuid(),
    disposition_operation_id    uuid            NOT NULL,
    beneficiary_role            text            NOT NULL,
    beneficiary_account_id      uuid            NULL,
    wallet_id                   uuid            NULL,
    allocated_amount            numeric(20,4)   NOT NULL,
    currency_code               char(3)         NOT NULL,
    created_at_utc              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_escrow_disposition_allocations PRIMARY KEY (allocation_id),
    CONSTRAINT fk_eda_disposition FOREIGN KEY (disposition_operation_id)
        REFERENCES finance.escrow_disposition_operations (disposition_operation_id) ON DELETE CASCADE,
    CONSTRAINT fk_eda_wallet FOREIGN KEY (wallet_id)
        REFERENCES finance.wallets (wallet_id) ON DELETE RESTRICT,
    CONSTRAINT fk_eda_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT chk_eda_role CHECK (beneficiary_role IN ('LoadOwner', 'WinningProvider', 'PlatformFeeRevenue')),
    CONSTRAINT chk_eda_amount CHECK (allocated_amount > 0)
);

-- 9. finance.financial_providers (Yemeni & Regional Banks / E-Wallets Catalog)
CREATE TABLE finance.financial_providers (
    provider_id                         uuid        NOT NULL DEFAULT gen_random_uuid(),
    provider_code                       text        NOT NULL,
    provider_category                   text        NOT NULL,
    country_iso2                        char(2)     NOT NULL,
    name_ar                             text        NOT NULL,
    name_en                             text        NOT NULL,
    supported_currencies                text[]      NOT NULL,
    supports_manual_receipt_topup       boolean     NOT NULL DEFAULT true,
    supports_api_topup                  boolean     NOT NULL DEFAULT false,
    supports_manual_payout              boolean     NOT NULL DEFAULT true,
    supports_api_payout                 boolean     NOT NULL DEFAULT false,
    is_api_enabled                      boolean     NOT NULL DEFAULT false,
    sort_order                          integer     NOT NULL DEFAULT 0,
    is_active                           boolean     NOT NULL DEFAULT true,
    created_at_utc                      timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz NOT NULL DEFAULT now(),
    updated_by_finance_admin_user_id    uuid        NULL,

    CONSTRAINT pk_financial_providers PRIMARY KEY (provider_id),
    CONSTRAINT fk_fp_country FOREIGN KEY (country_iso2)
        REFERENCES administration.countries (iso_alpha2) ON DELETE RESTRICT,
    CONSTRAINT uq_fp_code UNIQUE (provider_code),
    CONSTRAINT chk_fp_code_fmt CHECK (provider_code ~ '^[A-Z0-9_]+$'),
    CONSTRAINT chk_fp_category CHECK (provider_category IN ('Bank', 'MobileEWallet', 'PaymentGateway', 'RemittanceNetwork')),
    CONSTRAINT chk_fp_names CHECK (btrim(name_ar) <> '' AND btrim(name_en) <> ''),
    CONSTRAINT chk_fp_currencies CHECK (
        cardinality(supported_currencies) >= 1
        AND array_to_string(supported_currencies, ',') ~ '^[A-Z]{3}(,[A-Z]{3})*$'
    )
);

CREATE INDEX ix_fp_active_sort
    ON finance.financial_providers (is_active, country_iso2, provider_category, sort_order);

-- 10. finance.financial_provider_configurations (Versioned Configs, No Raw Secrets)
CREATE TABLE finance.financial_provider_configurations (
    provider_config_id                  uuid            NOT NULL DEFAULT gen_random_uuid(),
    financial_provider_id               uuid            NOT NULL,
    config_version                      integer         NOT NULL DEFAULT 1,
    is_current                          boolean         NOT NULL DEFAULT true,
    effective_from_utc                  timestamptz     NOT NULL DEFAULT now(),
    integration_mode                    text            NOT NULL DEFAULT 'ManualReceiptOnly',
    fee_type                            text            NOT NULL DEFAULT 'None',
    fee_value                           numeric(12,4)   NOT NULL DEFAULT 0,
    min_operation_amount                numeric(20,4)   NULL,
    max_operation_amount                numeric(20,4)   NULL,
    vault_secret_ref                    text            NULL,
    webhook_enabled                     boolean         NOT NULL DEFAULT false,
    is_active                           boolean         NOT NULL DEFAULT true,
    created_by_finance_admin_user_id    uuid            NOT NULL,
    created_at_utc                      timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_financial_provider_configs PRIMARY KEY (provider_config_id),
    CONSTRAINT fk_fpc_provider FOREIGN KEY (financial_provider_id)
        REFERENCES finance.financial_providers (provider_id) ON DELETE RESTRICT,
    CONSTRAINT uq_fpc_provider_version UNIQUE (financial_provider_id, config_version),
    CONSTRAINT chk_fpc_mode CHECK (integration_mode IN ('ManualReceiptOnly', 'ApiGateway', 'Hybrid')),
    CONSTRAINT chk_fpc_fee CHECK (fee_type IN ('None', 'Fixed', 'Percentage') AND fee_value >= 0),
    CONSTRAINT chk_fpc_bounds CHECK (
        config_version >= 1
        AND (min_operation_amount IS NULL OR min_operation_amount > 0)
        AND (max_operation_amount IS NULL OR (max_operation_amount > 0 AND (min_operation_amount IS NULL OR max_operation_amount >= min_operation_amount)))
    ),
    CONSTRAINT chk_fpc_api_requires_secret_ref CHECK (
        integration_mode = 'ManualReceiptOnly' OR vault_secret_ref IS NOT NULL
    )
);

CREATE UNIQUE INDEX uq_fpc_single_current_per_provider
    ON finance.financial_provider_configurations (financial_provider_id)
    WHERE is_current = true;

-- 11. finance.platform_financial_accounts (Hamoola Receiving & Payout Bank/Wallet Accounts)
CREATE TABLE finance.platform_financial_accounts (
    platform_account_id                 uuid            NOT NULL DEFAULT gen_random_uuid(),
    financial_provider_id               uuid            NOT NULL,
    linked_ledger_account_id            uuid            NOT NULL,
    currency_code                       char(3)         NOT NULL,
    identifier_type                     text            NOT NULL DEFAULT 'BankAccountNumber',
    account_display_name_ar             text            NOT NULL,
    account_display_name_en             text            NOT NULL,
    account_holder_name                 text            NOT NULL,
    account_number_or_identifier        text            NOT NULL,
    branch_or_routing_notes             text            NULL,
    is_allowed_for_topup                boolean         NOT NULL DEFAULT true,
    is_allowed_for_payout_source        boolean         NOT NULL DEFAULT false,
    daily_collection_limit              numeric(20,4)   NULL,
    sort_order                          integer         NOT NULL DEFAULT 0,
    is_active                           boolean         NOT NULL DEFAULT true,
    created_at_utc                      timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz     NOT NULL DEFAULT now(),
    managed_by_finance_admin_user_id    uuid            NULL,

    CONSTRAINT pk_platform_financial_accounts PRIMARY KEY (platform_account_id),
    CONSTRAINT fk_pfa_provider FOREIGN KEY (financial_provider_id)
        REFERENCES finance.financial_providers (provider_id) ON DELETE RESTRICT,
    CONSTRAINT fk_pfa_ledger_account FOREIGN KEY (linked_ledger_account_id)
        REFERENCES finance.ledger_accounts (ledger_account_id) ON DELETE RESTRICT,
    CONSTRAINT fk_pfa_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT chk_pfa_identifier_type CHECK (identifier_type IN (
        'BankAccountNumber', 'WalletMobileNumber', 'AlternativeAlias', 'MerchantPosCode', 'RemittanceRecipient', 'IBAN'
    )),
    CONSTRAINT chk_pfa_identifier_format CHECK (
        identifier_type NOT IN ('WalletMobileNumber', 'AlternativeAlias', 'RemittanceRecipient')
        OR btrim(account_number_or_identifier) ~ '^[0-9]{1,9}$'
    ),
    CONSTRAINT chk_pfa_names CHECK (
        btrim(account_display_name_ar) <> '' AND
        btrim(account_display_name_en) <> '' AND
        btrim(account_holder_name) <> '' AND
        btrim(account_number_or_identifier) <> ''
    ),
    CONSTRAINT chk_pfa_limit CHECK (daily_collection_limit IS NULL OR daily_collection_limit > 0)
);

CREATE UNIQUE INDEX uq_pfa_provider_currency_identifier
    ON finance.platform_financial_accounts (financial_provider_id, currency_code, identifier_type, upper(btrim(account_number_or_identifier)));

CREATE INDEX ix_pfa_topup_active
    ON finance.platform_financial_accounts (is_active, is_allowed_for_topup, currency_code, sort_order);

-- 12. finance.user_financial_accounts (Multiple Banks, E-Wallets & Remittance Profiles per User; Forbidden for FleetDriver)
CREATE TABLE finance.user_financial_accounts (
    user_financial_account_id           uuid        NOT NULL DEFAULT gen_random_uuid(),
    owner_account_id                    uuid        NOT NULL,
    financial_provider_id               uuid        NOT NULL,
    currency_code                       char(3)     NOT NULL,
    identifier_type                     text        NOT NULL DEFAULT 'BankAccountNumber',
    account_alias_name                  text        NULL,
    account_holder_name                 text        NOT NULL,
    account_number_or_identifier        text        NOT NULL,
    supports_topup                      boolean     NOT NULL DEFAULT true,
    supports_payout                     boolean     NOT NULL DEFAULT true,
    is_default_for_topup                boolean     NOT NULL DEFAULT false,
    is_default_for_payout               boolean     NOT NULL DEFAULT false,
    verification_status                 text        NOT NULL DEFAULT 'PendingVerification',
    verified_at_utc                     timestamptz NULL,
    verified_by_finance_admin_user_id   uuid        NULL,
    rejection_reason                    text        NULL,
    is_active                           boolean     NOT NULL DEFAULT true,
    created_at_utc                      timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_user_financial_accounts PRIMARY KEY (user_financial_account_id),
    CONSTRAINT fk_ufa_provider FOREIGN KEY (financial_provider_id)
        REFERENCES finance.financial_providers (provider_id) ON DELETE RESTRICT,
    CONSTRAINT fk_ufa_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT chk_ufa_identifier_type CHECK (identifier_type IN (
        'BankAccountNumber', 'WalletMobileNumber', 'AlternativeAlias', 'CustomerHasibId', 'RemittanceRecipient', 'IBAN'
    )),
    CONSTRAINT chk_ufa_identifier_format CHECK (
        identifier_type NOT IN ('WalletMobileNumber', 'AlternativeAlias', 'RemittanceRecipient')
        OR btrim(account_number_or_identifier) ~ '^[0-9]{1,9}$'
    ),
    CONSTRAINT chk_ufa_remittance_fullname CHECK (
        identifier_type <> 'RemittanceRecipient'
        OR array_length(regexp_split_to_array(btrim(account_holder_name), '\s+'), 1) >= 4
    ),
    CONSTRAINT chk_ufa_names CHECK (btrim(account_holder_name) <> '' AND btrim(account_number_or_identifier) <> ''),
    CONSTRAINT chk_ufa_capabilities CHECK (supports_topup = true OR supports_payout = true),
    CONSTRAINT chk_ufa_verification CHECK (verification_status IN (
        'PendingVerification', 'Verified', 'Rejected', 'Disabled'
    )),
    CONSTRAINT chk_ufa_defaults_require_capability CHECK (
        (is_default_for_topup = false OR supports_topup = true)
        AND
        (is_default_for_payout = false OR (supports_payout = true AND verification_status = 'Verified'))
    )
);

CREATE UNIQUE INDEX uq_ufa_unique_identifier
    ON finance.user_financial_accounts (
        owner_account_id, financial_provider_id, currency_code, identifier_type, upper(btrim(account_number_or_identifier))
    )
    WHERE is_active = true;

CREATE UNIQUE INDEX uq_ufa_default_topup
    ON finance.user_financial_accounts (owner_account_id, currency_code)
    WHERE is_default_for_topup = true AND is_active = true;

CREATE UNIQUE INDEX uq_ufa_default_payout
    ON finance.user_financial_accounts (owner_account_id, currency_code)
    WHERE is_default_for_payout = true AND is_active = true;

-- 13. finance.wallet_topup_requests (Symmetrical Bank / E-Wallet / POS / Remittance Top-Ups into Platform Accounts)
CREATE TABLE finance.wallet_topup_requests (
    topup_request_id                    uuid            NOT NULL DEFAULT gen_random_uuid(),
    wallet_id                           uuid            NOT NULL,
    owner_account_id                    uuid            NOT NULL,
    requested_by_actor_user_id          uuid            NOT NULL,
    user_financial_account_id           uuid            NULL,
    platform_financial_account_id       uuid            NOT NULL,
    financial_provider_id               uuid            NOT NULL,
    provider_config_id                  uuid            NULL,

    topup_method                        text            NOT NULL,
    currency_code                       char(3)         NOT NULL,
    amount                              numeric(20,4)   NOT NULL,
    external_reference_number           text            NULL,
    receipt_attachment_key              text            NULL,
    sender_reference_hint               text            NULL,
    user_notes                          text            NULL,
    topup_status                        text            NOT NULL DEFAULT 'PendingFinanceReview',

    reviewed_by_finance_admin_user_id   uuid            NULL,
    reviewed_at_utc                     timestamptz     NULL,
    review_notes                        text            NULL,
    credit_ledger_commit_id             uuid            NULL,

    idempotency_key                     text            NOT NULL,
    request_version                     integer         NOT NULL DEFAULT 1,
    created_at_utc                      timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz     NOT NULL DEFAULT now(),
    credited_at_utc                     timestamptz     NULL,

    CONSTRAINT pk_wallet_topup_requests PRIMARY KEY (topup_request_id),
    CONSTRAINT fk_wtr_wallet FOREIGN KEY (wallet_id)
        REFERENCES finance.wallets (wallet_id) ON DELETE RESTRICT,
    CONSTRAINT fk_wtr_user_account FOREIGN KEY (user_financial_account_id)
        REFERENCES finance.user_financial_accounts (user_financial_account_id) ON DELETE RESTRICT,
    CONSTRAINT fk_wtr_platform_account FOREIGN KEY (platform_financial_account_id)
        REFERENCES finance.platform_financial_accounts (platform_account_id) ON DELETE RESTRICT,
    CONSTRAINT fk_wtr_provider FOREIGN KEY (financial_provider_id)
        REFERENCES finance.financial_providers (provider_id) ON DELETE RESTRICT,
    CONSTRAINT fk_wtr_provider_config FOREIGN KEY (provider_config_id)
        REFERENCES finance.financial_provider_configurations (provider_config_id) ON DELETE RESTRICT,
    CONSTRAINT fk_wtr_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_wtr_credit_commit FOREIGN KEY (credit_ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,

    CONSTRAINT chk_wtr_method CHECK (topup_method IN (
        'BankTransfer', 'WalletTransfer', 'MerchantPosPayment', 'RemittanceTransfer', 'AutomatedGateway'
    )),
    CONSTRAINT chk_wtr_amount_positive CHECK (amount > 0),
    CONSTRAINT chk_wtr_status CHECK (topup_status IN (
        'PendingPayment', 'PendingFinanceReview', 'ApprovedCredited', 'Rejected', 'Failed', 'Expired'
    )),
    CONSTRAINT chk_wtr_credit_rule CHECK (
        (topup_status <> 'ApprovedCredited' AND credit_ledger_commit_id IS NULL AND credited_at_utc IS NULL)
        OR
        (topup_status = 'ApprovedCredited' AND credit_ledger_commit_id IS NOT NULL AND credited_at_utc IS NOT NULL)
    ),
    CONSTRAINT chk_wtr_receipt_rule CHECK (
        topup_method = 'AutomatedGateway' OR (
            external_reference_number IS NOT NULL AND btrim(external_reference_number) <> ''
            AND receipt_attachment_key IS NOT NULL AND btrim(receipt_attachment_key) <> ''
        )
    ),
    CONSTRAINT chk_wtr_version CHECK (request_version >= 1 AND btrim(idempotency_key) <> '')
);

CREATE UNIQUE INDEX uq_wtr_owner_idempotency
    ON finance.wallet_topup_requests (owner_account_id, idempotency_key);

CREATE UNIQUE INDEX uq_wtr_platform_ext_ref
    ON finance.wallet_topup_requests (platform_financial_account_id, upper(btrim(external_reference_number)))
    WHERE external_reference_number IS NOT NULL AND topup_status IN ('PendingFinanceReview', 'ApprovedCredited');

CREATE INDEX ix_wtr_finance_queue
    ON finance.wallet_topup_requests (topup_status, created_at_utc ASC);

-- 14. finance.payout_requests (Symmetrical External Withdrawals to Verified User Accounts/Remittances; Audited by FinanceAdmin)
CREATE TABLE finance.payout_requests (
    payout_request_id                   uuid            NOT NULL DEFAULT gen_random_uuid(),
    wallet_id                           uuid            NOT NULL,
    owner_account_id                    uuid            NOT NULL,
    requested_by_actor_user_id          uuid            NOT NULL,
    user_financial_account_id           uuid            NOT NULL,
    platform_financial_account_id       uuid            NULL,
    financial_provider_id               uuid            NOT NULL,
    provider_config_id                  uuid            NULL,

    payout_method                       text            NOT NULL,
    currency_code                       char(3)         NOT NULL,
    requested_amount                    numeric(20,4)   NOT NULL,
    provider_fee_amount                 numeric(20,4)   NOT NULL DEFAULT 0,
    net_disbursement_amount             numeric(20,4)   NOT NULL,
    payout_status                       text            NOT NULL DEFAULT 'PendingFinanceReview',

    hold_ledger_commit_id               uuid            NOT NULL,
    settlement_ledger_commit_id         uuid            NULL,
    reversal_ledger_commit_id           uuid            NULL,
    external_payout_reference           text            NULL,
    payout_receipt_attachment_key       text            NULL,

    reviewed_by_finance_admin_user_id   uuid            NULL,
    reviewed_at_utc                     timestamptz     NULL,
    review_notes                        text            NULL,
    disbursed_at_utc                    timestamptz     NULL,

    idempotency_key                     text            NOT NULL,
    request_version                     integer         NOT NULL DEFAULT 1,
    created_at_utc                      timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_payout_requests PRIMARY KEY (payout_request_id),
    CONSTRAINT fk_pr_wallet FOREIGN KEY (wallet_id)
        REFERENCES finance.wallets (wallet_id) ON DELETE RESTRICT,
    CONSTRAINT fk_pr_user_account FOREIGN KEY (user_financial_account_id)
        REFERENCES finance.user_financial_accounts (user_financial_account_id) ON DELETE RESTRICT,
    CONSTRAINT fk_pr_platform_account FOREIGN KEY (platform_financial_account_id)
        REFERENCES finance.platform_financial_accounts (platform_account_id) ON DELETE RESTRICT,
    CONSTRAINT fk_pr_provider FOREIGN KEY (financial_provider_id)
        REFERENCES finance.financial_providers (provider_id) ON DELETE RESTRICT,
    CONSTRAINT fk_pr_provider_config FOREIGN KEY (provider_config_id)
        REFERENCES finance.financial_provider_configurations (provider_config_id) ON DELETE RESTRICT,
    CONSTRAINT fk_pr_currency FOREIGN KEY (currency_code)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_pr_hold_commit FOREIGN KEY (hold_ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,
    CONSTRAINT fk_pr_settlement_commit FOREIGN KEY (settlement_ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,
    CONSTRAINT fk_pr_reversal_commit FOREIGN KEY (reversal_ledger_commit_id)
        REFERENCES finance.ledger_commits (ledger_commit_id) ON DELETE RESTRICT,

    CONSTRAINT chk_pr_method CHECK (payout_method IN (
        'BankTransfer', 'WalletTransfer', 'MerchantPosPayment', 'RemittanceTransfer', 'AutomatedGateway'
    )),
    CONSTRAINT chk_pr_amounts CHECK (
        requested_amount > 0
        AND provider_fee_amount >= 0
        AND net_disbursement_amount > 0
        AND net_disbursement_amount = requested_amount - provider_fee_amount
    ),
    CONSTRAINT chk_pr_status CHECK (payout_status IN (
        'PendingFinanceReview', 'ApprovedProcessing', 'Disbursed', 'Rejected', 'Failed'
    )),
    CONSTRAINT chk_pr_disburse_rule CHECK (
        payout_status <> 'Disbursed' OR (
            settlement_ledger_commit_id IS NOT NULL
            AND disbursed_at_utc IS NOT NULL
            AND external_payout_reference IS NOT NULL AND btrim(external_payout_reference) <> ''
        )
    ),
    CONSTRAINT chk_pr_version CHECK (request_version >= 1 AND btrim(idempotency_key) <> '')
);

CREATE UNIQUE INDEX uq_pr_owner_idempotency
    ON finance.payout_requests (owner_account_id, idempotency_key);

CREATE INDEX ix_pr_finance_queue
    ON finance.payout_requests (payout_status, created_at_utc ASC);

-- ============================================================================
-- Seed v1 Manual-Receipt Yemeni Financial Providers Directory (Zero Secrets / API Keys)
-- Compliant with DEC-FIN-001 §4: API integration flags remain FALSE until configured
-- securely by FinanceAdmin in AdminWeb.
-- ============================================================================
INSERT INTO finance.financial_providers (
    provider_id, provider_code, provider_category, country_iso2, name_ar, name_en,
    supported_currencies, supports_manual_receipt_topup, supports_api_topup,
    supports_manual_payout, supports_api_payout, is_api_enabled, sort_order
) VALUES
    ('80000000-0000-0000-0000-000000000001', 'AL_KURAIMI_BANK', 'Bank', 'YE', 'بنك الكريمي الإسلامي / إم فلوس', 'Al-Kuraimi Islamic Microfinance Bank', ARRAY['YER','SAR','USD'], true, false, true, false, false, 1),
    ('80000000-0000-0000-0000-000000000002', 'JAWALI_WALLET', 'MobileEWallet', 'YE', 'محفظة جوالي', 'Jawali E-Wallet', ARRAY['YER','SAR','USD'], true, false, true, false, false, 2),
    ('80000000-0000-0000-0000-000000000003', 'ONE_CASH_WALLET', 'MobileEWallet', 'YE', 'محفظة ون كاش', 'ONE Cash E-Wallet', ARRAY['YER','SAR','USD'], true, false, true, false, false, 3),
    ('80000000-0000-0000-0000-000000000004', 'JAIB_WALLET', 'MobileEWallet', 'YE', 'محفظة جيب', 'Jaib E-Wallet', ARRAY['YER','SAR','USD'], true, false, true, false, false, 4),
    ('80000000-0000-0000-0000-000000000005', 'FLOOSAK_WALLET', 'MobileEWallet', 'YE', 'محفظة فلوسك (بنك اليمن والكويت)', 'Floosak E-Wallet (YKB)', ARRAY['YER','SAR','USD'], true, false, true, false, false, 5),
    ('80000000-0000-0000-0000-000000000006', 'CAC_BANK_MM', 'Bank', 'YE', 'كاك بنك / موبايل موني', 'CAC Bank & Mobile Money', ARRAY['YER','SAR','USD'], true, false, true, false, false, 6),
    ('80000000-0000-0000-0000-000000000007', 'TADHAMON_BANK', 'Bank', 'YE', 'بنك التضامن / محفظتي', 'Tadhamon Bank & Mahfathati', ARRAY['YER','SAR','USD'], true, false, true, false, false, 7),
    ('80000000-0000-0000-0000-000000000008', 'CASH_PAY_WALLET', 'MobileEWallet', 'YE', 'محفظة كاش (كاش باي)', 'Cash E-Wallet (Cash Pay)', ARRAY['YER','SAR','USD'], true, false, true, false, false, 8),
    ('80000000-0000-0000-0000-000000000009', 'PYES_AL_AMAL', 'MobileEWallet', 'YE', 'محفظة بيس (بنك الأمل)', 'PYes E-Wallet (Al-Amal Bank)', ARRAY['YER'], true, false, true, false, false, 9),
    ('80000000-0000-0000-0000-000000000010', 'SABACASH_WALLET', 'MobileEWallet', 'YE', 'محفظة سبأكاش', 'SabaCash E-Wallet', ARRAY['YER'], true, false, true, false, false, 10),
    ('80000000-0000-0000-0000-000000000011', 'SHAMIL_MONEY', 'Bank', 'YE', 'مصرف الشامل / شامل موني', 'Shamil Bank & Shamil Money', ARRAY['YER','SAR','USD'], true, false, true, false, false, 11),
    ('80000000-0000-0000-0000-000000000012', 'AL_NAJM_EXPRESS', 'RemittanceNetwork', 'YE', 'شبكة النجم للحوالات', 'Al-Najm Express Network', ARRAY['YER','SAR','USD'], true, false, true, false, false, 12),
    ('80000000-0000-0000-0000-000000000013', 'AL_IMTIYAZ_EXPRESS', 'RemittanceNetwork', 'YE', 'شبكة الامتياز للحوالات', 'Al-Imtiyaz Express Network', ARRAY['YER','SAR','USD'], true, false, true, false, false, 13),
    ('80000000-0000-0000-0000-000000000014', 'KURAIMI_EXPRESS', 'RemittanceNetwork', 'YE', 'الكريمي إكسبرس', 'Kuraimi Express Network', ARRAY['YER','SAR','USD'], true, false, true, false, false, 14),
    ('80000000-0000-0000-0000-000000000015', 'YEMEN_EXPRESS', 'RemittanceNetwork', 'YE', 'يمن إكسبرس', 'Yemen Express Network', ARRAY['YER','SAR','USD'], true, false, true, false, false, 15),
    ('80000000-0000-0000-0000-000000000016', 'AL_HAZMI_EXPRESS', 'RemittanceNetwork', 'YE', 'شبكة الحزمي للصرافة', 'Al-Hazmi Express Network', ARRAY['YER','SAR','USD'], true, false, true, false, false, 16)
ON CONFLICT (provider_code) DO NOTHING;

COMMIT;
