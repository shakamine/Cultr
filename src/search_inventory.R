# Keep the scheduled day independent of a linked record's performed time.
# Only a real assignment can match a group ID, even if a proposed label is reused.
search_plan_rows <- function(db,group_id) {
  rows <- query(db,paste0("WITH items AS (",plan_select,")
    SELECT i.id,i.group_label AS label,i.day,i.time,i.kind,i.status,
      i.plan_id,i.plan_name,i.title,i.notes AS note,i.amounts_json AS amounts,i.planned_id,
      i.destination_json AS planned_outputs,i.group_id,i.group_label,
      p.cell_line_id,l.name AS cell_line,l.clone,i.needs_review,i.completed_at,i.event_id,i.performed_at,
      coalesce(json_extract(i.amounts_json,'$.treatment'),
        (SELECT group_concat(json_extract(value,'$.treatment'),', ' ORDER BY key)
         FROM json_each(i.amounts_json,'$.outputs'))) AS treatment,
      (SELECT group_concat(coalesce(nullif(json_extract(value,'$.label'),''),
                'Destination ' || (key+1)),', ' ORDER BY key)
       FROM json_each(i.destination_json)) AS destinations
    FROM items i LEFT JOIN group_episodes p ON p.group_id=i.group_id
    LEFT JOIN cell_lines l ON l.id=p.cell_line_id
    WHERE ?1 IS NULL OR i.group_id=?1
    ORDER BY i.day NULLS LAST,i.time,i.id"),group_id)
  operation <- is.na(rows$title)
  rows$title[operation] <- unlist(plan_kinds)[rows$kind[operation]]
  unassigned <- is.na(rows$group_label)
  rows$label[unassigned] <- rows$title[unassigned]
  rows$needs_review <- rows$needs_review==1L
  rows
}

# A pooled freeze has one stock and one event owner. Match any contributing
# group and keep the complete set of current source labels in a single row.
search_stock_rows <- function(db,group_id) {
  rows <- query(db,paste0("WITH stocks AS (",stock_select,"), sources AS (
      SELECT s.event_id,group_concat(g.label,' + ' ORDER BY ss.rowid) AS labels,
        max(ss.group_id=?1) AS matches
      FROM suspensions s JOIN suspension_sources ss ON ss.suspension_id=s.id
      JOIN culture_groups g ON g.id=ss.group_id GROUP BY s.event_id
    )
    SELECT s.id,s.label,s.frozen_at,e.kind,e.id AS event_id,e.effective_note AS note,
      e.group_id,s.source_label AS group_label,coalesce(src.labels,s.source_label) AS source_labels,
      s.cell_line_id,s.cell_line,l.clone,s.passage,s.storage_location,s.initial_vials,s.remaining_vials,
      CASE WHEN s.remaining_vials=0 THEN 'exhausted' ELSE 'available' END AS status,
      s.culture_mode,s.cells_per_vial,s.wells_per_vial,s.confluence_pct,s.freezing_medium,s.volume_per_vial_ml
    FROM stocks s JOIN effective_events e ON e.id=s.freeze_event_id
    JOIN ordered_events o ON o.id=e.id JOIN cell_lines l ON l.id=s.cell_line_id
    LEFT JOIN sources src ON src.event_id=e.id
    WHERE ?1 IS NULL OR e.group_id=?1 OR src.matches
    ORDER BY o.sort_at DESC,o.rowid DESC"),group_id)
  rows$day <- local_day(rows$frozen_at)
  rows
}

search_sample_rows <- function(db,group_id) {
  rows <- query(db,"SELECT h.id,h.label,h.material,h.source_quantity,h.volume_ml,
      h.event_id,e.kind,e.occurred_at,e.effective_note AS note,e.group_id,g.label AS group_label,
      p.cell_line_id,l.name AS cell_line,l.clone
    FROM harvest_samples h JOIN effective_events e ON e.id=h.event_id
    JOIN ordered_events o ON o.id=e.id JOIN culture_groups g ON g.id=e.group_id
    JOIN group_episodes p ON p.group_id=g.id JOIN cell_lines l ON l.id=p.cell_line_id
    WHERE ?1 IS NULL OR e.group_id=?1
    ORDER BY o.sort_at DESC,o.rowid DESC",group_id)
  rows$day <- local_day(rows$occurred_at)
  rows
}

search_inventory_rows <- function(db,a) {
  switch(a$domain,
    plans=search_plan_rows(db,a$group_id),
    stocks=search_stock_rows(db,a$group_id),
    samples=search_sample_rows(db,a$group_id),
    cell_lines=query(db,"SELECT id,name AS label,name AS cell_line,clone,source,note
      FROM cell_lines WHERE ?1 IS NULL OR id=(SELECT cell_line_id FROM group_episodes WHERE group_id=?1)
      ORDER BY name,clone,id",a$group_id),
    vessels=query(db,"SELECT id,name AS label,unit,area_cm2,area_source
      FROM vessels WHERE ?1 IS NULL OR id=(SELECT vessel_id FROM culture_groups WHERE id=?1)
      ORDER BY name,id",a$group_id),
    invalid("domain","Choose plans, stocks, samples, cell lines or vessels."))
}
