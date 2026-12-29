-- Winner bonus for league matches: off for every existing tournament and match.
ALTER TABLE tournament_rules ADD COLUMN IF NOT EXISTS bonus_enabled BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE tournament_rules ADD COLUMN IF NOT EXISTS bonus_points INTEGER NOT NULL DEFAULT 1
  CHECK (bonus_points BETWEEN 0 AND 10);
ALTER TABLE fixtures ADD COLUMN IF NOT EXISTS bonus_eligible BOOLEAN NOT NULL DEFAULT FALSE;
