-- Corrections may diverge within one episode. A row with NULL passage is
-- an explicit unknown, distinct from the absence of a correction.
CREATE TABLE group_passages (
  group_id TEXT PRIMARY KEY REFERENCES culture_groups(id),
  passage INTEGER CHECK(passage>=0),
  passage_source TEXT
) STRICT;
CREATE VIEW group_episodes AS
  SELECT g.id AS group_id, e.id, e.cell_line_id, e.started_at, e.started_on, e.start_precision,
    CASE WHEN p.group_id IS NULL THEN e.passage ELSE p.passage END AS passage,
    CASE WHEN p.group_id IS NULL THEN e.passage_source ELSE p.passage_source END AS passage_source
  FROM culture_groups g JOIN episodes e ON e.id=g.episode_id
  LEFT JOIN group_passages p ON p.group_id=g.id;
CREATE TRIGGER inherit_group_passage AFTER INSERT ON group_relations
  WHEN NEW.relation IN ('split','identify') BEGIN
    INSERT INTO group_passages SELECT NEW.child_id,passage,
      CASE WHEN passage IS NOT NULL THEN 'Inherited from corrected ancestor' END
      FROM group_passages WHERE group_id=NEW.parent_id; END;
