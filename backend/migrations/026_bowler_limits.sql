-- Start a match settings that the scorer's phone enforces: the most overs one
-- bowler may bowl in an innings, and the Power Play overs. NULL for matches
-- made before these were saved (no limit, no Power Play shown).
ALTER TABLE matches ADD COLUMN IF NOT EXISTS overs_per_bowler INTEGER;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS power_play INTEGER;
