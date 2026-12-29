-- One viewer video (YouTube link) per match, next to the streams an admin adds.
ALTER TABLE live_streams DROP CONSTRAINT IF EXISTS live_streams_status_check;
ALTER TABLE live_streams ADD CONSTRAINT live_streams_status_check
  CHECK (status IN ('offline', 'scheduled', 'live', 'ended'));
ALTER TABLE live_streams ADD COLUMN IF NOT EXISTS is_match_stream BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE live_streams ADD COLUMN IF NOT EXISTS version INTEGER NOT NULL DEFAULT 1;
CREATE UNIQUE INDEX IF NOT EXISTS uq_live_streams_match
  ON live_streams (match_id) WHERE is_match_stream;
