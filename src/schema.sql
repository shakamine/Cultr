CREATE TABLE change_state (
  singleton INTEGER PRIMARY KEY CHECK(singleton = 1), version INTEGER NOT NULL CHECK(version >= 0)
) STRICT;
INSERT INTO change_state VALUES (1,0);
CREATE TABLE cell_lines (
  id TEXT PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE, clone TEXT COLLATE NOCASE,
  source TEXT, note TEXT, created_at TEXT NOT NULL
) STRICT;
CREATE TABLE vessels (
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE,
  unit TEXT NOT NULL CHECK(unit IN ('dish','plate','flask')),
  area_cm2 REAL CHECK(area_cm2 > 0), area_source TEXT, created_at TEXT NOT NULL
) STRICT;
CREATE TABLE reference_edits (
  seq INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('edit_cell_line','edit_vessel')),
  reference_id TEXT NOT NULL, before_json TEXT NOT NULL, after_json TEXT NOT NULL,
  reason TEXT, recorded_at TEXT NOT NULL, channel TEXT NOT NULL, client TEXT NOT NULL
) STRICT;
CREATE TABLE counter_presets (
  name TEXT PRIMARY KEY COLLATE NOCASE,
  consumed_ul REAL CHECK(consumed_ul >= 0),
  uncorrected_dilution REAL NOT NULL CHECK(uncorrected_dilution >= 1),
  instrument TEXT
) STRICT;

CREATE TABLE episodes (
  id TEXT PRIMARY KEY, cell_line_id TEXT NOT NULL REFERENCES cell_lines(id),
  started_at TEXT, started_on TEXT, start_precision TEXT NOT NULL,
  passage INTEGER CHECK(passage >= 0), passage_source TEXT,
  CHECK((start_precision = 'unknown' AND started_at IS NULL AND started_on IS NULL)
     OR (start_precision = 'date' AND started_on IS NOT NULL AND started_at IS NULL)
     OR (start_precision = 'second' AND started_at IS NOT NULL AND started_on IS NULL))
) STRICT;
CREATE TABLE culture_groups (
  id TEXT PRIMARY KEY, episode_id TEXT NOT NULL REFERENCES episodes(id),
  label TEXT NOT NULL COLLATE NOCASE, vessel_id TEXT NOT NULL REFERENCES vessels(id),
  quantity INTEGER NOT NULL CHECK(quantity >= 0), medium TEXT, treatment TEXT, location TEXT,
  status TEXT NOT NULL CHECK(status IN ('active','ended')), revision INTEGER NOT NULL CHECK(revision > 0),
  culture_mode TEXT NOT NULL DEFAULT 'adherent' CHECK(culture_mode IN ('adherent','suspension')),
  volume_per_vessel_ml REAL CHECK(volume_per_vessel_ml IS NULL OR (volume_per_vessel_ml > 0 AND culture_mode='suspension')),
  CHECK((status='active' AND quantity>0) OR (status='ended' AND quantity=0))
) STRICT;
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

CREATE TABLE events (
  id TEXT PRIMARY KEY, group_id TEXT NOT NULL REFERENCES culture_groups(id),
  kind TEXT NOT NULL CHECK(kind IN ('register_group','observe','feed','passage','split_group','treat','freeze','thaw','harvest_cells','harvest_supernatant','end','correct','note')),
  occurred_at TEXT NOT NULL, recorded_at TEXT NOT NULL, actor_id TEXT NOT NULL,
  channel TEXT NOT NULL CHECK(channel IN ('shiny','mcp')), client TEXT NOT NULL, performed_by TEXT,
  target_quantity INTEGER NOT NULL CHECK(target_quantity>0 OR (target_quantity=0 AND kind='correct')),
  revision_before INTEGER NOT NULL, note TEXT, medium TEXT,
  CHECK(kind!='note' OR (note IS NOT NULL AND length(trim(note))>0))
) STRICT;
CREATE TABLE event_details (
  event_id TEXT PRIMARY KEY REFERENCES events(id), detail_json TEXT NOT NULL
) STRICT;
CREATE TABLE event_day_order (
  event_id TEXT PRIMARY KEY REFERENCES events(id) ON DELETE CASCADE,
  sort_at TEXT NOT NULL
) STRICT;
CREATE VIEW ordered_events AS
  SELECT e.rowid AS rowid,e.*,
    substr(coalesce(d.sort_at,e.occurred_at),1,16) || ':00Z' AS sort_at
  FROM events e LEFT JOIN event_day_order d ON d.event_id=e.id;
CREATE TABLE group_relations (
  event_id TEXT NOT NULL REFERENCES events(id), parent_id TEXT NOT NULL REFERENCES culture_groups(id),
  child_id TEXT NOT NULL REFERENCES culture_groups(id), relation TEXT NOT NULL CHECK(relation IN ('passage','split','thaw')),
  PRIMARY KEY(event_id,parent_id,child_id)
) STRICT;
CREATE TABLE observations (
  event_id TEXT PRIMARY KEY REFERENCES events(id), confluence_pct REAL CHECK(confluence_pct BETWEEN 0 AND 100),
  scope TEXT NOT NULL CHECK(scope IN ('representative','group_estimate')),
  sampled_quantity INTEGER CHECK(sampled_quantity > 0),
  value_basis TEXT NOT NULL CHECK(value_basis IN ('estimate','measured')),
  live_cells_ml REAL CHECK(live_cells_ml>=0),
  volume_per_vessel_ml REAL CHECK(volume_per_vessel_ml IS NULL OR (volume_per_vessel_ml>0 AND live_cells_ml IS NOT NULL)),
  CHECK((confluence_pct IS NULL) != (live_cells_ml IS NULL))
) STRICT;

CREATE TABLE event_corrections (
  seq INTEGER PRIMARY KEY, correction_event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  target_event_id TEXT NOT NULL REFERENCES events(id), field TEXT NOT NULL,
  before_json TEXT NOT NULL, after_json TEXT NOT NULL, reason TEXT
) STRICT;
CREATE TABLE edit_batches (
  correction_event_id TEXT PRIMARY KEY REFERENCES events(id) ON DELETE CASCADE,
  batch_id TEXT NOT NULL
) STRICT;
CREATE TABLE correction_groups (
  event_id TEXT NOT NULL REFERENCES events(id), group_id TEXT NOT NULL REFERENCES culture_groups(id),
  PRIMARY KEY(event_id,group_id)
) STRICT;
CREATE VIEW effective_events AS SELECT e.*, e.rowid AS event_order,
  CASE WHEN c.seq IS NULL THEN e.note ELSE json_extract(c.after_json, '$') END AS effective_note
  FROM events e LEFT JOIN event_corrections c ON c.seq=(
    SELECT max(n.seq) FROM event_corrections n WHERE n.target_event_id=e.id AND n.field='note');
CREATE VIEW effective_observations AS
  WITH readings AS (
    SELECT o.*,
      coalesce((SELECT CAST(json_extract(c.after_json,'$') AS REAL) FROM event_corrections c
        WHERE c.target_event_id=o.event_id AND c.field='confluence_pct' ORDER BY c.seq DESC LIMIT 1),o.confluence_pct) AS effective_pct,
      coalesce((SELECT CAST(json_extract(c.after_json,'$') AS REAL) FROM event_corrections c
        WHERE c.target_event_id=o.event_id AND c.field='live_cells_ml' ORDER BY c.seq DESC LIMIT 1),o.live_cells_ml) AS effective_live_cells_ml,
      CASE WHEN v.seq IS NULL THEN o.volume_per_vessel_ml ELSE CAST(json_extract(v.after_json,'$') AS REAL) END AS effective_volume_ml
    FROM observations o LEFT JOIN event_corrections v ON v.seq=(
      SELECT max(c.seq) FROM event_corrections c WHERE c.target_event_id=o.event_id AND c.field='volume_per_vessel_ml')
  )
  SELECT r.*,r.effective_live_cells_ml*r.effective_volume_ml*e.target_quantity AS total_live_cells
  FROM readings r JOIN events e ON e.id=r.event_id;
CREATE TABLE voided_records (
  id TEXT PRIMARY KEY,
  group_id TEXT NOT NULL,
  record_json TEXT NOT NULL CHECK(json_valid(record_json)),
  changes_json TEXT NOT NULL CHECK(json_valid(changes_json)),
  voided_at TEXT NOT NULL,
  editor TEXT,
  reason TEXT,
  position INTEGER NOT NULL,
  sort_at TEXT NOT NULL,
  affected_json TEXT NOT NULL CHECK(json_valid(affected_json))
) STRICT;

CREATE TABLE suspensions (
  id TEXT PRIMARY KEY, event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  parents INTEGER NOT NULL CHECK(parents>0), template_json TEXT NOT NULL CHECK(json_valid(template_json))
) STRICT;
CREATE TABLE suspension_sources (
  suspension_id TEXT NOT NULL REFERENCES suspensions(id), group_id TEXT NOT NULL REFERENCES culture_groups(id),
  harvested INTEGER NOT NULL CHECK(harvested>0),
  PRIMARY KEY(suspension_id,group_id)
) STRICT;
CREATE TABLE allocations (
  suspension_id TEXT NOT NULL REFERENCES suspensions(id), child_id TEXT PRIMARY KEY REFERENCES culture_groups(id),
  event_id TEXT NOT NULL REFERENCES events(id), quantity INTEGER NOT NULL CHECK(quantity>0),
  mode TEXT NOT NULL CHECK(mode IN ('ratio','live_cells')), dose REAL CHECK(dose > 0),
  fraction_per_unit REAL, ml_per_unit REAL, live_per_unit REAL, live_per_cm2 REAL
) STRICT;
CREATE TABLE frozen_stocks (
  id TEXT PRIMARY KEY, freeze_event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  label TEXT UNIQUE COLLATE NOCASE, storage_location TEXT,
  initial_vials INTEGER NOT NULL CHECK(initial_vials>0), remaining_vials INTEGER NOT NULL CHECK(remaining_vials BETWEEN 0 AND initial_vials),
  revision INTEGER NOT NULL CHECK(revision>0),
  cells_per_vial REAL CHECK(cells_per_vial > 0),
  wells_per_vial REAL CHECK(wells_per_vial > 0),
  confluence_pct REAL CHECK(confluence_pct BETWEEN 0 AND 100),
  culture_mode TEXT NOT NULL DEFAULT 'adherent' CHECK(culture_mode IN ('adherent','suspension')),
  CHECK((wells_per_vial IS NULL) = (confluence_pct IS NULL)),
  CHECK(cells_per_vial IS NULL OR wells_per_vial IS NULL)
) STRICT;
CREATE TABLE thaw_draws (
  event_id TEXT PRIMARY KEY REFERENCES events(id), stock_id TEXT NOT NULL REFERENCES frozen_stocks(id),
  used_vials INTEGER NOT NULL CHECK(used_vials>0),
  vials_before INTEGER NOT NULL CHECK(vials_before>=used_vials), child_id TEXT NOT NULL UNIQUE REFERENCES culture_groups(id)
) STRICT;
CREATE TABLE harvest_samples (
  id TEXT PRIMARY KEY, event_id TEXT NOT NULL UNIQUE REFERENCES events(id),
  label TEXT COLLATE NOCASE, material TEXT NOT NULL CHECK(material IN ('cells','supernatant')),
  source_quantity INTEGER NOT NULL CHECK(source_quantity>0), volume_ml REAL CHECK(volume_ml>0)
) STRICT;

CREATE TABLE plans (
  id TEXT PRIMARY KEY,
  name TEXT,
  created_at TEXT NOT NULL
) STRICT;
CREATE TABLE planned_groups (
  id TEXT PRIMARY KEY,
  label TEXT NOT NULL
) STRICT;
CREATE TABLE plan_items (
  id TEXT PRIMARY KEY,
  plan_id TEXT NOT NULL REFERENCES plans(id),
  kind TEXT NOT NULL CHECK(kind IN ('register_group','observe','feed','passage','split_group','treat',
    'freeze','thaw','harvest_cells','harvest_supernatant','end','task')),
  title TEXT,
  notes TEXT,
  day TEXT,
  time TEXT,
  group_id TEXT REFERENCES culture_groups(id),
  planned_id TEXT REFERENCES planned_groups(id),
  status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','completed','canceled')),
  needs_review INTEGER NOT NULL DEFAULT 0 CHECK(needs_review IN (0,1)),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(revision > 0),
  event_id TEXT UNIQUE REFERENCES events(id),
  completed_at TEXT, amounts_json TEXT
  CHECK (amounts_json IS NULL OR (json_valid(amounts_json) AND json_type(amounts_json) = 'object')),
  CHECK (group_id IS NULL OR planned_id IS NULL),
  CHECK (time IS NULL OR day IS NOT NULL),
  CHECK (kind <> 'task' OR (title IS NOT NULL AND event_id IS NULL)),
  CHECK ((status = 'completed') = (completed_at IS NOT NULL)),
  CHECK (kind = 'task' OR (status = 'completed') = (event_id IS NOT NULL))
) STRICT;
CREATE TABLE plan_destinations (
  item_id TEXT NOT NULL REFERENCES plan_items(id),
  position INTEGER NOT NULL CHECK(position BETWEEN 1 AND 50),
  planned_id TEXT NOT NULL REFERENCES planned_groups(id),
  PRIMARY KEY(item_id, position),
  UNIQUE(item_id, planned_id)
) STRICT;
CREATE TABLE plan_history (
  seq INTEGER PRIMARY KEY,
  item_id TEXT NOT NULL REFERENCES plan_items(id),
  revision INTEGER NOT NULL,
  action TEXT NOT NULL,
  reason TEXT,
  recorded_at TEXT NOT NULL,
  source_id TEXT REFERENCES plan_items(id),
  before_json TEXT,
  after_json TEXT NOT NULL,
  UNIQUE(item_id,revision)
) STRICT;

CREATE TABLE operation_drafts (
  id TEXT PRIMARY KEY, operation_json TEXT NOT NULL, expected_revision INTEGER NOT NULL,
  payload_hash TEXT NOT NULL, created_at TEXT NOT NULL, expires_at TEXT NOT NULL
) STRICT;
CREATE TABLE operation_results (
  request_id TEXT PRIMARY KEY, draft_id TEXT NOT NULL UNIQUE REFERENCES operation_drafts(id),
  result_json TEXT NOT NULL, committed_at TEXT NOT NULL, channel TEXT NOT NULL,
  client TEXT NOT NULL, actor_id TEXT NOT NULL
) STRICT;
CREATE TABLE draft_versions (
  draft_id TEXT NOT NULL REFERENCES operation_drafts(id) ON DELETE CASCADE, group_id TEXT NOT NULL REFERENCES culture_groups(id),
  revision INTEGER NOT NULL, PRIMARY KEY(draft_id,group_id)
) STRICT;
CREATE TABLE draft_dependencies (
  draft_id TEXT PRIMARY KEY REFERENCES operation_drafts(id) ON DELETE CASCADE,
  data_version INTEGER NOT NULL, reference_version INTEGER NOT NULL
) STRICT;

CREATE INDEX active_culture_labels ON culture_groups(status, label);
CREATE INDEX allocations_by_suspension ON allocations(suspension_id);
CREATE UNIQUE INDEX cell_line_identity ON cell_lines(name, COALESCE(clone, '') COLLATE NOCASE);
CREATE INDEX child_relations ON group_relations(child_id,event_id);
CREATE INDEX corrections_by_group ON correction_groups(group_id,event_id);
CREATE INDEX corrections_by_target ON event_corrections(target_event_id,field,seq DESC);
CREATE INDEX edit_batch_members ON edit_batches(batch_id);
CREATE INDEX events_by_group_time ON events(group_id,occurred_at DESC);
CREATE INDEX expiring_drafts ON operation_drafts(expires_at);
CREATE INDEX parent_relations ON group_relations(parent_id,event_id);
CREATE INDEX plan_by_date ON plan_items(day,time);
CREATE INDEX plan_by_group ON plan_items(group_id,status,kind);
CREATE INDEX plan_by_parent ON plan_items(plan_id);
CREATE INDEX plan_by_placeholder ON plan_items(planned_id,status);
CREATE INDEX plan_destination_group ON plan_destinations(planned_id);
CREATE INDEX reference_history ON reference_edits(reference_id,seq DESC);
CREATE INDEX thaws_by_stock ON thaw_draws(stock_id);
CREATE UNIQUE INDEX unique_active_label ON culture_groups(label) WHERE status='active';
CREATE INDEX voided_by_group ON voided_records(group_id,sort_at);
CREATE INDEX voided_by_position ON voided_records(position);
CREATE TRIGGER inherit_group_passage AFTER INSERT ON group_relations
  WHEN NEW.relation = 'split' BEGIN
    INSERT INTO group_passages SELECT NEW.child_id,passage,
      CASE WHEN passage IS NOT NULL THEN 'Inherited from corrected ancestor' END
      FROM group_passages WHERE group_id=NEW.parent_id; END;
CREATE TRIGGER preserve_archived_order AFTER INSERT ON events
  WHEN NEW.rowid <= (SELECT max(position) FROM voided_records) BEGIN
    UPDATE events SET rowid=(SELECT max(position)+1 FROM voided_records) WHERE id=NEW.id; END;
CREATE TRIGGER snapshot_dependencies AFTER INSERT ON operation_drafts BEGIN
  INSERT INTO draft_dependencies VALUES (NEW.id, (SELECT version FROM change_state WHERE singleton=1),
    (SELECT COALESCE(max(seq),0) FROM reference_edits)); END;
