CREATE TABLE new_events (
  id TEXT PRIMARY KEY, group_id TEXT NOT NULL REFERENCES culture_groups(id),
  kind TEXT NOT NULL CHECK(kind IN ('register_group','observe','feed','passage','seed_more','split_group','identify','treat','freeze','thaw','harvest_cells','harvest_supernatant','end','correct')),
  occurred_at TEXT NOT NULL, recorded_at TEXT NOT NULL, actor_id TEXT NOT NULL,
  channel TEXT NOT NULL CHECK(channel IN ('shiny','mcp')), client TEXT NOT NULL, performed_by TEXT,
  target_quantity INTEGER NOT NULL CHECK(target_quantity>0 OR (target_quantity=0 AND kind IN ('seed_more','correct'))),
  revision_before INTEGER NOT NULL, note TEXT, medium TEXT
) STRICT;
INSERT INTO new_events SELECT * FROM events ORDER BY rowid;
DROP TABLE events;
ALTER TABLE new_events RENAME TO events;
CREATE INDEX events_by_group_time ON events(group_id, occurred_at DESC);
CREATE TABLE new_relations (
  event_id TEXT NOT NULL REFERENCES events(id), parent_id TEXT NOT NULL REFERENCES culture_groups(id),
  child_id TEXT NOT NULL REFERENCES culture_groups(id), relation TEXT NOT NULL CHECK(relation IN ('passage','split','identify','thaw')),
  PRIMARY KEY(event_id,parent_id,child_id)
) STRICT;
INSERT INTO new_relations SELECT * FROM group_relations;
DROP TABLE group_relations;
ALTER TABLE new_relations RENAME TO group_relations;
CREATE INDEX child_relations ON group_relations(child_id,event_id);
CREATE INDEX parent_relations ON group_relations(parent_id,event_id);
CREATE TABLE frozen_stocks (
  id TEXT PRIMARY KEY, freeze_event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  label TEXT NOT NULL UNIQUE COLLATE NOCASE, storage_location TEXT NOT NULL,
  initial_vials INTEGER NOT NULL CHECK(initial_vials>0), remaining_vials INTEGER NOT NULL CHECK(remaining_vials BETWEEN 0 AND initial_vials),
  identified INTEGER NOT NULL CHECK(identified IN (0,1) AND (identified=0 OR initial_vials=1)),
  revision INTEGER NOT NULL CHECK(revision>0)
) STRICT;
CREATE TABLE thaw_draws (
  event_id TEXT PRIMARY KEY REFERENCES events(id), stock_id TEXT NOT NULL REFERENCES frozen_stocks(id),
  used_vials INTEGER NOT NULL CHECK(used_vials>0),
  vials_before INTEGER NOT NULL CHECK(vials_before>=used_vials), child_id TEXT NOT NULL UNIQUE REFERENCES culture_groups(id)
) STRICT;
CREATE INDEX thaws_by_stock ON thaw_draws(stock_id);
CREATE TABLE harvest_samples (
  id TEXT PRIMARY KEY, event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  label TEXT NOT NULL UNIQUE COLLATE NOCASE, material TEXT NOT NULL CHECK(material IN ('cells','supernatant')),
  source_quantity INTEGER NOT NULL CHECK(source_quantity>0), volume_ml REAL CHECK(volume_ml>0),
  CHECK(material!='supernatant' OR volume_ml IS NOT NULL)
) STRICT;
CREATE TABLE event_corrections (
  seq INTEGER PRIMARY KEY, correction_event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  target_event_id TEXT NOT NULL REFERENCES events(id), field TEXT NOT NULL CHECK(field IN ('note','confluence_pct')),
  before_json TEXT NOT NULL, after_json TEXT NOT NULL, reason TEXT NOT NULL
) STRICT;
CREATE INDEX corrections_by_target ON event_corrections(target_event_id,field,seq DESC);
CREATE VIEW effective_events AS SELECT e.*, e.rowid AS event_order, COALESCE((
  SELECT json_extract(c.after_json, '$') FROM event_corrections c
  WHERE c.target_event_id=e.id AND c.field='note' ORDER BY c.seq DESC LIMIT 1), e.note) AS effective_note FROM events e;
CREATE VIEW effective_observations AS SELECT o.*, COALESCE((
  SELECT json_extract(c.after_json, '$') FROM event_corrections c
  WHERE c.target_event_id=o.event_id AND c.field='confluence_pct' ORDER BY c.seq DESC LIMIT 1), o.confluence_pct) AS effective_pct FROM observations o;
