CREATE TABLE counter_presets (
  name TEXT PRIMARY KEY COLLATE NOCASE,
  consumed_ul REAL CHECK(consumed_ul >= 0),
  uncorrected_dilution REAL NOT NULL CHECK(uncorrected_dilution >= 1),
  instrument TEXT
) STRICT;
CREATE TABLE new_frozen_stocks (
  id TEXT PRIMARY KEY, freeze_event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  label TEXT UNIQUE COLLATE NOCASE, storage_location TEXT,
  initial_vials INTEGER NOT NULL CHECK(initial_vials>0), remaining_vials INTEGER NOT NULL CHECK(remaining_vials BETWEEN 0 AND initial_vials),
  identified INTEGER NOT NULL CHECK(identified IN (0,1) AND (identified=0 OR initial_vials=1)),
  revision INTEGER NOT NULL CHECK(revision>0),
  cells_per_vial REAL CHECK(cells_per_vial > 0),
  wells_per_vial REAL CHECK(wells_per_vial > 0),
  confluence_pct REAL CHECK(confluence_pct BETWEEN 0 AND 100),
  CHECK((wells_per_vial IS NULL) = (confluence_pct IS NULL)),
  CHECK(cells_per_vial IS NULL OR wells_per_vial IS NULL)
) STRICT;
INSERT INTO new_frozen_stocks (id,freeze_event_id,label,storage_location,initial_vials,remaining_vials,identified,revision)
  SELECT * FROM frozen_stocks;
DROP TABLE frozen_stocks;
ALTER TABLE new_frozen_stocks RENAME TO frozen_stocks;
DROP VIEW effective_events;
DROP VIEW effective_observations;
CREATE TABLE new_event_corrections (
  seq INTEGER PRIMARY KEY, correction_event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  target_event_id TEXT NOT NULL REFERENCES events(id), field TEXT NOT NULL,
  before_json TEXT NOT NULL, after_json TEXT NOT NULL, reason TEXT NOT NULL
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
