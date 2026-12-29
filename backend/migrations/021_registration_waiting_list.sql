-- Every squad player must have their own ActiScore account before a team can go
-- to the organiser. Teams that are not ready wait in the waiting list.
-- Additive only: registrations that already exist keep players_required = FALSE
-- and behave exactly as before.

ALTER TABLE tournaments ADD COLUMN IF NOT EXISTS registration_closes_at BIGINT;

ALTER TABLE tournament_registrations
  ADD COLUMN IF NOT EXISTS players_required BOOLEAN NOT NULL DEFAULT FALSE;
-- players   = waiting for squad players to register
-- full      = squad is ready, tournament has no free slot
-- organiser = the organiser moved the team to the waiting list
-- deadline  = entry closed because players were missing on the last date
ALTER TABLE tournament_registrations
  ADD COLUMN IF NOT EXISTS wait_reason TEXT NOT NULL DEFAULT '';
ALTER TABLE tournament_registrations ADD COLUMN IF NOT EXISTS completed_at BIGINT;

CREATE INDEX IF NOT EXISTS idx_registrations_wait_reason
  ON tournament_registrations (wait_reason, tournament_id, completed_at)
  WHERE wait_reason <> '';

ALTER TABLE team_invitations
  ADD COLUMN IF NOT EXISTS player_id TEXT REFERENCES players(id) ON DELETE CASCADE;
ALTER TABLE team_invitations
  ADD COLUMN IF NOT EXISTS registration_id TEXT
  REFERENCES tournament_registrations(id) ON DELETE CASCADE;
CREATE INDEX IF NOT EXISTS idx_team_invitations_player
  ON team_invitations (registration_id, player_id) WHERE player_id IS NOT NULL;

-- One squad player belongs to one account at a time.
CREATE UNIQUE INDEX IF NOT EXISTS uq_team_active_player_link
  ON team_memberships (player_id) WHERE state = 'active' AND player_id IS NOT NULL;

ALTER TABLE notifications ADD COLUMN IF NOT EXISTS title TEXT NOT NULL DEFAULT '';
ALTER TABLE notifications ADD COLUMN IF NOT EXISTS message TEXT NOT NULL DEFAULT '';
