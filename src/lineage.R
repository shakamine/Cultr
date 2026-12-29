# Lineage and export both need the quantity at entry, before later changes.
# A split stores each child's share in the record, a passage in allocations.
group_entries_sql <- "group_entries AS (
    SELECT g.*,g.rowid AS group_order,
      e.id AS entry_event_id,e.kind AS entry_kind,e.occurred_at AS entry_at,
      e.sort_at AS entry_position,e.rowid AS entry_order,
      CASE e.kind
        WHEN 'split_group' THEN (SELECT json_extract(child.value,'$.quantity')
          FROM event_details d,json_each(d.detail_json,'$.children') child
          WHERE d.event_id=e.id AND json_extract(child.value,'$.group_id')=g.id)
        ELSE COALESCE(a.quantity,e.target_quantity)
      END AS entry_quantity
    FROM culture_groups g
    LEFT JOIN allocations a ON a.child_id=g.id
    JOIN ordered_events e ON e.id=COALESCE(
      (SELECT event_id FROM group_relations WHERE child_id=g.id LIMIT 1),
      (SELECT id FROM events WHERE group_id=g.id AND kind IN ('register_group','thaw') LIMIT 1))
  )"

# A pooled passage may be recorded on another parent. Resolve transfers by
# relation so a rename with no new groups can never be a group's exit.
group_exit_sql <- "LEFT JOIN ordered_events z ON z.rowid=CASE WHEN g.status='ended' THEN (
    SELECT max(e.rowid) FROM events e WHERE
      (e.group_id=g.id AND e.kind IN ('freeze','harvest_cells','end')) OR
      (e.kind IN ('passage','split_group') AND e.id IN (SELECT event_id FROM group_relations WHERE parent_id=g.id))
  ) END"

# Reusing a label after Archive must leave the two origins distinguishable.
lineage_labels <- function(ids,labels) {
  repeated <- duplicated(labels) | duplicated(labels,fromLast=TRUE)
  labels[repeated] <- paste(labels[repeated],substr(ids[repeated],1,8),sep=" · ")
  stats::setNames(labels,ids)
}

# Each Thaw starts a new inventory origin, even for a vial from a known group.
# UNION visits a shared ancestor only once per requested group. The first
# rename or archive preserves the name at entry, including any corrections.
inventory_origins <- function(db,ids) {
  if (!length(ids)) return(list())
  rows <- query(db,paste0("WITH RECURSIVE ancestors(group_id,id) AS (
      SELECT value,value FROM json_each(?)
      UNION
      SELECT a.group_id,r.parent_id FROM ancestors a JOIN group_relations r ON r.child_id=a.id
      WHERE r.relation IN ('passage','split')
    ), label_changes(group_id,position,label) AS (
      SELECT group_id,position,label FROM (",previous_labels_sql,")
      UNION ALL SELECT group_id,position,original FROM (",archive_history_sql,")
    )
    SELECT a.group_id,g.id,coalesce((SELECT label FROM label_changes WHERE group_id=g.id
      ORDER BY position LIMIT 1),g.label) AS label,e.kind,e.occurred_at
    FROM ancestors a JOIN culture_groups g ON g.id=a.id
    JOIN events e ON e.group_id=g.id AND e.kind IN ('register_group','thaw')
    ORDER BY g.id"),json(as.list(ids)))
  roots <- rows[!duplicated(rows$id),-1,drop=FALSE]
  roots$display <- unname(lineage_labels(roots$id,roots$label))
  catalog <- stats::setNames(records(roots),roots$id)
  lapply(split(rows$id,factor(rows$group_id,levels=unique(ids))),function(keys) catalog[keys])
}

inventory_origin_keys <- function(origins) {
  vapply(origins,function(roots) paste(names(roots),collapse="+"),"")
}

# Both timelines supply members(id). Entry order places every source before
# its descendants, even when several transfers share a performed date.
lineage_groups_sql <- paste0(group_entries_sql,"
    SELECT g.id,g.label,g.episode_id,g.quantity,g.status,v.name AS vessel,v.unit AS quantity_unit,
      l.name AS cell_line,l.clone,ep.passage,ep.started_at,ep.started_on,ep.start_precision,
      g.entry_event_id,g.entry_kind,g.entry_at,g.entry_position,g.entry_quantity,
      CASE WHEN g.entry_kind='register_group' THEN (
        SELECT min(e.sort_at) FROM ordered_events e WHERE
          (e.group_id=g.id AND e.kind NOT IN ('correct','note')) OR
          (e.kind='passage' AND e.id IN (SELECT event_id FROM group_relations WHERE parent_id=g.id))
      ) ELSE g.entry_position END AS first_record_at,
      z.id AS exit_event_id,z.kind AS exit_kind,z.occurred_at AS exit_at,z.sort_at AS exit_position
    FROM group_entries g
    JOIN group_episodes ep ON ep.group_id=g.id JOIN cell_lines l ON l.id=ep.cell_line_id
    JOIN vessels v ON v.id=g.vessel_id
    ",group_exit_sql,"
    WHERE g.id IN (SELECT id FROM members)
    ORDER BY g.entry_order,g.group_order")

# Each transfer creates a new group. Following incoming links therefore includes
# all contributors to a pool, even when several paths share an earlier source.
# UNION visits each stable group ID once, including in the bidirectional view.
# Stop at each branch's own Thaw, even when pooled sources thawed on different days.
lineage_groups <- function(db, group_id, family, since_thaw=FALSE) {
  query(db,paste0("WITH RECURSIVE links AS (
      SELECT parent_id,child_id FROM group_relations WHERE NOT ? OR relation!='thaw'
    ), members(id) AS (
      SELECT ?
      UNION SELECT r.parent_id FROM members m JOIN links r ON r.child_id=m.id
      UNION SELECT r.child_id FROM members m JOIN links r ON r.parent_id=m.id WHERE ?
    ), ",lineage_groups_sql),since_thaw,group_id,family)
}

# A thaw can occur after the source group ends. Stop its history at the freeze.
# Each suspension source is one group. The parents column counts vessels.
lineage_edges <- function(db, ids, since_thaw=FALSE) {
  edges <- query(db,"SELECT r.parent_id,r.child_id,r.relation,r.event_id,e.kind,e.occurred_at,
      source.id AS source_event_id,source.occurred_at AS source_at,source.rowid AS source_order,
      source.sort_at AS source_position,e.sort_at,
      t.stock_id,f.label AS stock_label,t.used_vials,s.id AS suspension_id,
      (SELECT count(*) FROM suspension_sources ss WHERE ss.suspension_id=s.id)>1 AS pooled
    FROM group_relations r JOIN ordered_events e ON e.id=r.event_id
    LEFT JOIN thaw_draws t ON t.event_id=r.event_id
    LEFT JOIN frozen_stocks f ON f.id=t.stock_id
    JOIN ordered_events source ON source.id=COALESCE(f.freeze_event_id,r.event_id)
    LEFT JOIN suspensions s ON s.event_id=source.id
    WHERE r.child_id IN (SELECT value FROM json_each(?)) AND (NOT ? OR r.relation!='thaw')
    ORDER BY e.rowid,r.rowid",ids,since_thaw)
  edges$pooled <- as.logical(edges$pooled)
  edges
}

lineage_events <- function(db, groups, edges, observe, feed) {
  # Only show structural events on the chosen paths. A selected group's own
  # freezes remain visible even if no vial has been thawed. For a source
  # represented on multiple paths, use its latest contributing transfer.
  # A pooled transfer that ended a group can belong to a different source
  # outside Ancestors. Resolve structural records by their event IDs.
  ids <- unique(c(groups$entry_event_id,groups$exit_event_id,edges$source_event_id))
  limits <- lapply(seq_len(nrow(groups)),function(i)
    list(id=groups$id[i],cutoff=groups$cutoff[i]))
  # A combined passage can freeze material from several groups. Keep the
  # original event owner for edits and mark every visible contributor.
  query(db,"WITH members AS (
      SELECT json_extract(value,'$.id') AS id,json_extract(value,'$.cutoff') AS cutoff FROM json_each(?)
    ), frozen_passages AS (
      SELECT s.event_id,m.id AS source_id,m.cutoff
      FROM members m JOIN suspension_sources ss ON ss.group_id=m.id
      JOIN suspensions s ON s.id=ss.suspension_id
      JOIN frozen_stocks f ON f.freeze_event_id=s.event_id
    ), visible AS (
      SELECT value AS id FROM json_each(?)
      UNION SELECT event_id FROM frozen_passages WHERE cutoff IS NULL
      UNION SELECT e.id FROM members m JOIN events e ON e.group_id=m.id
      WHERE (m.cutoff IS NULL AND e.kind='freeze')
        OR ((m.cutoff IS NULL OR e.rowid<m.cutoff) AND
          ((? AND e.kind='observe') OR (? AND e.kind='feed')))
    )
    SELECT e.id,e.group_id,e.kind,e.occurred_at,e.sort_at,e.target_quantity,e.medium,
      o.effective_pct AS confluence_pct,o.effective_live_cells_ml AS live_cells_ml,
      o.effective_volume_ml AS volume_per_vessel_ml,o.total_live_cells,
      COALESCE(f.id,t.stock_id) AS stock_id,
      CASE WHEN e.kind='passage' AND f.id IS NOT NULL THEN (
        SELECT json_group_array(source_id) FROM frozen_passages p
        WHERE p.event_id=e.id AND (p.cutoff IS NULL OR e.rowid<=p.cutoff)
      ) END AS freeze_sources,
      CASE WHEN e.kind='thaw' AND t.stock_id IS NULL
        THEN json_extract(d.detail_json,'$.operation.external_source') END AS external_source
    FROM visible v JOIN ordered_events e ON e.id=v.id
    LEFT JOIN effective_observations o ON o.event_id=e.id
    LEFT JOIN frozen_stocks f ON f.freeze_event_id=e.id
    LEFT JOIN thaw_draws t ON t.event_id=e.id
    LEFT JOIN event_details d ON e.kind='thaw' AND d.event_id=e.id
    ORDER BY e.sort_at,e.rowid",json(limits),json(as.list(ids[!is.na(ids)])),observe,feed)
}

lineage_data <- function(db, group_id, scope="ancestors", observe=FALSE, feed=FALSE, since_thaw=FALSE) {
  if (!scalar_text(scope) || !scope %in% c("ancestors","family"))
    invalid("scope","Choose Ancestors or Family.")
  family <- scope=="family"
  since_thaw <- isTRUE(since_thaw)
  # Keep the branch, corrections and event filters on one SQLite snapshot.
  DBI::dbWithTransaction(db,{
    groups <- lineage_groups(db,group_id,family,since_thaw)
    if (!nrow(groups)) cultr_error("NOT_FOUND","Group does not exist.","group_id")
    edges <- lineage_edges(db,json(as.list(groups$id)),since_thaw)
    groups$cutoff <- NA_integer_
    groups$truncated <- FALSE
    if (!family && nrow(edges)) {
      # Membership uses commit order to distinguish same-second events.
      latest <- edges[order(edges$source_order,decreasing=TRUE),]
      idx <- match(groups$id,latest$parent_id)
      groups$cutoff <- latest$source_order[idx]
      limited <- !is.na(idx) & (is.na(groups$exit_event_id) |
        groups$exit_event_id!=latest$source_event_id[idx])
      groups$truncated <- limited
      groups$exit_at[limited] <- latest$source_at[idx[limited]]
      groups$exit_position[limited] <- latest$source_position[idx[limited]]
      groups$exit_event_id[limited] <- groups$exit_kind[limited] <- NA_character_
    }
    events <- lineage_events(db,groups,edges,isTRUE(observe),isTRUE(feed))
    # A managed Thaw still names its stock when the Freeze is outside the range.
    stock_ids <- unique(events$stock_id[!is.na(events$stock_id)])
    stocks <- query(db,"SELECT s.id,s.label,s.freeze_event_id,e.group_id,e.occurred_at AS frozen_at,
        s.initial_vials,s.remaining_vials
      FROM frozen_stocks s JOIN ordered_events e ON e.id=s.freeze_event_id
      WHERE s.id IN (SELECT value FROM json_each(?))
      ORDER BY e.sort_at,e.rowid",json(as.list(stock_ids)))
    groups$cutoff <- edges$source_order <- edges$stock_label <- NULL
    events <- lapply(records(events),function(e) {
      if (!is.null(e$freeze_sources)) e$freeze_sources <- decode(e$freeze_sources)
      e
    })
    list(groups=records(groups),edges=records(edges),events=events,stocks=records(stocks))
  })
}
