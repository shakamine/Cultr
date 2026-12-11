ALTER TABLE observations RENAME TO old_observations;
ALTER TABLE events RENAME TO old_events;
ALTER TABLE culture_groups RENAME TO old_groups;
DROP INDEX events_by_group_time;
DROP INDEX active_culture_labels;
CREATE TABLE culture_groups (
  id TEXT PRIMARY KEY, episode_id TEXT NOT NULL REFERENCES episodes(id),
  label TEXT NOT NULL UNIQUE COLLATE NOCASE, vessel_id TEXT NOT NULL REFERENCES vessels(id),
  quantity INTEGER NOT NULL CHECK(quantity >= 0), medium TEXT, treatment TEXT, location TEXT,
  status TEXT NOT NULL CHECK(status IN ('active','ended')), revision INTEGER NOT NULL CHECK(revision > 0),
  CHECK((status='active' AND quantity>0) OR (status='ended' AND quantity=0))
) STRICT;
CREATE INDEX active_culture_labels ON culture_groups(status, label);
CREATE TABLE events (
  id TEXT PRIMARY KEY, group_id TEXT NOT NULL REFERENCES culture_groups(id),
  kind TEXT NOT NULL CHECK(kind IN ('register_group','observe','feed','passage','seed_more','split_group','identify','treat')),
  occurred_at TEXT NOT NULL, recorded_at TEXT NOT NULL, actor_id TEXT NOT NULL,
  channel TEXT NOT NULL CHECK(channel IN ('shiny','mcp')), client TEXT NOT NULL, performed_by TEXT,
  target_quantity INTEGER NOT NULL CHECK(target_quantity > 0 OR (target_quantity=0 AND kind='seed_more')), revision_before INTEGER NOT NULL,
  note TEXT, medium TEXT
) STRICT;
CREATE INDEX events_by_group_time ON events(group_id, occurred_at DESC);
CREATE TABLE observations (
  event_id TEXT PRIMARY KEY REFERENCES events(id), confluence_pct REAL NOT NULL CHECK(confluence_pct BETWEEN 0 AND 100),
  scope TEXT NOT NULL CHECK(scope IN ('individual','representative','group_estimate','pooled')),
  sampled_quantity INTEGER CHECK(sampled_quantity > 0), method TEXT NOT NULL,
  value_basis TEXT NOT NULL CHECK(value_basis IN ('estimate','measured'))
) STRICT;
INSERT INTO culture_groups SELECT * FROM old_groups;
INSERT INTO events SELECT * FROM old_events;
INSERT INTO observations SELECT * FROM old_observations;
DROP TABLE old_observations;
DROP TABLE old_events;
DROP TABLE old_groups;
CREATE TABLE event_details (
  event_id TEXT PRIMARY KEY REFERENCES events(id), detail_json TEXT NOT NULL
) STRICT;
CREATE TABLE group_relations (
  event_id TEXT NOT NULL REFERENCES events(id), parent_id TEXT NOT NULL REFERENCES culture_groups(id),
  child_id TEXT NOT NULL REFERENCES culture_groups(id), relation TEXT NOT NULL CHECK(relation IN ('passage','split','identify')),
  PRIMARY KEY(event_id,parent_id,child_id)
) STRICT;
CREATE INDEX child_relations ON group_relations(child_id,event_id);
CREATE INDEX parent_relations ON group_relations(parent_id,event_id);
CREATE TABLE suspensions (
  id TEXT PRIMARY KEY, event_id TEXT NOT NULL UNIQUE REFERENCES events(id), collected_at TEXT NOT NULL,
  parents INTEGER NOT NULL CHECK(parents>0), reference_ml REAL CHECK(reference_ml>0),
  reference_live REAL CHECK(reference_live>=0), available_fraction REAL NOT NULL CHECK(available_fraction BETWEEN 0 AND 1),
  revision INTEGER NOT NULL, measurement_json TEXT NOT NULL, template_json TEXT NOT NULL
) STRICT;
CREATE TABLE suspension_sources (
  suspension_id TEXT NOT NULL REFERENCES suspensions(id), group_id TEXT NOT NULL REFERENCES culture_groups(id),
  harvested INTEGER NOT NULL CHECK(harvested>0), unit_id TEXT REFERENCES identified_units(id),
  PRIMARY KEY(suspension_id,group_id)
) STRICT;
CREATE TABLE allocations (
  suspension_id TEXT NOT NULL REFERENCES suspensions(id), child_id TEXT PRIMARY KEY REFERENCES culture_groups(id),
  event_id TEXT NOT NULL REFERENCES events(id), quantity INTEGER NOT NULL, mode TEXT NOT NULL, dose REAL NOT NULL,
  fraction_per_unit REAL NOT NULL, ml_per_unit REAL, live_per_unit REAL, live_per_cm2 REAL
) STRICT;
CREATE TABLE identified_units (
  id TEXT PRIMARY KEY, group_id TEXT UNIQUE NOT NULL REFERENCES culture_groups(id), unit_label TEXT UNIQUE NOT NULL COLLATE NOCASE, identified_at TEXT NOT NULL
) STRICT;
CREATE TABLE draft_versions (
  draft_id TEXT NOT NULL REFERENCES operation_drafts(id) ON DELETE CASCADE, group_id TEXT NOT NULL REFERENCES culture_groups(id),
  revision INTEGER NOT NULL, PRIMARY KEY(draft_id,group_id)
) STRICT;
