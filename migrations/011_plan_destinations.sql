CREATE TABLE plan_destinations (
  item_id TEXT NOT NULL REFERENCES plan_items(id),
  position INTEGER NOT NULL CHECK(position BETWEEN 1 AND 50),
  planned_id TEXT NOT NULL REFERENCES planned_groups(id),
  PRIMARY KEY(item_id, position),
  UNIQUE(item_id, planned_id)
) STRICT;

CREATE INDEX plan_destination_group ON plan_destinations(planned_id);
