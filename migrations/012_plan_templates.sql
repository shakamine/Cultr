CREATE TABLE plan_templates (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  snapshot_json TEXT NOT NULL CHECK(json_valid(snapshot_json)),
  created_at TEXT NOT NULL,
  archived_at TEXT,
  version INTEGER NOT NULL UNIQUE
) STRICT;

CREATE UNIQUE INDEX active_template_name ON plan_templates(name COLLATE NOCASE)
  WHERE archived_at IS NULL;
