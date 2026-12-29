-- ActiScore V2 Phase 12: collaborative tournament management.
-- Additive only: tournament roles/members, granular permissions, secure
-- invitations, announcements + approval trail, squad lock and approved-team
-- roster helpers. No existing tables/columns are dropped or rewritten.

-- --------------------------------------------------------------- squad lock
ALTER TABLE tournaments ADD COLUMN IF NOT EXISTS squad_lock_at BIGINT;

-- --------------------------------------------------------- tournament_members
CREATE TABLE IF NOT EXISTS tournament_members (
  id TEXT PRIMARY KEY,
  tournament_id TEXT NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
  user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
  role TEXT NOT NULL DEFAULT 'viewer'
    CHECK (role IN ('owner', 'co_organizer', 'scorer', 'captain', 'manager', 'player', 'viewer')),
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('invited', 'active', 'suspended', 'removed')),
  team_id TEXT REFERENCES teams(id) ON DELETE SET NULL,
  invited_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_tournament_active_member
  ON tournament_members (tournament_id, user_id)
  WHERE status = 'active' AND user_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_tournament_members_tournament
  ON tournament_members (tournament_id, status);
CREATE INDEX IF NOT EXISTS idx_tournament_members_user
  ON tournament_members (user_id, status);

-- Owner exists as an explicit active member for every tournament that already
-- has an owner. New tournaments insert the owner membership at creation time.
INSERT INTO tournament_members
  (id, tournament_id, user_id, role, status, invited_by, created_at, updated_at)
SELECT 'tmem_owner_' || substr(md5(t.id || ':' || COALESCE(t.owner_user_id, t.created_by)), 1, 24),
       t.id,
       COALESCE(t.owner_user_id, t.created_by),
       'owner',
       'active',
       NULL,
       (extract(epoch FROM now()) * 1000)::bigint,
       (extract(epoch FROM now()) * 1000)::bigint
  FROM tournaments t
 WHERE COALESCE(t.owner_user_id, t.created_by) IS NOT NULL
ON CONFLICT DO NOTHING;

-- ----------------------------------------------------- tournament_permissions
-- Granular grants for co-organizers (and any role that needs an explicit
-- capability). Absence of a row = not granted.
CREATE TABLE IF NOT EXISTS tournament_permissions (
  id TEXT PRIMARY KEY,
  tournament_member_id TEXT NOT NULL REFERENCES tournament_members(id) ON DELETE CASCADE,
  permission_key TEXT NOT NULL,
  granted BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at BIGINT NOT NULL,
  UNIQUE (tournament_member_id, permission_key)
);
CREATE INDEX IF NOT EXISTS idx_tournament_permissions_member
  ON tournament_permissions (tournament_member_id);

-- ---------------------------------------------------- tournament_invitations
-- Only the SHA-256 hash of the token is stored. The raw token is returned once
-- at creation and never exposed again.
CREATE TABLE IF NOT EXISTS tournament_invitations (
  id TEXT PRIMARY KEY,
  tournament_id TEXT NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
  invited_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  phone_e164 TEXT,
  role TEXT NOT NULL
    CHECK (role IN ('co_organizer', 'scorer', 'captain', 'manager', 'player', 'viewer')),
  team_id TEXT REFERENCES teams(id) ON DELETE SET NULL,
  permissions JSONB NOT NULL DEFAULT '[]'::jsonb,
  token_hash TEXT NOT NULL UNIQUE,
  invited_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  expires_at BIGINT NOT NULL,
  accepted_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  accepted_at BIGINT,
  revoked_at BIGINT,
  created_at BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_tournament_invitations_tournament
  ON tournament_invitations (tournament_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_tournament_invitations_expiry
  ON tournament_invitations (expires_at);

-- --------------------------------------------------- tournament_announcements
CREATE TABLE IF NOT EXISTS tournament_announcements (
  id TEXT PRIMARY KEY,
  tournament_id TEXT NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'general'
    CHECK (category IN ('general', 'match_update', 'schedule_change', 'registration',
                        'ground_venue_update', 'important_notice', 'result_winner')),
  status TEXT NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'pending_approval', 'approved', 'published', 'rejected', 'archived')),
  pinned BOOLEAN NOT NULL DEFAULT FALSE,
  image_url TEXT NOT NULL DEFAULT '',
  attachment_url TEXT NOT NULL DEFAULT '',
  scheduled_at BIGINT,
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  approved_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  published_at BIGINT,
  rejection_reason TEXT NOT NULL DEFAULT '',
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_tournament_announcements_list
  ON tournament_announcements (tournament_id, status, pinned DESC, published_at DESC);
CREATE INDEX IF NOT EXISTS idx_tournament_announcements_creator
  ON tournament_announcements (created_by, created_at DESC);

-- ------------------------------------------------------ announcement_approvals
CREATE TABLE IF NOT EXISTS announcement_approvals (
  id TEXT PRIMARY KEY,
  announcement_id TEXT NOT NULL REFERENCES tournament_announcements(id) ON DELETE CASCADE,
  reviewer_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  decision TEXT NOT NULL CHECK (decision IN ('approve', 'reject')),
  rejection_reason TEXT NOT NULL DEFAULT '',
  reviewed_at BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_announcement_approvals_announcement
  ON announcement_approvals (announcement_id, reviewed_at DESC);
