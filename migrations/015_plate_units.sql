-- A legacy count of occupied wells cannot be converted to a plate count.
-- Keep those references for existing groups, including their original areas.
CREATE TABLE new_vessels (
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE,
  unit TEXT NOT NULL CHECK(unit IN ('dish','plate','flask','well')),
  area_cm2 REAL CHECK(area_cm2 > 0), area_source TEXT, created_at TEXT NOT NULL
) STRICT;
INSERT INTO new_vessels SELECT * FROM vessels;
DROP TABLE vessels;
ALTER TABLE new_vessels RENAME TO vessels;
CREATE TRIGGER reject_new_well BEFORE INSERT ON vessels WHEN NEW.unit='well'
BEGIN SELECT RAISE(ABORT,'Well is a legacy unit'); END;
CREATE TRIGGER reject_well_change BEFORE UPDATE OF unit ON vessels WHEN NEW.unit='well' AND OLD.unit!='well'
BEGIN SELECT RAISE(ABORT,'Well is a legacy unit'); END;
