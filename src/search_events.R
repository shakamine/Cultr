# Search direct participants, without counting shared transfers once per edge.
# A thaw starts a new culture and does not count as work on its stock's sources.
search_transfers_sql <- "participants AS (
    SELECT event_id,parent_id AS gid,0 AS seeded FROM group_relations WHERE relation='passage'
    UNION
    SELECT event_id,child_id,relation='passage' FROM group_relations WHERE relation!='thaw'
  )"

search_event_kinds <- setdiff(names(operation_schemas),
  c("register_cell_line","register_vessel",reference_edits,"correct","void"))

search_event_rows <- function(db,a) {
  if (!is.null(a$kind) && !tolower(a$kind) %in% search_event_kinds)
    invalid("kind",paste0('Unsupported event kind. Use "observe" for observations. Valid kinds are ',
                          paste(search_event_kinds,collapse=", "),"."))
  # A recorded pair shares a commit receipt, even if one time was later
  # corrected. A void removes the event but retains that receipt.
  rows <- query(db,paste0("WITH ",search_transfers_sql,", paired AS MATERIALIZED (
      SELECT json_extract(r.result_json,'$.event_id') AS action_id,
             observed.id,observed.group_id,observed.occurred_at
      FROM operation_results r JOIN events observed
        ON observed.id=json_extract(r.result_json,'$.observation_event_id') AND observed.kind='observe'
    ), linked AS (
      SELECT p.event_id,
        group_concat(g.id,', ' ORDER BY g.rowid) AS linked_group_ids,
        group_concat(g.label,', ' ORDER BY g.rowid) AS linked_labels,
        group_concat(CASE WHEN p.seeded THEN g.label END,', ' ORDER BY g.rowid) AS destination_labels,
        group_concat(CASE WHEN p.seeded THEN g.label||' = '||g.medium END,', ' ORDER BY g.rowid) AS medium,
        group_concat(CASE WHEN p.seeded THEN g.label||' = '||g.treatment END,', ' ORDER BY g.rowid) AS treatment
      FROM participants p JOIN events e ON e.id=p.event_id
      JOIN culture_groups g ON g.id=p.gid WHERE p.gid!=e.group_id GROUP BY p.event_id
    )
    SELECT e.id,e.group_id,g.label,l.name AS cell_line,l.clone,",record_kind_sql," AS kind,
      e.occurred_at,e.recorded_at,e.performed_by,e.effective_note AS note,
      CASE WHEN e.kind='observe' THEN coalesce(ep.started_at,ep.started_on) END AS episode_start,
      CASE WHEN f.freeze_event_id=e.id THEN f.confluence_pct ELSE o.effective_pct END AS confluence_pct,
      CASE WHEN e.kind IN ('register_group','thaw') THEN g.culture_mode
           WHEN o.live_cells_ml IS NOT NULL THEN 'suspension'
           WHEN o.confluence_pct IS NOT NULL THEN 'adherent' END AS culture_mode,
      o.effective_live_cells_ml AS live_cells_ml,o.total_live_cells,
      CASE WHEN e.kind='observe'
           THEN CAST(json_extract(d.detail_json,'$.operation.viability_pct') AS REAL) END AS viability_pct,
      CASE WHEN e.kind IN ('register_group','thaw') THEN g.volume_per_vessel_ml
           ELSE o.effective_volume_ml END AS volume_per_vessel_ml,
      CASE WHEN e.kind IN ('register_group','thaw') THEN g.medium
           WHEN e.kind='passage' THEN x.medium ELSE e.medium END AS medium,
      CASE WHEN e.kind='feed' THEN coalesce(json_extract(d.detail_json,'$.operation.washed'),0) END AS washed,
      CASE WHEN e.kind IN ('register_group','thaw') THEN g.treatment
           WHEN e.kind='passage' THEN x.treatment
           WHEN e.kind='treat' THEN json_extract(d.detail_json,'$.operation.treatment') END AS treatment,
      json_extract(d.detail_json,'$.operation.treatment_ids') AS treatment_ids,
      CASE WHEN json_extract(d.detail_json,'$.operation.kind')='treat'
           THEN coalesce(json_extract(d.detail_json,'$.operation.ongoing'),0) END AS ongoing,
      e.target_quantity,v.unit AS quantity_unit,f.id AS stock_id,f.label AS stock_label,
      CASE WHEN e.kind='passage' THEN v.name END AS source_vessel,
      CASE WHEN e.kind='passage' THEN json_array_length(d.detail_json,'$.changes.sources')>1 END AS pooled,
      CASE WHEN e.kind='passage' THEN json_extract(d.detail_json,'$.changes.parents') END AS vessels_harvested,
      CASE WHEN e.kind='passage' THEN CAST(json_extract(d.detail_json,'$.changes.measurement.counts.live_cells') AS REAL) END AS source_live_cells,
      x.destination_labels,
      pair.id AS observation_event_id,pair.occurred_at AS observation_lab_time,
      json_extract(d.detail_json,'$.operation.external_source') AS external_source,
      s.id AS sample_id,s.label AS sample_label,x.linked_group_ids,x.linked_labels,
      json_extract(d.detail_json,'$.changes.rename.previous') AS previous_label,
      json_extract(d.detail_json,'$.changes.rename.replacement') AS replacement_label,
      coalesce(json_extract(d.detail_json,'$.changes.sources[0].remaining'),
               json_extract(d.detail_json,'$.changes.remaining')) AS remaining,
      ",archive_original_sql," AS original_label
    FROM effective_events e JOIN ordered_events ordered ON ordered.id=e.id
    JOIN culture_groups g ON g.id=e.group_id JOIN episodes ep ON ep.id=g.episode_id
    JOIN cell_lines l ON l.id=ep.cell_line_id JOIN vessels v ON v.id=g.vessel_id
    LEFT JOIN effective_observations o ON o.event_id=e.id LEFT JOIN event_details d ON d.event_id=e.id
    LEFT JOIN paired pair ON e.kind IN ('feed','treat') AND pair.action_id=e.id AND pair.group_id=e.group_id
    LEFT JOIN frozen_stocks f ON f.id=json_extract(d.detail_json,'$.stock_id')
    LEFT JOIN harvest_samples s ON s.event_id=e.id LEFT JOIN linked x ON x.event_id=e.id
    WHERE e.kind!='correct' AND (?1 IS NULL OR e.group_id=?1 OR
      e.id IN (SELECT event_id FROM participants WHERE gid=?1))
    ORDER BY ordered.sort_at DESC,e.event_order DESC"),a$group_id)
  # As in History, a renamed treatment changes the name shown at its end.
  for (i in which(rows$kind=="end_treatment")) {
    starts <- treatment_starts(db,decode(rows$treatment_ids[i]))
    rows$treatment[i] <- paste(starts$treatment,collapse=", ")
  }
  rows$treatment_ids <- NULL
  rows$washed <- as.logical(rows$washed)
  rows$ongoing <- as.logical(rows$ongoing)
  # target_quantity belongs to the owner. Never report it as a pooled total.
  rows$pooled <- as.logical(rows$pooled)
  rows$vessels_before <- ifelse(!rows$pooled,rows$target_quantity,NA_integer_)
  rows$lab_time <- local_time(rows$occurred_at,display_zone())
  rows$observation_lab_time <- local_time(rows$observation_lab_time,display_zone())
  rows$day <- substr(rows$lab_time,1,10)
  rows$culture_day <- as.integer(as.Date(rows$day)-as.Date(local_day(rows$episode_start)))
  rows$episode_start <- NULL
  rows
}

# Audit dates describe the edit or void. Review supplies the full structured
# changes for transfers and measurements. Keep only scalar values in search.
search_correction_rows <- function(db,a) {
  rows <- query(db,paste0("WITH ",search_transfers_sql,"
    SELECT edit.id,edit.group_id,g.label,l.name AS cell_line,",record_kind_sql," AS kind,
      edit.recorded_at,edit.performed_by AS editor,c.target_event_id,c.field,
      CASE WHEN json_type(c.before_json) NOT IN ('array','object')
           THEN CAST(json_extract(c.before_json,'$') AS TEXT) END AS previous,
      CASE WHEN json_type(c.after_json) NOT IN ('array','object')
           THEN CAST(json_extract(c.after_json,'$') AS TEXT) END AS replacement,c.reason
    FROM event_corrections c JOIN events edit ON edit.id=c.correction_event_id
    JOIN events e ON e.id=c.target_event_id JOIN culture_groups g ON g.id=edit.group_id
    JOIN episodes ep ON ep.id=g.episode_id JOIN cell_lines l ON l.id=ep.cell_line_id
    WHERE ?1 IS NULL OR edit.group_id=?1 OR edit.id IN (SELECT event_id FROM correction_groups WHERE group_id=?1)
      OR (c.field NOT IN ('passage','group_label') AND
        c.target_event_id IN (SELECT event_id FROM participants WHERE gid=?1))
    ORDER BY edit.recorded_at DESC,c.seq DESC"),a$group_id)
  rows$day <- local_day(rows$recorded_at)
  rows
}

search_void_rows <- function(db,a) {
  # Registration and thaw can withdraw the group itself. Keep the archived
  # label and never use it to locate a replacement with the same name.
  rows <- query(db,"SELECT v.id,v.group_id,json_extract(v.record_json,'$.owner_label') AS label,
      coalesce(json_extract(v.record_json,'$.cell_line'),l.name) AS cell_line,
      json_extract(v.record_json,'$.kind') AS kind,json_extract(v.record_json,'$.occurred_at') AS occurred_at,
      v.voided_at,v.editor,v.reason,json_extract(v.record_json,'$.note') AS note,
      json_extract(v.record_json,'$.performed_by') AS performed_by,
      CAST(json_extract(v.record_json,'$.live_cells_ml') AS REAL) AS live_cells_ml,
      CAST(json_extract(v.record_json,'$.viability_pct') AS REAL) AS viability_pct,
      CAST(json_extract(v.record_json,'$.volume_per_vessel_ml') AS REAL) AS volume_per_vessel_ml,
      CAST(json_extract(v.record_json,'$.total_live_cells') AS REAL) AS total_live_cells,
      json_extract(v.record_json,'$.details.changes.rename.previous') AS previous_label,
      json_extract(v.record_json,'$.details.changes.rename.replacement') AS replacement_label,
      coalesce(json_extract(v.record_json,'$.details.changes.sources[0].remaining'),
               json_extract(v.record_json,'$.details.changes.remaining')) AS remaining,
      coalesce(json_extract(v.record_json,'$.confluence_pct'),
               json_extract(v.record_json,'$.details.operation.confluence_pct'),
               json_extract(v.record_json,'$.details.operation.freeze.confluence_pct')) AS confluence_pct,
      (SELECT group_concat(json_extract(value,'$.label'),', ' ORDER BY key)
       FROM json_each(v.record_json,'$.details.children')) AS linked_labels,
      coalesce(json_extract(v.record_json,'$.details.changes.stock_label'),
               json_extract(v.record_json,'$.details.operation.freeze.label')) AS stock_label,
      CASE WHEN json_extract(v.record_json,'$.kind') IN ('harvest_cells','harvest_supernatant')
           THEN json_extract(v.record_json,'$.details.operation.label') END AS sample_label,
      json_extract(v.record_json,'$.details.operation.external_source') AS external_source,
      coalesce(json_extract(v.record_json,'$.medium'),
               json_extract(v.record_json,'$.details.operation.medium')) AS medium,
      coalesce(json_extract(v.record_json,'$.initial_treatment'),
               json_extract(v.record_json,'$.details.operation.treatment'),
               json_extract(v.record_json,'$.details.changes.treatment')) AS treatment
    FROM voided_records v LEFT JOIN culture_groups g ON g.id=v.group_id
    LEFT JOIN episodes ep ON ep.id=g.episode_id
    LEFT JOIN cell_lines l ON l.id=coalesce(ep.cell_line_id,json_extract(v.record_json,'$.details.changes.cell_line_id'))
    WHERE ?1 IS NULL OR ?1 IN (SELECT value FROM json_each(v.affected_json)) OR
      ?1 IN (SELECT json_extract(value,'$.group_id') FROM json_each(v.record_json,'$.details.children'))
    ORDER BY v.voided_at DESC,v.rowid DESC",a$group_id)
  rows$day <- local_day(rows$voided_at)
  rows
}
