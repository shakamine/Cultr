CREATE TABLE reference_edits (
  seq INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('edit_cell_line','edit_vessel')),
  reference_id TEXT NOT NULL, before_json TEXT NOT NULL, after_json TEXT NOT NULL,
  reason TEXT NOT NULL, recorded_at TEXT NOT NULL, channel TEXT NOT NULL, client TEXT NOT NULL
) STRICT;
CREATE INDEX reference_history ON reference_edits(reference_id,seq DESC);
CREATE TABLE draft_dependencies (
  draft_id TEXT PRIMARY KEY REFERENCES operation_drafts(id) ON DELETE CASCADE,
  data_version INTEGER NOT NULL, reference_version INTEGER NOT NULL
) STRICT;
CREATE TRIGGER snapshot_dependencies AFTER INSERT ON operation_drafts BEGIN
  INSERT INTO draft_dependencies VALUES (NEW.id, (SELECT version FROM change_state WHERE singleton=1),
    (SELECT COALESCE(max(seq),0) FROM reference_edits)); END;
CREATE TABLE correction_groups (
  event_id TEXT NOT NULL REFERENCES events(id), group_id TEXT NOT NULL REFERENCES culture_groups(id),
  PRIMARY KEY(event_id,group_id)
) STRICT;
CREATE INDEX corrections_by_group ON correction_groups(group_id,event_id);
