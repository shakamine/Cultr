CREATE TABLE plans (
  id TEXT PRIMARY KEY,
  name TEXT,
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE planned_groups (
  id TEXT PRIMARY KEY,
  label TEXT NOT NULL
) STRICT;

CREATE TABLE plan_items (
  id TEXT PRIMARY KEY,
  plan_id TEXT NOT NULL REFERENCES plans(id),
  kind TEXT NOT NULL,
  title TEXT,
  notes TEXT,
  day TEXT,
  time TEXT,
  group_id TEXT REFERENCES culture_groups(id),
  planned_id TEXT REFERENCES planned_groups(id),
  status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','completed','canceled')),
  needs_review INTEGER NOT NULL DEFAULT 0 CHECK(needs_review IN (0,1)),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(revision > 0),
  event_id TEXT UNIQUE REFERENCES events(id),
  completed_at TEXT,
  CHECK (group_id IS NULL OR planned_id IS NULL),
  CHECK (time IS NULL OR day IS NOT NULL),
  CHECK (kind <> 'task' OR (title IS NOT NULL AND event_id IS NULL)),
  CHECK ((status = 'completed') = (completed_at IS NOT NULL)),
  CHECK (kind = 'task' OR (status = 'completed') = (event_id IS NOT NULL))
) STRICT;
CREATE INDEX plan_by_date ON plan_items(day,time);
CREATE INDEX plan_by_group ON plan_items(group_id,status,kind);
CREATE INDEX plan_by_placeholder ON plan_items(planned_id,status);
CREATE INDEX plan_by_parent ON plan_items(plan_id);

CREATE TABLE plan_history (
  seq INTEGER PRIMARY KEY,
  item_id TEXT NOT NULL REFERENCES plan_items(id),
  revision INTEGER NOT NULL,
  action TEXT NOT NULL,
  reason TEXT,
  recorded_at TEXT NOT NULL,
  source_id TEXT REFERENCES plan_items(id),
  before_json TEXT,
  after_json TEXT NOT NULL,
  UNIQUE(item_id,revision)
) STRICT;
