# A passage from a suspension, including a later seed_more draw, has one
# passage edge per contributor. Thaw crosses episodes without adding a
# passage. Only Split and Identify can extend Current episode.
export_paths <- function(db,ids,scope,passages) {
  # NULL stays NULL under subtraction for All ancestors. UNION visits a
  # shared path once per selected root and remaining passage budget.
  budget <- switch(scope,current=0L,previous=passages,ancestors=NULL)
  query(db,"WITH RECURSIVE path(root_id,gid,child_id,remaining) AS (
      SELECT value,value,NULL,? FROM json_each(?)
      UNION
      SELECT p.root_id,r.parent_id,r.child_id,p.remaining-(r.relation='passage')
      FROM path p JOIN group_relations r ON r.child_id=p.gid
      WHERE r.relation IN ('split','identify') OR (r.relation='thaw' AND ?)
        OR p.remaining IS NULL OR p.remaining>0
    )
    SELECT DISTINCT root_id,gid,child_id FROM path",budget,json(as.list(ids)),scope!="current")
}

export_scope_groups <- function(db,ids,members) {
  rows <- query(db,"SELECT g.id,g.label,ep.cell_line_id,l.name AS cell_line,l.clone,g.episode_id,
      ep.passage,ep.passage_source,ep.started_at,ep.started_on,ep.start_precision,
      g.vessel_id,v.name AS vessel,v.unit AS quantity_unit,v.area_cm2,
      g.medium AS entry_medium,u.id AS unit_id,u.unit_label,u.identified_at,
      entry.id AS entry_event_id,entry.kind AS entry_kind,
      CASE entry.kind
        WHEN 'identify' THEN 1
        WHEN 'split_group' THEN (SELECT json_extract(child.value,'$.quantity')
          FROM event_details d,json_each(d.detail_json,'$.children') child
          WHERE d.event_id=entry.id AND json_extract(child.value,'$.group_id')=g.id)
        ELSE COALESCE(a.quantity,entry.target_quantity)
      END AS entry_quantity,g.quantity,g.status
    FROM culture_groups g JOIN group_episodes ep ON ep.group_id=g.id
    JOIN cell_lines l ON l.id=ep.cell_line_id JOIN vessels v ON v.id=g.vessel_id
    LEFT JOIN identified_units u ON u.group_id=g.id
    LEFT JOIN allocations a ON a.child_id=g.id
    JOIN events entry ON entry.id=COALESCE(
      (SELECT event_id FROM group_relations WHERE child_id=g.id LIMIT 1),
      (SELECT id FROM events WHERE group_id=g.id AND kind IN ('register_group','thaw') LIMIT 1))
    WHERE g.id IN (SELECT value FROM json_each(?)) ORDER BY g.rowid",json(as.list(members)))
  # A continuing source may have changed after its last included transfer.
  # Retain entry quantities for all groups and current balances only on request.
  rows$truncated <- !rows$id %in% ids
  rows <- rows[order(match(rows$id,ids)),]
  lapply(records(rows),function(g) {
    if (g$truncated) g$quantity <- g$status <- NULL
    g
  })
}

export_scope_events <- function(db,paths) {
  # One source can contribute at different times to several selected groups.
  # Take the latest cutoff separately per selection, preserving every actual
  # transfer on its paths. Membership uses commit order even for tied dates.
  events <- query(db,"WITH paths AS (
      SELECT json_extract(value,'$.root_id') AS root_id,json_extract(value,'$.gid') AS gid,
        json_extract(value,'$.cutoff') AS cutoff FROM json_each(?)
    ), members AS (
      SELECT root_id,gid,max(cutoff) AS cutoff FROM paths GROUP BY root_id,gid
    ), candidates AS (
      SELECT e.id,m.root_id FROM members m JOIN events e ON e.group_id=m.gid
      JOIN culture_groups g ON g.id=m.gid JOIN culture_groups selected ON selected.id=m.root_id
      WHERE e.kind!='correct' AND (m.cutoff IS NULL OR
        (e.rowid<m.cutoff AND e.kind NOT IN ('passage','seed_more','split_group','identify')
          AND (e.kind!='freeze' OR selected.episode_id=g.episode_id)))
      UNION
      SELECT e.id,p.root_id FROM paths p JOIN events e ON e.rowid=p.cutoff
      UNION
      SELECT r.event_id,m.root_id FROM members m JOIN group_relations r ON r.child_id=m.gid
      UNION
      SELECT r.event_id,m.root_id FROM members m JOIN group_relations r ON r.parent_id=m.gid
        WHERE m.cutoff IS NULL AND r.relation!='thaw'
    ), visible AS (
      SELECT id,root_id FROM candidates
      UNION
      SELECT c.correction_event_id,v.root_id FROM candidates v
        JOIN event_corrections c ON c.target_event_id=v.id
        JOIN events edit ON edit.id=c.correction_event_id
        WHERE c.field!='passage' OR EXISTS (
          SELECT 1 FROM members m WHERE m.root_id=v.root_id AND m.gid=edit.group_id)
    ), grouped AS (
      SELECT id,json_group_array(root_id) AS applies_to FROM visible GROUP BY id
    )
    SELECT e.*,d.detail_json,o.confluence_pct AS original_confluence_pct,o.effective_pct AS confluence_pct,
      o.scope,o.sampled_quantity,o.method,o.value_basis,owner.label AS owner_label,v.applies_to
    FROM grouped v JOIN effective_events e ON e.id=v.id JOIN culture_groups owner ON owner.id=e.group_id
    LEFT JOIN effective_observations o ON o.event_id=e.id LEFT JOIN event_details d ON d.event_id=e.id
    JOIN ordered_events ordered ON ordered.id=e.id
    ORDER BY ordered.sort_at,e.event_order",json(paths))
  lapply(records(events),function(e) {
    e$applies_to <- decode(e$applies_to)
    e$event_order <- NULL
    e["original_note"] <- list(e$note)
    e["note"] <- list(e$effective_note)
    e$effective_note <- NULL
    if (!is.null(e$detail_json)) e$details <- decode(e$detail_json)
    e$detail_json <- NULL
    if (e$kind=="treat") e$details$changes$previous_treatment <- NULL
    e
  })
}

# The caller validates the selection and holds the same read transaction for
# scope, optional fields and linked plans. No History page limit applies.
export_scope <- function(db,ids,scope="current",passages=NULL) {
  paths <- export_paths(db,ids,scope,passages)
  members <- unique(paths$gid)
  groups <- export_scope_groups(db,ids,members)
  edges <- lineage_edges(db,json(as.list(members)))
  # All parents of one destination share its collection or freeze record.
  # A later allocation or thaw must not extend the source's history.
  paths$cutoff <- edges$source_order[match(paths$child_id,edges$child_id)]
  events <- export_scope_events(db,paths[c("root_id","gid","cutoff")])
  included <- vapply(events,`[[`,"","id")
  links <- edges[edges$parent_id %in% members & edges$source_event_id %in% included,
    c("parent_id","child_id","relation","event_id","source_event_id","stock_id","suspension_id","pooled")]
  list(groups=groups,events=events,links=records(links))
}
