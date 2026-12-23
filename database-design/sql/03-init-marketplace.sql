-- ============================================================================
-- Hamoola Central Database Schema — Marketplace, Holds, Awarding, Reversals & Disputes DDL (PH02-PH05)
-- Target Engine: PostgreSQL 18 + PostGIS
-- Total Tables: 8 (marketplace.*)
-- ============================================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS marketplace;

-- 1. Load Publishing Cycles
CREATE TABLE marketplace.load_publishing_cycles (
    publishing_cycle_id                 uuid        NOT NULL DEFAULT gen_random_uuid(),
    load_id                             uuid        NOT NULL,
    owner_account_id                    uuid        NOT NULL,
    published_by_actor_user_id          uuid        NOT NULL,
    cycle_number                        integer     NOT NULL,
    cycle_version                       integer     NOT NULL DEFAULT 1,
    cycle_status                        text        NOT NULL DEFAULT 'Published',

    pricing_mode                        text        NOT NULL,
    audience                            text        NOT NULL,
    distribution_scope                  text        NOT NULL,
    current_distribution_phase          text        NOT NULL,
    settings_version_snapshot           integer     NOT NULL DEFAULT 1,
    owner_commission_rate_snapshot      numeric(5,4) NOT NULL DEFAULT 0,
    provider_commission_rate_snapshot   numeric(5,4) NOT NULL DEFAULT 0,
    pre_hold_operation_id               uuid        NULL,

    network_owner_account_id            uuid        NULL,
    network_phase_duration_minutes      integer     NULL,
    network_phase_deadline_utc          timestamptz NULL,
    transitioned_to_open_market_at_utc  timestamptz NULL,
    original_bidding_deadline_utc       timestamptz NULL,
    bidding_deadline_utc                timestamptz NULL,
    bidding_extension_count             integer     NOT NULL DEFAULT 0,

    published_at_utc                    timestamptz NOT NULL DEFAULT now(),
    suspended_at_utc                    timestamptz NULL,
    suspended_by_actor_user_id          uuid        NULL,
    suspension_reason_code              text        NULL,
    suspension_notes                    text        NULL,
    resumed_at_utc                      timestamptz NULL,
    resumed_by_actor_user_id            uuid        NULL,
    resume_notes                        text        NULL,
    closed_at_utc                       timestamptz NULL,
    closed_by_actor_user_id             uuid        NULL,
    closed_by_actor_role                text        NULL,
    close_reason_code                   text        NULL,
    close_notes                         text        NULL,
    idempotency_key                     text        NULL,
    created_at_utc                      timestamptz NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT pk_load_publishing_cycles PRIMARY KEY (publishing_cycle_id),
    CONSTRAINT uq_lpc_load_cycle_number UNIQUE (load_id, cycle_number),

    CONSTRAINT fk_lpc_pricing_mode_policy FOREIGN KEY (pricing_mode)
        REFERENCES administration.pricing_mode_policies (pricing_mode_code) ON DELETE RESTRICT,
    CONSTRAINT fk_lpc_audience_policy FOREIGN KEY (audience)
        REFERENCES administration.publishing_audience_policies (audience_code) ON DELETE RESTRICT,
    CONSTRAINT fk_lpc_distribution_policy FOREIGN KEY (distribution_scope)
        REFERENCES administration.publishing_distribution_policies (distribution_scope_code) ON DELETE RESTRICT,

    CONSTRAINT chk_lpc_cycle_number CHECK (cycle_number >= 1),
    CONSTRAINT chk_lpc_cycle_version CHECK (cycle_version >= 1),
    CONSTRAINT chk_lpc_status CHECK (cycle_status IN (
        'Published', 'Suspended', 'Awarded', 'BiddingExpired',
        'BiddingClosed', 'ClosedByMaterialEdit', 'ClosedByAdmin'
    )),
    CONSTRAINT chk_lpc_pricing_mode CHECK (pricing_mode IN ('OpenBidding', 'FixedPriceInstantBook')),
    CONSTRAINT chk_lpc_audience CHECK (audience IN (
        'AllProviders', 'IndependentDriversOnly', 'TransportPartnersOnly'
    )),
    CONSTRAINT chk_lpc_distribution_scope CHECK (distribution_scope IN (
        'OpenMarketplaceOnly', 'PrivateNetworkOnly', 'NetworkThenMarketplace'
    )),
    CONSTRAINT chk_lpc_distribution_phase CHECK (current_distribution_phase IN (
        'PrivateNetwork', 'OpenMarketplace'
    )),
    CONSTRAINT chk_lpc_network_phase_consistency CHECK (
        (
            distribution_scope = 'OpenMarketplaceOnly'
            AND current_distribution_phase = 'OpenMarketplace'
            AND network_owner_account_id IS NULL
            AND network_phase_duration_minutes IS NULL
            AND network_phase_deadline_utc IS NULL
        )
        OR
        (
            distribution_scope = 'PrivateNetworkOnly'
            AND current_distribution_phase = 'PrivateNetwork'
            AND network_owner_account_id IS NOT NULL
        )
        OR
        (
            distribution_scope = 'NetworkThenMarketplace'
            AND network_owner_account_id IS NOT NULL
            AND network_phase_duration_minutes IS NOT NULL
            AND network_phase_duration_minutes > 0
            AND network_phase_deadline_utc IS NOT NULL
            AND (
                current_distribution_phase = 'PrivateNetwork'
                OR transitioned_to_open_market_at_utc IS NOT NULL
            )
        )
    ),
    CONSTRAINT chk_lpc_bidding_deadline CHECK (
        (pricing_mode <> 'OpenBidding' AND original_bidding_deadline_utc IS NULL AND bidding_extension_count = 0)
        OR
        (pricing_mode = 'OpenBidding' AND bidding_deadline_utc IS NOT NULL AND bidding_extension_count >= 0)
    ),
    CONSTRAINT chk_lpc_suspension_consistency CHECK (
        cycle_status <> 'Suspended' OR (
            suspended_at_utc IS NOT NULL AND btrim(COALESCE(suspension_reason_code, '')) <> ''
        )
    ),
    CONSTRAINT chk_lpc_closed_admin_consistency CHECK (
        cycle_status <> 'ClosedByAdmin' OR (
            closed_by_actor_user_id IS NOT NULL
            AND closed_by_actor_role IN ('Admin', 'FinanceAdmin', 'SuperAdmin')
            AND btrim(COALESCE(close_reason_code, '')) <> ''
        )
    ),
    CONSTRAINT chk_lpc_settings_and_rates CHECK (
        settings_version_snapshot >= 1
        AND owner_commission_rate_snapshot BETWEEN 0 AND 1
        AND provider_commission_rate_snapshot BETWEEN 0 AND 1
    ),
    -- OpenBidding never has a pre-hold; FixedPriceInstantBook pre-hold is governed dynamically by SystemSettings.require_pre_hold_on_instant_book_publish
    CONSTRAINT chk_lpc_instant_book_pre_hold CHECK (
        pricing_mode <> 'OpenBidding' OR pre_hold_operation_id IS NULL
    ),
    CONSTRAINT chk_lpc_closed_timestamp CHECK (
        (cycle_status IN ('Published', 'Suspended') AND closed_at_utc IS NULL)
        OR
        (cycle_status NOT IN ('Published', 'Suspended') AND closed_at_utc IS NOT NULL)
    )
);

CREATE UNIQUE INDEX uq_lpc_active_per_load
    ON marketplace.load_publishing_cycles (load_id)
    WHERE cycle_status IN ('Published', 'Suspended');

CREATE UNIQUE INDEX uq_lpc_owner_idempotency
    ON marketplace.load_publishing_cycles (owner_account_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

CREATE INDEX ix_lpc_active_board
    ON marketplace.load_publishing_cycles (cycle_status, audience, current_distribution_phase, bidding_deadline_utc);

CREATE INDEX ix_lpc_network_transition
    ON marketplace.load_publishing_cycles (network_phase_deadline_utc)
    WHERE cycle_status = 'Published'
      AND distribution_scope = 'NetworkThenMarketplace'
      AND current_distribution_phase = 'PrivateNetwork';

-- 2. Load Publishing Snapshots (1:1 Immutable Marketplace Read Model)
CREATE TABLE marketplace.load_publishing_snapshots (
    publishing_cycle_id         uuid                    NOT NULL,
    load_id                     uuid                    NOT NULL,
    public_load_number          text                    NOT NULL,
    load_source                 text                    NOT NULL,
    booking_model               text                    NOT NULL,

    primary_cargo_category_id   uuid                    NOT NULL,
    custom_cargo_category_name  text                    NULL,
    estimated_total_weight_kg   numeric(12,2)           NOT NULL,
    estimated_total_volume_cbm  numeric(10,3)           NULL,

    truck_type_selection_mode   text                    NOT NULL,
    truck_type_id               uuid                    NULL,
    custom_truck_specification  text                    NULL,
    body_type_id                uuid                    NULL,
    trailer_type_id             uuid                    NULL,
    required_temp_min_c         numeric(5,2)            NULL,
    required_temp_max_c         numeric(5,2)            NULL,
    temp_control_mode           text                    NULL,
    requires_special_permit     boolean                 NOT NULL DEFAULT false,

    freight_price_amount        numeric(12,2)           NULL,
    load_currency               char(3)                 NOT NULL,

    origin_region_id            uuid                    NOT NULL,
    origin_city_id              uuid                    NULL,
    origin_logistics_hub_id     uuid                    NULL,
    origin_district_id          uuid                    NULL,
    origin_search_point         geography(Point, 4326)  NOT NULL,

    destination_region_id       uuid                    NOT NULL,
    destination_city_id         uuid                    NULL,
    destination_logistics_hub_id uuid                   NULL,
    destination_district_id     uuid                    NULL,

    stop_count                  integer                 NOT NULL,
    pickup_window_start_utc     timestamptz             NOT NULL,
    pickup_window_end_utc       timestamptz             NOT NULL,
    delivery_deadline_utc       timestamptz             NULL,
    estimated_distance_km       numeric(8,2)            NULL,
    estimated_duration_minutes  integer                 NULL,
    route_polyline              text                    NULL,

    snapshot_payload            jsonb                   NOT NULL,
    created_at_utc              timestamptz             NOT NULL DEFAULT now(),

    CONSTRAINT pk_load_publishing_snapshots PRIMARY KEY (publishing_cycle_id),
    CONSTRAINT fk_lps_cycle FOREIGN KEY (publishing_cycle_id)
        REFERENCES marketplace.load_publishing_cycles (publishing_cycle_id) ON DELETE RESTRICT,

    -- Cross-Schema FKs to Static Administration Catalogs (ADR-DB-001)
    CONSTRAINT fk_lps_cargo_category FOREIGN KEY (primary_cargo_category_id)
        REFERENCES administration.cargo_categories (cargo_category_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_truck_type FOREIGN KEY (truck_type_id)
        REFERENCES administration.truck_types (truck_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_body_type FOREIGN KEY (body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_trailer_type FOREIGN KEY (trailer_type_id)
        REFERENCES administration.trailer_types (trailer_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_currency FOREIGN KEY (load_currency)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_origin_region FOREIGN KEY (origin_region_id)
        REFERENCES administration.regions (region_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_origin_city FOREIGN KEY (origin_city_id)
        REFERENCES administration.cities (city_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_origin_hub FOREIGN KEY (origin_logistics_hub_id)
        REFERENCES administration.logistics_hubs (hub_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_origin_district FOREIGN KEY (origin_district_id)
        REFERENCES administration.districts (district_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_dest_region FOREIGN KEY (destination_region_id)
        REFERENCES administration.regions (region_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_dest_city FOREIGN KEY (destination_city_id)
        REFERENCES administration.cities (city_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_dest_hub FOREIGN KEY (destination_logistics_hub_id)
        REFERENCES administration.logistics_hubs (hub_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lps_dest_district FOREIGN KEY (destination_district_id)
        REFERENCES administration.districts (district_id) ON DELETE RESTRICT,

    CONSTRAINT chk_lps_origin_location_ref CHECK (
        origin_city_id IS NOT NULL OR origin_logistics_hub_id IS NOT NULL
    ),
    CONSTRAINT chk_lps_dest_location_ref CHECK (
        destination_city_id IS NOT NULL OR destination_logistics_hub_id IS NOT NULL
    ),

    CONSTRAINT chk_lps_positive_metrics CHECK (
        estimated_total_weight_kg > 0
        AND (estimated_total_volume_cbm IS NULL OR estimated_total_volume_cbm > 0)
        AND (freight_price_amount IS NULL OR freight_price_amount > 0)
        AND stop_count >= 2
    ),
    CONSTRAINT chk_lps_windows CHECK (
        pickup_window_end_utc >= pickup_window_start_utc
        AND (delivery_deadline_utc IS NULL OR delivery_deadline_utc >= pickup_window_start_utc)
    )
);

CREATE INDEX ix_lps_market_filter
    ON marketplace.load_publishing_snapshots (
        origin_city_id, destination_city_id, load_currency, truck_type_id, pickup_window_start_utc
    )
    WHERE origin_city_id IS NOT NULL AND destination_city_id IS NOT NULL;

CREATE INDEX ix_lps_hub_market_filter
    ON marketplace.load_publishing_snapshots (
        origin_logistics_hub_id, destination_logistics_hub_id, load_currency, truck_type_id, pickup_window_start_utc
    )
    WHERE origin_logistics_hub_id IS NOT NULL OR destination_logistics_hub_id IS NOT NULL;

CREATE INDEX ix_lps_region_market_filter
    ON marketplace.load_publishing_snapshots (
        origin_region_id, destination_region_id, load_currency, truck_type_id, pickup_window_start_utc
    );

CREATE INDEX ix_lps_origin_geog
    ON marketplace.load_publishing_snapshots USING GIST (origin_search_point);

-- Immutability Trigger for Frozen Snapshots
CREATE OR REPLACE FUNCTION marketplace.fn_prevent_snapshot_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Table %.% is an immutable publishing snapshot; % operations are forbidden.',
        TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP;
END;
$$;

CREATE TRIGGER trg_load_publishing_snapshots_immutable
    BEFORE UPDATE OR DELETE ON marketplace.load_publishing_snapshots
    FOR EACH ROW
    EXECUTE FUNCTION marketplace.fn_prevent_snapshot_mutation();

-- 3. Load Holds (Concurrent Operational, Financial & Compliance Suspension Reasons)
CREATE TABLE marketplace.load_holds (
    hold_id                     uuid        NOT NULL DEFAULT gen_random_uuid(),
    load_id                     uuid        NOT NULL,
    publishing_cycle_id         uuid        NULL,
    hold_category               text        NOT NULL,
    reason_code                 text        NOT NULL,
    reason_notes                text        NOT NULL,
    source_system               text        NOT NULL DEFAULT 'Administration',
    external_reference_id       text        NULL,
    is_active                   boolean     NOT NULL DEFAULT true,
    placed_by_actor_user_id     uuid        NOT NULL,
    placed_by_role              text        NOT NULL,
    placed_at_utc               timestamptz NOT NULL DEFAULT now(),
    lifted_by_actor_user_id     uuid        NULL,
    lifted_by_role              text        NULL,
    lifted_at_utc               timestamptz NULL,
    lift_notes                  text        NULL,
    concurrency_version         integer     NOT NULL DEFAULT 1,

    CONSTRAINT pk_load_holds PRIMARY KEY (hold_id),
    CONSTRAINT fk_lh_cycle FOREIGN KEY (publishing_cycle_id)
        REFERENCES marketplace.load_publishing_cycles (publishing_cycle_id) ON DELETE RESTRICT,
    CONSTRAINT chk_lh_category CHECK (hold_category IN ('Operational', 'Financial', 'Compliance_CR')),
    CONSTRAINT chk_lh_source_system CHECK (source_system IN ('Administration', 'Finance', 'AccountsCompliance', 'System')),
    CONSTRAINT chk_lh_placed_role CHECK (placed_by_role IN ('Admin', 'FinanceAdmin', 'SuperAdmin', 'System')),
    CONSTRAINT chk_lh_lifted_role CHECK (lifted_by_role IS NULL OR lifted_by_role IN ('Admin', 'FinanceAdmin', 'SuperAdmin', 'System')),
    CONSTRAINT chk_lh_reason_nonempty CHECK (btrim(reason_code) <> '' AND btrim(reason_notes) <> ''),
    CONSTRAINT chk_lh_version CHECK (concurrency_version >= 1),
    CONSTRAINT chk_lh_lift_consistency CHECK (
        (is_active = true  AND lifted_at_utc IS NULL AND lifted_by_actor_user_id IS NULL AND lifted_by_role IS NULL AND lift_notes IS NULL)
        OR
        (is_active = false AND lifted_at_utc IS NOT NULL AND lifted_by_actor_user_id IS NOT NULL AND lifted_by_role IS NOT NULL AND btrim(COALESCE(lift_notes, '')) <> '')
    )
);

CREATE UNIQUE INDEX uq_lh_active_reason_per_load
    ON marketplace.load_holds (load_id, hold_category, reason_code)
    WHERE is_active = true;

CREATE INDEX ix_lh_active_queue
    ON marketplace.load_holds (hold_category, placed_at_utc ASC)
    WHERE is_active = true;

-- 4. Bids Table (OpenBidding Only)
CREATE TABLE marketplace.bids (
    bid_id                              uuid            NOT NULL DEFAULT gen_random_uuid(),
    publishing_cycle_id                 uuid            NOT NULL,
    load_id                             uuid            NOT NULL,
    bidder_account_id                   uuid            NOT NULL,
    submitted_by_actor_user_id          uuid            NOT NULL,
    bidder_type                         text            NOT NULL,
    submitted_in_phase                  text            NOT NULL,
    is_network_member_at_submission     boolean         NOT NULL DEFAULT false,

    bid_status                          text            NOT NULL DEFAULT 'Pending',
    bid_version                         integer         NOT NULL DEFAULT 1,
    offered_amount                      numeric(12,2)   NOT NULL,
    load_currency                       char(3)         NOT NULL,

    proposed_vehicle_id                 uuid            NULL,
    proposed_truck_type_id              uuid            NULL,
    proposed_body_type_id               uuid            NULL,
    proposed_trailer_type_id            uuid            NULL,
    proposed_vehicle_summary            text            NULL,
    driver_notes                        text            NULL,

    is_edited                           boolean         NOT NULL DEFAULT false,
    last_revised_at_utc                 timestamptz     NULL,
    withdrawn_at_utc                    timestamptz     NULL,
    withdrawal_reason                   text            NULL,
    decided_at_utc                      timestamptz     NULL,
    decided_by_actor_user_id            uuid            NULL,
    moderation_reason                   text            NULL,
    idempotency_key                     text            NULL,
    created_at_utc                      timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                      timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_bids PRIMARY KEY (bid_id),
    CONSTRAINT fk_bids_cycle FOREIGN KEY (publishing_cycle_id)
        REFERENCES marketplace.load_publishing_cycles (publishing_cycle_id) ON DELETE RESTRICT,

    -- Cross-Schema FKs to Static Administration Catalogs (ADR-DB-001)
    CONSTRAINT fk_bids_currency FOREIGN KEY (load_currency)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_bids_truck_type FOREIGN KEY (proposed_truck_type_id)
        REFERENCES administration.truck_types (truck_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_bids_body_type FOREIGN KEY (proposed_body_type_id)
        REFERENCES administration.body_types (body_type_id) ON DELETE RESTRICT,
    CONSTRAINT fk_bids_trailer_type FOREIGN KEY (proposed_trailer_type_id)
        REFERENCES administration.trailer_types (trailer_type_id) ON DELETE RESTRICT,

    CONSTRAINT chk_bids_bidder_type CHECK (bidder_type IN ('IndependentDriver', 'TransportPartner')),
    CONSTRAINT chk_bids_submitted_phase CHECK (submitted_in_phase IN ('PrivateNetwork', 'OpenMarketplace')),
    CONSTRAINT chk_bids_status CHECK (bid_status IN (
        'Pending', 'Accepted', 'Withdrawn', 'Rejected', 'NotSelected', 'ExpiredOrClosed', 'DisqualifiedByAdmin'
    )),
    CONSTRAINT chk_bids_status_metadata CHECK (
        (bid_status <> 'Withdrawn' OR withdrawn_at_utc IS NOT NULL)
        AND
        (bid_status NOT IN ('Accepted', 'Rejected') OR decided_at_utc IS NOT NULL)
        AND
        (bid_status <> 'DisqualifiedByAdmin' OR (
            decided_at_utc IS NOT NULL
            AND decided_by_actor_user_id IS NOT NULL
            AND btrim(COALESCE(moderation_reason, '')) <> ''
        ))
    ),
    CONSTRAINT chk_bids_version CHECK (bid_version >= 1),
    CONSTRAINT chk_bids_amount_positive CHECK (offered_amount > 0),
    CONSTRAINT chk_bids_vehicle_by_bidder_type CHECK (
        (bidder_type = 'IndependentDriver' AND proposed_vehicle_id IS NOT NULL)
        OR
        (bidder_type = 'TransportPartner' AND proposed_vehicle_id IS NULL)
    ),
    CONSTRAINT chk_bids_edit_consistency CHECK (
        (is_edited = false AND last_revised_at_utc IS NULL) OR
        (is_edited = true  AND last_revised_at_utc IS NOT NULL)
    )
);

CREATE UNIQUE INDEX uq_bids_active_pending_per_bidder
    ON marketplace.bids (publishing_cycle_id, bidder_account_id)
    WHERE bid_status = 'Pending';

CREATE UNIQUE INDEX uq_bids_bidder_idempotency
    ON marketplace.bids (bidder_account_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

CREATE INDEX ix_bids_cycle_status_amount
    ON marketplace.bids (publishing_cycle_id, bid_status, offered_amount ASC, created_at_utc ASC);

CREATE INDEX ix_bids_bidder_history
    ON marketplace.bids (bidder_account_id, bid_status, created_at_utc DESC);

-- 2. Bid Revision History (Append-Only Audit Trail)
CREATE TABLE marketplace.bid_revision_history (
    revision_id                 uuid            NOT NULL DEFAULT gen_random_uuid(),
    bid_id                      uuid            NOT NULL,
    publishing_cycle_id         uuid            NOT NULL,
    revision_number             integer         NOT NULL,
    previous_version            integer         NOT NULL,
    new_version                 integer         NOT NULL,
    previous_amount             numeric(12,2)   NOT NULL,
    new_amount                  numeric(12,2)   NOT NULL,
    changed_fields              text[]          NOT NULL,
    previous_snapshot_json      jsonb           NOT NULL,
    new_snapshot_json           jsonb           NOT NULL,
    change_reason               text            NULL,
    revised_by_actor_user_id    uuid            NOT NULL,
    revised_at_utc              timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_bid_revision_history PRIMARY KEY (revision_id),
    CONSTRAINT fk_bid_rev_bid FOREIGN KEY (bid_id)
        REFERENCES marketplace.bids (bid_id) ON DELETE RESTRICT,
    CONSTRAINT uq_bid_rev_bid_number UNIQUE (bid_id, revision_number),

    CONSTRAINT chk_bid_rev_number CHECK (revision_number >= 1),
    CONSTRAINT chk_bid_rev_versions CHECK (previous_version >= 1 AND new_version = previous_version + 1),
    CONSTRAINT chk_bid_rev_amounts CHECK (previous_amount > 0 AND new_amount > 0),
    CONSTRAINT chk_bid_rev_changed_fields CHECK (cardinality(changed_fields) >= 1)
);

CREATE OR REPLACE FUNCTION marketplace.fn_prevent_bid_revision_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Table %.% is append-only; % operations are forbidden.',
        TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP;
END;
$$;

CREATE TRIGGER trg_bid_revision_history_append_only
    BEFORE UPDATE OR DELETE ON marketplace.bid_revision_history
    FOR EACH ROW
    EXECUTE FUNCTION marketplace.fn_prevent_bid_revision_mutation();

-- 1. Load Awards & Operational Commitment
CREATE TABLE marketplace.load_awards (
    award_id                                uuid            NOT NULL DEFAULT gen_random_uuid(),
    load_id                                 uuid            NOT NULL,
    publishing_cycle_id                     uuid            NOT NULL,
    award_source                            text            NOT NULL,
    winning_bid_id                          uuid            NULL,

    owner_account_id                        uuid            NOT NULL,
    awarded_by_actor_user_id                uuid            NOT NULL,
    winning_provider_account_id             uuid            NOT NULL,
    winning_provider_type                   text            NOT NULL,
    winning_vehicle_id                      uuid            NULL,

    award_status                            text            NOT NULL DEFAULT 'ActiveEscrowFunded',
    agreed_freight_amount                   numeric(12,2)   NOT NULL,
    load_currency                           char(3)         NOT NULL,
    settings_version_snapshot               integer         NOT NULL DEFAULT 1,
    owner_commission_rate_snapshot          numeric(5,4)    NOT NULL DEFAULT 0,
    owner_fee_amount                        numeric(12,2)   NOT NULL DEFAULT 0,
    total_owner_escrow_amount               numeric(12,2)   NOT NULL,
    provider_commission_rate_snapshot       numeric(5,4)    NOT NULL DEFAULT 0,
    estimated_provider_commission_amount    numeric(12,2)   NOT NULL DEFAULT 0,
    estimated_net_payout_amount             numeric(12,2)   NOT NULL,

    escrow_operation_id                     uuid            NOT NULL,
    escrow_funded_at_utc                    timestamptz     NOT NULL DEFAULT now(),

    operational_commitment_snapshot_json    jsonb           NOT NULL,
    awarded_at_utc                          timestamptz     NOT NULL DEFAULT now(),
    expired_or_cancelled_at_utc             timestamptz     NULL,
    cancelled_by_admin_user_id              uuid            NULL,
    cancellation_reason                     text            NULL,
    reversal_request_id                     uuid            NULL,
    completed_at_utc                        timestamptz     NULL,
    idempotency_key                         text            NULL,
    award_version                           integer         NOT NULL DEFAULT 1,
    created_at_utc                          timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                          timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_load_awards PRIMARY KEY (award_id),
    CONSTRAINT fk_load_awards_cycle FOREIGN KEY (publishing_cycle_id)
        REFERENCES marketplace.load_publishing_cycles (publishing_cycle_id) ON DELETE RESTRICT,
    CONSTRAINT fk_load_awards_winning_bid FOREIGN KEY (winning_bid_id)
        REFERENCES marketplace.bids (bid_id) ON DELETE RESTRICT,
    CONSTRAINT fk_load_awards_currency FOREIGN KEY (load_currency)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,

    CONSTRAINT chk_load_awards_source CHECK (award_source IN ('BidAcceptance', 'InstantBook')),
    CONSTRAINT chk_load_awards_bid_source_rule CHECK (
        (award_source = 'BidAcceptance' AND winning_bid_id IS NOT NULL)
        OR
        (award_source = 'InstantBook' AND winning_bid_id IS NULL)
    ),
    CONSTRAINT chk_load_awards_provider_type CHECK (winning_provider_type IN ('IndependentDriver', 'TransportPartner')),
    CONSTRAINT chk_load_awards_vehicle_rule CHECK (
        (winning_provider_type = 'IndependentDriver' AND winning_vehicle_id IS NOT NULL)
        OR
        (winning_provider_type = 'TransportPartner' AND winning_vehicle_id IS NULL)
    ),
    CONSTRAINT chk_load_awards_status CHECK (award_status IN (
        'ActiveEscrowFunded', 'CancelledByReversal', 'Completed'
    )),
    CONSTRAINT chk_load_awards_terminal_ts CHECK (
        (award_status <> 'Completed' OR completed_at_utc IS NOT NULL)
        AND
        (award_status <> 'CancelledByReversal' OR expired_or_cancelled_at_utc IS NOT NULL)
    ),
    CONSTRAINT chk_load_awards_amounts CHECK (
        agreed_freight_amount > 0
        AND settings_version_snapshot >= 1
        AND owner_commission_rate_snapshot BETWEEN 0 AND 1
        AND owner_fee_amount >= 0
        AND total_owner_escrow_amount = agreed_freight_amount + owner_fee_amount
        AND provider_commission_rate_snapshot BETWEEN 0 AND 1
        AND estimated_provider_commission_amount >= 0
        AND estimated_net_payout_amount > 0
        AND estimated_net_payout_amount = agreed_freight_amount - estimated_provider_commission_amount
    ),
    CONSTRAINT chk_load_awards_version CHECK (award_version >= 1)
);

CREATE UNIQUE INDEX uq_load_awards_active_per_load
    ON marketplace.load_awards (load_id)
    WHERE award_status = 'ActiveEscrowFunded';

CREATE UNIQUE INDEX uq_load_awards_active_per_cycle
    ON marketplace.load_awards (publishing_cycle_id)
    WHERE award_status = 'ActiveEscrowFunded';

CREATE UNIQUE INDEX uq_load_awards_winning_bid
    ON marketplace.load_awards (winning_bid_id)
    WHERE winning_bid_id IS NOT NULL;

CREATE UNIQUE INDEX uq_load_awards_idempotency
    ON marketplace.load_awards (awarded_by_actor_user_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

CREATE UNIQUE INDEX uq_load_awards_escrow_operation
    ON marketplace.load_awards (escrow_operation_id);

CREATE INDEX ix_load_awards_provider_active
    ON marketplace.load_awards (winning_provider_account_id, award_status, awarded_at_utc DESC);

-- 2. Post-Award Reversal Requests
CREATE TABLE marketplace.load_reversal_requests (
    reversal_request_id                     uuid            NOT NULL DEFAULT gen_random_uuid(),
    award_id                                uuid            NOT NULL,
    load_id                                 uuid            NOT NULL,
    requested_by_account_id                 uuid            NOT NULL,
    requested_by_actor_user_id              uuid            NOT NULL,
    requested_by_role                       text            NOT NULL,
    counterparty_account_id                 uuid            NOT NULL,
    award_status_at_request                 text            NOT NULL,

    reason_code                             text            NOT NULL,
    reason_details                          text            NOT NULL,
    request_status                          text            NOT NULL DEFAULT 'PendingCounterpartyResponse',

    response_window_minutes_snapshot        integer         NOT NULL,
    response_deadline_utc                   timestamptz     NOT NULL,
    settings_version_snapshot               integer         NOT NULL DEFAULT 1,
    suggested_compensation_rate_snapshot    numeric(5,4)    NOT NULL DEFAULT 0,
    is_within_free_reversal_window          boolean         NOT NULL DEFAULT false,
    counterparty_responded_at_utc           timestamptz     NULL,
    counterparty_responded_by_actor_user_id uuid            NULL,
    counterparty_response_notes             text            NULL,
    escalated_at_utc                        timestamptz     NULL,
    disputed_at_utc                         timestamptz     NULL,
    disputed_by_actor_user_id               uuid            NULL,
    dispute_reason                          text            NULL,

    triaged_by_admin_user_id                uuid            NULL,
    triaged_at_utc                          timestamptz     NULL,
    admin_triage_notes                      text            NULL,
    admin_reviewed_at_utc                   timestamptz     NULL,
    reviewed_by_super_admin_user_id         uuid            NULL,
    admin_decision_notes                    text            NULL,
    financial_decision_type                 text            NULL,
    compensation_amount                     numeric(12,2)   NULL,
    cancellation_fee_amount                 numeric(12,2)   NULL,
    decision_currency                       char(3)         NULL,
    post_reversal_load_outcome              text            NULL,
    escrow_disposition_operation_id         uuid            NULL,

    request_version                         integer         NOT NULL DEFAULT 1,
    created_at_utc                          timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                          timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_load_reversal_requests PRIMARY KEY (reversal_request_id),
    CONSTRAINT fk_lrr_award FOREIGN KEY (award_id)
        REFERENCES marketplace.load_awards (award_id) ON DELETE RESTRICT,
    CONSTRAINT fk_lrr_decision_currency FOREIGN KEY (decision_currency)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,

    CONSTRAINT chk_lrr_requester_role CHECK (requested_by_role IN ('LoadOwner', 'WinningProvider')),
    CONSTRAINT chk_lrr_award_status_at_req CHECK (award_status_at_request = 'ActiveEscrowFunded'),
    CONSTRAINT chk_lrr_reason_nonempty CHECK (btrim(reason_code) <> '' AND btrim(reason_details) <> ''),
    CONSTRAINT chk_lrr_status CHECK (request_status IN (
        'PendingCounterpartyResponse',
        'MutuallyAgreedPendingAdmin',
        'RejectedByCounterparty',
        'EscalatedToAdminOnTimeout',
        'DisputedToAdmin',
        'ApprovedCancelledBySuperAdmin',
        'RejectedBySuperAdmin'
    )),
    CONSTRAINT chk_lrr_response_window CHECK (
        response_window_minutes_snapshot > 0
        AND settings_version_snapshot >= 1
        AND suggested_compensation_rate_snapshot BETWEEN 0 AND 1
    ),
    CONSTRAINT chk_lrr_financial_decision CHECK (
        financial_decision_type IS NULL OR financial_decision_type IN (
            'NoFinancialImpact', 'FullRefundToOwner', 'PartialCompensationToProvider',
            'PenaltyAppliedToRequester', 'CommissionProtectionApplied'
        )
    ),
    CONSTRAINT chk_lrr_amounts CHECK (
        (compensation_amount IS NULL OR compensation_amount >= 0) AND
        (cancellation_fee_amount IS NULL OR cancellation_fee_amount >= 0) AND
        ((compensation_amount IS NULL AND cancellation_fee_amount IS NULL) OR decision_currency IS NOT NULL)
    ),
    CONSTRAINT chk_lrr_post_outcome CHECK (
        post_reversal_load_outcome IS NULL OR post_reversal_load_outcome IN (
            'CancelledPermanently', 'EligibleForRepublish'
        )
    ),
    CONSTRAINT chk_lrr_counterparty_response CHECK (
        request_status NOT IN ('MutuallyAgreedPendingAdmin', 'RejectedByCounterparty') OR (
            counterparty_responded_at_utc IS NOT NULL
            AND counterparty_responded_by_actor_user_id IS NOT NULL
        )
    ),
    CONSTRAINT chk_lrr_decision_required CHECK (
        (
            request_status NOT IN ('ApprovedCancelledBySuperAdmin', 'RejectedBySuperAdmin')
            AND reviewed_by_super_admin_user_id IS NULL
            AND admin_reviewed_at_utc IS NULL
        )
        OR
        (
            request_status = 'RejectedBySuperAdmin'
            AND reviewed_by_super_admin_user_id IS NOT NULL
            AND admin_reviewed_at_utc IS NOT NULL
            AND btrim(COALESCE(admin_decision_notes, '')) <> ''
        )
        OR
        (
            request_status = 'ApprovedCancelledBySuperAdmin'
            AND reviewed_by_super_admin_user_id IS NOT NULL
            AND admin_reviewed_at_utc IS NOT NULL
            AND btrim(COALESCE(admin_decision_notes, '')) <> ''
            AND financial_decision_type IS NOT NULL
            AND post_reversal_load_outcome IS NOT NULL
        )
    ),
    CONSTRAINT chk_lrr_compensation_positive CHECK (
        financial_decision_type NOT IN ('PartialCompensationToProvider', 'PenaltyAppliedToRequester', 'CommissionProtectionApplied')
        OR (COALESCE(compensation_amount, 0) > 0 OR COALESCE(cancellation_fee_amount, 0) > 0)
    ),
    CONSTRAINT chk_lrr_no_self_review CHECK (
        reviewed_by_super_admin_user_id IS NULL OR reviewed_by_super_admin_user_id <> requested_by_actor_user_id
    ),
    CONSTRAINT chk_lrr_version CHECK (request_version >= 1)
);

CREATE UNIQUE INDEX uq_lrr_active_per_award
    ON marketplace.load_reversal_requests (award_id)
    WHERE request_status IN (
        'PendingCounterpartyResponse',
        'MutuallyAgreedPendingAdmin',
        'EscalatedToAdminOnTimeout',
        'DisputedToAdmin'
    );

CREATE INDEX ix_lrr_response_deadline
    ON marketplace.load_reversal_requests (response_deadline_utc)
    WHERE request_status = 'PendingCounterpartyResponse';

CREATE INDEX ix_lrr_admin_review_queue
    ON marketplace.load_reversal_requests (request_status, updated_at_utc ASC)
    WHERE request_status IN ('MutuallyAgreedPendingAdmin', 'EscalatedToAdminOnTimeout', 'DisputedToAdmin');

-- 8. Unified Load Disputes & Award Validity Review (Admin Investigates, SuperAdmin Decides Financials)
CREATE SEQUENCE IF NOT EXISTS marketplace.seq_dispute_code
    AS BIGINT
    START WITH 1001
    INCREMENT BY 1;

CREATE TABLE marketplace.load_disputes (
    dispute_id                      uuid            NOT NULL DEFAULT gen_random_uuid(),
    dispute_code                    text            NOT NULL DEFAULT (
                                        'DSP-' || to_char(now() AT TIME ZONE 'UTC', 'YY') || '-' ||
                                        lpad(nextval('marketplace.seq_dispute_code')::text, 6, '0')
                                    ),
    load_id                         uuid            NOT NULL,
    award_id                        uuid            NOT NULL,
    escrow_operation_id             uuid            NOT NULL,
    dispute_category                text            NOT NULL,
    dispute_status                  text            NOT NULL DEFAULT 'OpenPendingAdminReview',

    raised_by_account_id            uuid            NOT NULL,
    raised_by_actor_user_id         uuid            NOT NULL,
    raised_by_role                  text            NOT NULL,
    against_account_id              uuid            NULL,
    claim_summary                   text            NOT NULL,
    evidence_snapshot_json          jsonb           NOT NULL DEFAULT '{}'::jsonb,

    investigated_by_admin_user_id   uuid            NULL,
    admin_investigation_notes       text            NULL,
    recommended_outcome             text            NULL,
    recommended_owner_amount        numeric(12,2)   NULL,
    recommended_provider_amount     numeric(12,2)   NULL,
    recommended_at_utc              timestamptz     NULL,

    resolved_by_super_admin_user_id uuid            NULL,
    final_outcome                   text            NULL,
    final_owner_refund_amount       numeric(12,2)   NULL,
    final_provider_release_amount   numeric(12,2)   NULL,
    resolution_currency             char(3)         NOT NULL,
    resolution_notes                text            NULL,
    resolved_at_utc                 timestamptz     NULL,
    escrow_disposition_operation_id uuid            NULL,

    concurrency_version             integer         NOT NULL DEFAULT 1,
    created_at_utc                  timestamptz     NOT NULL DEFAULT now(),
    updated_at_utc                  timestamptz     NOT NULL DEFAULT now(),

    CONSTRAINT pk_load_disputes PRIMARY KEY (dispute_id),
    CONSTRAINT fk_ld_award FOREIGN KEY (award_id)
        REFERENCES marketplace.load_awards (award_id) ON DELETE RESTRICT,
    CONSTRAINT fk_ld_currency FOREIGN KEY (resolution_currency)
        REFERENCES administration.currencies (currency_code) ON DELETE RESTRICT,
    CONSTRAINT uq_ld_dispute_code UNIQUE (dispute_code),

    CONSTRAINT chk_ld_category CHECK (dispute_category IN (
        'AwardValidity', 'ExecutionException', 'DeliveryProof', 'FinancialClaim'
    )),
    CONSTRAINT chk_ld_status CHECK (dispute_status IN (
        'OpenPendingAdminReview', 'UnderInvestigation', 'RecommendedForSuperAdmin',
        'ResolvedWithSettlement', 'RejectedClosed'
    )),
    CONSTRAINT chk_ld_raised_role CHECK (raised_by_role IN ('LoadOwner', 'WinningProvider', 'Admin', 'SuperAdmin')),
    CONSTRAINT chk_ld_nonempty CHECK (btrim(claim_summary) <> '' AND jsonb_typeof(evidence_snapshot_json) = 'object'),
    CONSTRAINT chk_ld_recommended_outcome CHECK (
        recommended_outcome IS NULL OR recommended_outcome IN (
            'NoFinancialImpact', 'FullRefundToOwner', 'FullReleaseToProvider', 'SplitSettlement'
        )
    ),
    CONSTRAINT chk_ld_final_outcome CHECK (
        final_outcome IS NULL OR final_outcome IN (
            'NoFinancialImpact', 'FullRefundToOwner', 'FullReleaseToProvider', 'SplitSettlement'
        )
    ),
    CONSTRAINT chk_ld_amounts CHECK (
        (recommended_owner_amount IS NULL OR recommended_owner_amount >= 0) AND
        (recommended_provider_amount IS NULL OR recommended_provider_amount >= 0) AND
        (final_owner_refund_amount IS NULL OR final_owner_refund_amount >= 0) AND
        (final_provider_release_amount IS NULL OR final_provider_release_amount >= 0)
    ),
    CONSTRAINT chk_ld_resolution_complete CHECK (
        (dispute_status NOT IN ('ResolvedWithSettlement', 'RejectedClosed') AND resolved_at_utc IS NULL AND resolved_by_super_admin_user_id IS NULL)
        OR
        (dispute_status IN ('ResolvedWithSettlement', 'RejectedClosed')
            AND resolved_at_utc IS NOT NULL
            AND resolved_by_super_admin_user_id IS NOT NULL
            AND final_outcome IS NOT NULL
            AND btrim(COALESCE(resolution_notes, '')) <> '')
    ),
    CONSTRAINT chk_ld_no_self_decision CHECK (
        resolved_by_super_admin_user_id IS NULL OR resolved_by_super_admin_user_id <> raised_by_actor_user_id
    ),
    CONSTRAINT chk_ld_version CHECK (concurrency_version >= 1)
);

CREATE UNIQUE INDEX uq_ld_active_per_award
    ON marketplace.load_disputes (award_id)
    WHERE dispute_status IN ('OpenPendingAdminReview', 'UnderInvestigation', 'RecommendedForSuperAdmin');

CREATE INDEX ix_ld_admin_queue
    ON marketplace.load_disputes (dispute_status, created_at_utc ASC);

COMMIT;
