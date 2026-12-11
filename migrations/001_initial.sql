CREATE TABLE cell_lines (
  id TEXT PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE, clone TEXT COLLATE NOCASE,
  source TEXT, note TEXT, created_at TEXT NOT NULL
) STRICT;
CREATE UNIQUE INDEX cell_line_identity ON cell_lines(name, COALESCE(clone, '') COLLATE NOCASE);
CREATE TABLE vessels (
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE,
  unit TEXT NOT NULL CHECK(unit IN ('dish','well','flask')),
  area_cm2 REAL CHECK(area_cm2 > 0), area_source TEXT, created_at TEXT NOT NULL
) STRICT;
CREATE TABLE episodes (
  id TEXT PRIMARY KEY, cell_line_id TEXT NOT NULL REFERENCES cell_lines(id),
  started_at TEXT, started_on TEXT, start_precision TEXT NOT NULL,
  passage INTEGER CHECK(passage >= 0), passage_source TEXT,
  CHECK((start_precision = 'unknown' AND started_at IS NULL AND started_on IS NULL)
     OR (start_precision = 'date' AND started_on IS NOT NULL AND started_at IS NULL)
     OR (start_precision = 'second' AND started_at IS NOT NULL AND started_on IS NULL))
) STRICT;
CREATE TABLE culture_groups (
  id TEXT PRIMARY KEY, episode_id TEXT NOT NULL REFERENCES episodes(id),
  label TEXT NOT NULL UNIQUE COLLATE NOCASE, vessel_id TEXT NOT NULL REFERENCES vessels(id),
  quantity INTEGER NOT NULL CHECK(quantity > 0), medium TEXT, treatment TEXT, location TEXT,
  status TEXT NOT NULL CHECK(status IN ('active','ended')), revision INTEGER NOT NULL CHECK(revision > 0)
) STRICT;
CREATE INDEX active_culture_labels ON culture_groups(status, label);
CREATE TABLE events (
  id TEXT PRIMARY KEY, group_id TEXT NOT NULL REFERENCES culture_groups(id),
  kind TEXT NOT NULL CHECK(kind IN ('register_group','observe','feed')),
  occurred_at TEXT NOT NULL, recorded_at TEXT NOT NULL, actor_id TEXT NOT NULL,
  channel TEXT NOT NULL CHECK(channel IN ('shiny','mcp')), client TEXT NOT NULL, performed_by TEXT,
  target_quantity INTEGER NOT NULL CHECK(target_quantity > 0), revision_before INTEGER NOT NULL,
  note TEXT, medium TEXT
) STRICT;
CREATE INDEX events_by_group_time ON events(group_id, occurred_at DESC);
CREATE TABLE observations (
  event_id TEXT PRIMARY KEY REFERENCES events(id), confluence_pct REAL NOT NULL CHECK(confluence_pct BETWEEN 0 AND 100),
  scope TEXT NOT NULL CHECK(scope IN ('individual','representative','group_estimate','pooled')),
  sampled_quantity INTEGER CHECK(sampled_quantity > 0), method TEXT NOT NULL,
  value_basis TEXT NOT NULL CHECK(value_basis IN ('estimate','measured'))
) STRICT;
CREATE TABLE operation_drafts (
  id TEXT PRIMARY KEY, operation_json TEXT NOT NULL, expected_revision INTEGER NOT NULL,
  payload_hash TEXT NOT NULL, created_at TEXT NOT NULL, expires_at TEXT NOT NULL
) STRICT;
CREATE INDEX expiring_drafts ON operation_drafts(expires_at);
CREATE TABLE operation_results (
  request_id TEXT PRIMARY KEY, draft_id TEXT NOT NULL UNIQUE REFERENCES operation_drafts(id),
  result_json TEXT NOT NULL, committed_at TEXT NOT NULL, channel TEXT NOT NULL,
  client TEXT NOT NULL, actor_id TEXT NOT NULL
) STRICT;
CREATE TABLE change_state (
  singleton INTEGER PRIMARY KEY CHECK(singleton = 1), version INTEGER NOT NULL CHECK(version >= 0)
) STRICT;
INSERT INTO change_state VALUES (1, 0);
