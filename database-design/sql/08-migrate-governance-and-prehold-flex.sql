-- ============================================================================
-- Migration 08: Align Governance Audience Seed (CONF-01), Pre-Hold Flexibility,
-- and camelCase SystemSettings v1 Audit Snapshot
-- ============================================================================

BEGIN;

-- 1. Relax chk_lpc_instant_book_pre_hold so FixedPriceInstantBook pre-hold is governed
--    dynamically by administration.system_settings.require_pre_hold_on_instant_book_publish
ALTER TABLE marketplace.load_publishing_cycles
    DROP CONSTRAINT IF EXISTS chk_lpc_instant_book_pre_hold;

ALTER TABLE marketplace.load_publishing_cycles
    ADD CONSTRAINT chk_lpc_instant_book_pre_hold CHECK (
        pricing_mode <> 'OpenBidding' OR pre_hold_operation_id IS NULL
    );

-- 2. CONF-01 / Conflict-A closed: IndividualShipper has all 3 Audience options enabled (AllProviders default)
UPDATE administration.publishing_audience_policies
SET allowed_for_individual_shipper = true,
    updated_at_utc = now()
WHERE audience_code IN ('IndependentDriversOnly', 'TransportPartnersOnly')
  AND allowed_for_individual_shipper = false;

-- 3. Set baseline require_pre_hold_on_instant_book_publish = false until Finance pre-hold is activated
UPDATE administration.system_settings
SET require_pre_hold_on_instant_book_publish = false
WHERE settings_version = 1
  AND created_by_role = 'SystemSeed'
  AND require_pre_hold_on_instant_book_publish = true;

COMMIT;
