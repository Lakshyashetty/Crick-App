-- One scorer and one phone per match.
ALTER TABLE scorer_leases ADD COLUMN IF NOT EXISTS device_id TEXT;
