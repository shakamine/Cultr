CREATE TABLE new_culture_groups (
  id TEXT PRIMARY KEY, episode_id TEXT NOT NULL REFERENCES episodes(id),
  label TEXT NOT NULL COLLATE NOCASE, vessel_id TEXT NOT NULL REFERENCES vessels(id),
  quantity INTEGER NOT NULL CHECK(quantity >= 0), medium TEXT, treatment TEXT, location TEXT,
  status TEXT NOT NULL CHECK(status IN ('active','ended')), revision INTEGER NOT NULL CHECK(revision > 0),
  CHECK((status='active' AND quantity>0) OR (status='ended' AND quantity=0))
) STRICT;
INSERT INTO new_culture_groups SELECT * FROM culture_groups;
DROP TABLE culture_groups;
ALTER TABLE new_culture_groups RENAME TO culture_groups;
CREATE INDEX active_culture_labels ON culture_groups(status, label);
CREATE UNIQUE INDEX unique_active_label ON culture_groups(label) WHERE status='active';
CREATE TABLE new_suspensions (
  id TEXT PRIMARY KEY, event_id TEXT NOT NULL UNIQUE REFERENCES events(id), collected_at TEXT NOT NULL,
  parents INTEGER NOT NULL CHECK(parents>0), reference_ml REAL CHECK(reference_ml>0),
  reference_live REAL CHECK(reference_live>=0), available_fraction REAL CHECK(available_fraction BETWEEN 0 AND 1),
  revision INTEGER NOT NULL, measurement_json TEXT NOT NULL, template_json TEXT NOT NULL
) STRICT;
INSERT INTO new_suspensions SELECT * FROM suspensions;
DROP TABLE suspensions;
ALTER TABLE new_suspensions RENAME TO suspensions;
CREATE TABLE new_allocations (
  suspension_id TEXT NOT NULL REFERENCES suspensions(id), child_id TEXT PRIMARY KEY REFERENCES culture_groups(id),
  event_id TEXT NOT NULL REFERENCES events(id), quantity INTEGER NOT NULL, mode TEXT NOT NULL, dose REAL NOT NULL,
  fraction_per_unit REAL, ml_per_unit REAL, live_per_unit REAL, live_per_cm2 REAL
) STRICT;
INSERT INTO new_allocations SELECT * FROM allocations;
DROP TABLE allocations;
ALTER TABLE new_allocations RENAME TO allocations;
CREATE INDEX allocations_by_suspension ON allocations(suspension_id);
