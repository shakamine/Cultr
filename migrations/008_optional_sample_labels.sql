CREATE TABLE new_harvest_samples (
  id TEXT PRIMARY KEY, event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  label TEXT UNIQUE COLLATE NOCASE, material TEXT NOT NULL CHECK(material IN ('cells','supernatant')),
  source_quantity INTEGER NOT NULL CHECK(source_quantity>0), volume_ml REAL CHECK(volume_ml>0),
  CHECK(material!='supernatant' OR volume_ml IS NOT NULL)
) STRICT;
INSERT INTO new_harvest_samples SELECT * FROM harvest_samples;
DROP TABLE harvest_samples;
ALTER TABLE new_harvest_samples RENAME TO harvest_samples;
