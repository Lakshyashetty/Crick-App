-- Shared list of cricket grounds. Grows when players add their own ground and
-- can be filled per city from OpenStreetMap (src/importGrounds.js).
CREATE TABLE IF NOT EXISTS grounds (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  name_key TEXT NOT NULL,
  city TEXT NOT NULL,
  city_key TEXT NOT NULL,
  pitch TEXT NOT NULL DEFAULT '',
  source TEXT NOT NULL DEFAULT 'user' CHECK (source IN ('user', 'osm')),
  lat DOUBLE PRECISION,
  lng DOUBLE PRECISION,
  hidden BOOLEAN NOT NULL DEFAULT FALSE,
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL,
  UNIQUE (city_key, name_key)
);

CREATE INDEX IF NOT EXISTS idx_matches_venue_lower ON matches (lower(venue));
