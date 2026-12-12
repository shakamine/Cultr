-- Preserve sample, observation and audit identities when details are unknown.
CREATE TABLE new_harvest_samples (
  id TEXT PRIMARY KEY, event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  label TEXT UNIQUE COLLATE NOCASE, material TEXT NOT NULL CHECK(material IN ('cells','supernatant')),
  source_quantity INTEGER NOT NULL CHECK(source_quantity>0), volume_ml REAL CHECK(volume_ml>0)
) STRICT;
INSERT INTO new_harvest_samples SELECT * FROM harvest_samples;
DROP TABLE harvest_samples;
ALTER TABLE new_harvest_samples RENAME TO harvest_samples;

DROP VIEW effective_events;
DROP VIEW effective_observations;
CREATE TABLE new_observations (
  event_id TEXT PRIMARY KEY REFERENCES events(id), confluence_pct REAL NOT NULL CHECK(confluence_pct BETWEEN 0 AND 100),
  scope TEXT NOT NULL CHECK(scope IN ('individual','representative','group_estimate','pooled')),
  sampled_quantity INTEGER CHECK(sampled_quantity > 0), method TEXT,
  value_basis TEXT NOT NULL CHECK(value_basis IN ('estimate','measured'))
) STRICT;
INSERT INTO new_observations SELECT * FROM observations;
DROP TABLE observations;
ALTER TABLE new_observations RENAME TO observations;

CREATE TABLE new_event_corrections (
  seq INTEGER PRIMARY KEY, correction_event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  target_event_id TEXT NOT NULL REFERENCES events(id), field TEXT NOT NULL,
  before_json TEXT NOT NULL, after_json TEXT NOT NULL, reason TEXT
) STRICT;
INSERT INTO new_event_corrections SELECT * FROM event_corrections;
DROP TABLE event_corrections;
ALTER TABLE new_event_corrections RENAME TO event_corrections;
CREATE INDEX corrections_by_target ON event_corrections(target_event_id,field,seq DESC);
CREATE VIEW effective_events AS SELECT e.*, e.rowid AS event_order,
  CASE WHEN c.seq IS NULL THEN e.note ELSE json_extract(c.after_json, '$') END AS effective_note
  FROM events e LEFT JOIN event_corrections c ON c.seq=(
    SELECT max(n.seq) FROM event_corrections n WHERE n.target_event_id=e.id AND n.field='note');
CREATE VIEW effective_observations AS SELECT o.*, COALESCE((
  SELECT json_extract(c.after_json, '$') FROM event_corrections c
  WHERE c.target_event_id=o.event_id AND c.field='confluence_pct' ORDER BY c.seq DESC LIMIT 1), o.confluence_pct) AS effective_pct FROM observations o;

DROP TRIGGER snapshot_dependencies;
CREATE TABLE new_reference_edits (
  seq INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('edit_cell_line','edit_vessel')),
  reference_id TEXT NOT NULL, before_json TEXT NOT NULL, after_json TEXT NOT NULL,
  reason TEXT, recorded_at TEXT NOT NULL, channel TEXT NOT NULL, client TEXT NOT NULL
) STRICT;
INSERT INTO new_reference_edits SELECT * FROM reference_edits;
DROP TABLE reference_edits;
ALTER TABLE new_reference_edits RENAME TO reference_edits;
CREATE INDEX reference_history ON reference_edits(reference_id,seq DESC);
CREATE TRIGGER snapshot_dependencies AFTER INSERT ON operation_drafts BEGIN
  INSERT INTO draft_dependencies VALUES (NEW.id, (SELECT version FROM change_state WHERE singleton=1),
    (SELECT COALESCE(max(seq),0) FROM reference_edits)); END;
