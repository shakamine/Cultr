ALTER TABLE plan_items ADD COLUMN amounts_json TEXT
  CHECK (amounts_json IS NULL OR (json_valid(amounts_json) AND json_type(amounts_json) = 'object'));
