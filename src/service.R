# Share the same membership boundary for inventory and history. Row order
# separates events committed in the same second. Never follow a reused label.
membership_path <- function(root) paste0("WITH RECURSIVE roots(id) AS (SELECT ",root,"),
  path(gid,cutoff,depth,root_id) AS (
    SELECT id,NULL,0,id FROM roots
    UNION ALL
    SELECT r.parent_id,b.rowid,p.depth+1,p.root_id FROM path p
      JOIN group_relations r ON r.child_id=p.gid AND r.relation='split'
      JOIN events b ON b.id=r.event_id
  )")

# Resolve the original destination even after a split. A per-mL target
# can be recorded without the volume needed for a per-vessel count.
suspension_passage_density <- function(db,ids) {
  values <- rep(NA_real_,length(ids))
  if (!length(ids)) return(values)
  sql <- paste0(membership_path("value FROM json_each(?)"),"
    SELECT p.root_id,json_extract(d.detail_json,'$.changes.allocations[' || child.key || ']') AS allocation
    FROM path p JOIN allocations a ON a.child_id=p.gid
    JOIN event_details d ON d.event_id=a.event_id
    JOIN json_each(d.detail_json,'$.children') child ON json_extract(child.value,'$.group_id')=a.child_id")
  for (seed in records(query(db,sql,json(as.list(ids))))) {
    a <- decode(seed$allocation)
    if (identical(a$culture_mode,"suspension"))
      values[match(seed$root_id,ids)] <- allocation_density(a) %||% NA_real_
  }
  values
}

# The inventory and Void preview must agree on the reading inherited at each Split.
last_observation_event_join <- paste0("
    LEFT JOIN ordered_events last ON last.id=(",membership_path("g.id"),"
      SELECT ev.id FROM path p JOIN ordered_events ev ON ev.group_id=p.gid
      WHERE ev.kind='observe' AND (p.cutoff IS NULL OR ev.rowid<p.cutoff)
      ORDER BY ev.sort_at DESC, ev.rowid DESC LIMIT 1)")
last_observation_joins <- paste0(last_observation_event_join,"
    LEFT JOIN culture_groups observed ON observed.id=last.group_id
    LEFT JOIN effective_observations o ON o.event_id=last.id")

# Pool choices follow the default inventory order and suggest the original
# treatment, even when a later Treat is shown on the culture card.
passage_pool_candidates <- function(db,source_id) {
  records(query(db,paste("SELECT g.id,g.label,g.quantity,v.unit AS quantity_unit,g.treatment AS initial_treatment
    FROM culture_groups g JOIN vessels v ON v.id=g.vessel_id",last_observation_event_join,"
    WHERE g.status='active' AND g.id!=?
    ORDER BY last.sort_at DESC NULLS LAST,g.label,g.id"),source_id))
}

# A backdated suspension reading can be older than the last percentage.
# Reset the prefill at a mode change, following parents only up to each split.
# The default sorts last so a deliberately blank observation stays blank.
observation_volume_sql <- paste0("CASE WHEN g.culture_mode='suspension' THEN (",
  membership_path("g.id"),", mode_change AS (
    SELECT max(edit.rowid) AS boundary FROM path p
    JOIN event_corrections c ON c.field IN ('culture_mode','destinations')
    JOIN events edit ON edit.id=c.correction_event_id
    WHERE (p.cutoff IS NULL OR edit.rowid<p.cutoff) AND (
      (c.field='culture_mode' AND edit.group_id=p.gid) OR
      (c.field='destinations' AND EXISTS (
        SELECT 1 FROM json_each(c.before_json) b JOIN json_each(c.after_json) a
          ON json_extract(a.value,'$.group_id')=json_extract(b.value,'$.group_id')
        WHERE json_extract(a.value,'$.group_id')=p.gid AND
          json_extract(a.value,'$.culture_mode') IS NOT json_extract(b.value,'$.culture_mode'))))
  ), candidates AS (
    SELECT r.effective_volume_ml AS volume,e.sort_at,e.rowid AS position
    FROM path p JOIN ordered_events e ON e.group_id=p.gid
    JOIN effective_observations r ON r.event_id=e.id
    WHERE r.live_cells_ml IS NOT NULL AND (p.cutoff IS NULL OR e.rowid<p.cutoff)
      AND e.rowid>coalesce((SELECT boundary FROM mode_change),0)
    UNION ALL SELECT g.volume_per_vessel_ml,NULL,NULL
  ) SELECT volume FROM candidates ORDER BY sort_at DESC,position DESC LIMIT 1
) END AS observation_volume_ml")

# Earlier Passages started fresh. Never reinterpret them or cross a Thaw.
treatment_link_sql <- "(r.relation='split' OR (r.relation='passage' AND EXISTS (
    SELECT 1 FROM event_details d WHERE d.event_id=r.event_id
      AND json_extract(d.detail_json,'$.changes.inherit_treatments')=1)))"

# Destination edits can reorder children. Resolve their current positions by ID.
passage_stops_sql <- "SELECT a.child_id AS gid,ids.value AS id,e.rowid AS pos,e.id AS event_id
    FROM allocations a JOIN ordered_events e ON e.id=a.event_id
    JOIN event_details d ON d.event_id=e.id
    JOIN json_each(d.detail_json,'$.children') child ON json_extract(child.value,'$.group_id')=a.child_id
    JOIN json_each(d.detail_json,'$.operation.outputs[' || child.key || '].end_treatment_ids') ids"

# Trace the requested groups back to their sources, then carry each original
# start forward only over transfers that preceded its end on that branch.
# UNION merges a shared start when split branches are pooled again.
treatment_arrivals_sql <- function(roots) paste0("WITH RECURSIVE paths(gid,child,cutoff) AS (
    ",roots,"
    UNION
    SELECT r.parent_id,r.child_id,e.rowid FROM paths p
    JOIN group_relations r ON r.child_id=p.gid JOIN events e ON e.id=r.event_id
    WHERE ",treatment_link_sql,"
  ), treatments AS (
    SELECT e.group_id AS gid,e.id,e.rowid AS pos,e.occurred_at,e.sort_at,d.detail_json
    FROM ordered_events e JOIN event_details d ON d.event_id=e.id
    WHERE e.kind='treat' AND e.group_id IN (SELECT gid FROM paths)
  ), starts(gid,id,pos,occurred_at,sort_at,treatment) AS (
    SELECT gid,id,pos,occurred_at,sort_at,json_extract(detail_json,'$.operation.treatment')
    FROM treatments WHERE json_extract(detail_json,'$.operation.ongoing')=1
    UNION ALL
    SELECT a.child_id,a.child_id,e.rowid,e.occurred_at,e.sort_at,g.treatment
    FROM allocations a JOIN culture_groups g ON g.id=a.child_id
    JOIN ordered_events e ON e.id=a.event_id JOIN event_details d ON d.event_id=e.id
    JOIN json_each(d.detail_json,'$.children') child ON json_extract(child.value,'$.group_id')=a.child_id
    WHERE a.child_id IN (SELECT gid FROM paths)
      AND json_extract(d.detail_json,'$.operation.outputs[' || child.key || '].ongoing')=1
  ), stops(gid,id,pos,event_id) AS (
    SELECT t.gid,ids.value,t.pos,t.id FROM treatments t JOIN json_each(t.detail_json,'$.operation.treatment_ids') ids
    UNION ALL
    SELECT gid,id,pos,event_id FROM (",passage_stops_sql,") WHERE gid IN (SELECT gid FROM paths)
  ), arrivals(gid,id,pos) AS (
    SELECT gid,id,pos FROM starts
    UNION
    SELECT p.child,a.id,a.pos FROM arrivals a JOIN paths p ON p.gid=a.gid
    WHERE p.child IS NOT NULL AND a.pos<p.cutoff AND NOT EXISTS (
      SELECT 1 FROM stops s WHERE s.gid=a.gid AND s.id=a.id AND s.pos<p.cutoff)
  )")

ongoing_entries <- function(db,ids,before=NULL) {
  sql <- paste(treatment_arrivals_sql("SELECT value,NULL,? FROM json_each(?)"),"
  SELECT a.gid AS group_id,s.id,s.treatment,s.occurred_at,g.label AS origin
  FROM arrivals a JOIN starts s ON s.id=a.id JOIN paths p ON p.gid=a.gid
  JOIN culture_groups g ON g.id=s.gid
  WHERE p.child IS NULL AND (p.cutoff IS NULL OR a.pos<p.cutoff) AND NOT EXISTS (
    SELECT 1 FROM stops z WHERE z.gid=a.gid AND z.id=a.id AND (p.cutoff IS NULL OR z.pos<p.cutoff))
  ORDER BY s.sort_at DESC,s.pos DESC,s.id")
  query(db,sql,before,json(as.list(ids)))
}

# History lists all arriving starts, including those ended at the transfer.
# Compare needs only the starts that actually continued in the seed group.
passage_inheritance <- function(db,event_ids,by_child=FALSE) {
  if (!length(event_ids)) return(list())
  roots <- "SELECT child_id,NULL,NULL FROM allocations WHERE event_id IN (SELECT value FROM json_each(?))"
  rows <- query(db,paste(treatment_arrivals_sql(roots),"
    SELECT DISTINCT ",if (by_child) "d.child_id" else "d.event_id"," AS owner,s.id,s.treatment,s.occurred_at
    FROM arrivals a JOIN starts s ON s.id=a.id JOIN paths p ON p.gid=a.gid
    JOIN allocations d ON d.child_id=a.gid
    WHERE p.child IS NULL AND s.gid!=a.gid",
    if (by_child) "AND NOT EXISTS (SELECT 1 FROM stops z
      WHERE z.gid=a.gid AND z.id=a.id AND z.event_id=d.event_id)","
    ORDER BY s.sort_at DESC,s.pos DESC,s.id"),json(as.list(unique(event_ids))))
  split(records(rows[c("id","treatment","occurred_at")]),rows$owner)
}

# An edit can cut off a later End treatment. Check the resulting paths, as
# another pooled source may still supply the very same original start.
check_branch_ends <- function(db,groups) {
  conflict <- query(db,paste(treatment_arrivals_sql("SELECT value,NULL,NULL FROM json_each(?)"),"
    SELECT g.label,e.occurred_at FROM stops z JOIN culture_groups g ON g.id=z.gid
    JOIN ordered_events e ON e.id=z.event_id
    WHERE z.gid IN (SELECT gid FROM paths WHERE child IS NULL)
    AND (NOT EXISTS (SELECT 1 FROM arrivals a WHERE a.gid=z.gid AND a.id=z.id)
         OR EXISTS (SELECT 1 FROM stops prev WHERE prev.gid=z.gid AND prev.id=z.id AND prev.pos<z.pos))
    LIMIT 1"),json(lapply(groups,`[[`,"id")))
  if (nrow(conflict)) invalid("end_treatment_ids",
    sprintf('This treatment already ends in "%s" on %s. Correct that record first.',
      conflict$label,local_time(conflict$occurred_at,display_zone())))
}

passage_treatments <- function(db,sources,before=NULL) {
  entries <- ongoing_entries(db,vapply(sources,`[[`,"","group_id"),before)
  records(entries[!duplicated(entries$id),c("id","treatment","occurred_at")])
}

group_treatments <- function(db,rows) {
  active <- ongoing_entries(db,vapply(rows,`[[`,"","id"))
  lapply(rows,function(r) {
    r$ongoing_treatments <- records(active[active$group_id==r$id,c("id","treatment","occurred_at")])
    r
  })
}

# A Passage continues active entries only. Recent Treat counts and medium
# still follow the current episode's split boundaries.
inventory_conditions <- function(db,rows) {
  if (!length(rows)) return(rows)
  sql <- paste0(membership_path("value FROM json_each(?)"),", entries AS (
    SELECT p.root_id,e.id,e.kind,e.occurred_at,
      CASE e.kind WHEN 'feed' THEN e.medium
        ELSE json_extract(d.detail_json,'$.operation.treatment') END AS value,
      e.sort_at,e.rowid AS entry_order
    FROM path p JOIN ordered_events e ON e.group_id=p.gid
    LEFT JOIN event_details d ON d.event_id=e.id AND e.kind='treat'
    WHERE ((e.kind='treat' AND json_extract(d.detail_json,'$.operation.treatment_ids') IS NULL)
      OR (e.kind='feed' AND e.medium IS NOT NULL))
      AND (p.cutoff IS NULL OR e.rowid<p.cutoff)
  ), ranked AS (
    SELECT *,count(*) OVER (PARTITION BY root_id,kind) AS total,
      row_number() OVER (PARTITION BY root_id,kind ORDER BY sort_at DESC,entry_order DESC) AS position
    FROM entries
  ) SELECT * FROM ranked WHERE (kind='feed' AND position=1) OR (kind='treat' AND position<=2)
    ORDER BY root_id,sort_at DESC,entry_order DESC")
  ids <- vapply(rows,`[[`,"","id")
  rows <- lapply(group_treatments(db,rows),function(r) {
    r["initial_treatment"] <- list(r$treatment)
    r$recent_treatments <- list()
    r$treatment_count <- 0L
    r
  })
  for (event in records(query(db,sql,json(as.list(ids))))) {
    i <- match(event$root_id,ids)
    if (event$kind=="feed") {
      if (identical(rows[[i]]$medium,event$value)) rows[[i]]$medium_at <- event$occurred_at
      next
    }
    if (event$kind=="treat" && event$position==1L) {
      rows[[i]]$treatment <- event$value
      rows[[i]]$treatment_at <- event$occurred_at
      rows[[i]]$treatment_count <- event$total
    }
    if (event$kind=="treat" && event$position<=2L) rows[[i]]$recent_treatments[[event$position]] <- list(
      event_id=event$id,treatment=event$value,occurred_at=event$occurred_at)
  }
  rows
}

inventory_filters <- function(a,hide_archived=FALSE) {
  for (field in intersect(c("started_from","started_to"),names(a))) calendar_date(a[[field]],field)
  if (isTRUE(a$started_from > a$started_to)) invalid("started_to","The end of the date range cannot be before its start.")
  if (isTRUE(a$passage_min > a$passage_max)) invalid("passage_max","Maximum passage cannot be lower than minimum passage.")

  clauses <- character()
  params <- list()
  add <- function(clause,...) {
    clauses <<- c(clauses,clause)
    params <<- c(params,list(...))
  }
  if (!identical(a$status,"all")) add("g.status=?",a$status %||% "active")
  if (!is.null(a$group_id)) add("g.id=?",a$group_id)
  if (!is.null(a$culture_mode)) add("g.culture_mode=?",a$culture_mode)
  if (hide_archived) add(paste(archive_original_sql,"IS NULL"))
  # Both master columns use COLLATE NOCASE. group_episodes includes passage corrections.
  if (!is.null(a$cell_line)) add("l.name=?",a$cell_line)
  if (!is.null(a$clone)) add("l.clone=?",a$clone)
  if (!is.null(a$passage_min)) add("e.passage>=?",a$passage_min)
  if (!is.null(a$passage_max)) add("e.passage<=?",a$passage_max)
  # Date-only starts stay on their recorded day. Precise starts are stored in UTC.
  if (!is.null(a$started_from))
    add("(e.started_on>=? OR e.started_at>=?)",a$started_from,day_bounds(a$started_from)[1])
  if (!is.null(a$started_to))
    add("(e.started_on<=? OR e.started_at<=?)",a$started_to,day_bounds(a$started_to)[2])
  list(sql=if (length(clauses)) paste("WHERE",paste(clauses,collapse=" AND ")) else "",params=params)
}

# Sort H2 before H10, including numeric runs in labels like H2-12.
label_order <- function(labels) {
  key <- tolower(labels)
  runs <- gregexpr("[0-9]+",key)
  parts <- regmatches(key,runs)
  width <- max(0L,nchar(unlist(parts,use.names=FALSE)))
  regmatches(key,runs) <- lapply(parts,function(x) {
    if (!length(x)) return(x)
    paste0(strrep("0",width-nchar(x)),x)
  })
  order(key,tolower(labels),labels,method="radix")
}

# Match current and former names with the same case conversion as label
# reservations. SQLite lower() handles ASCII only.
inventory_search_column <- function(search) {
  if (!is.null(search)) paste0(", g.label || ' ' || l.name || ' ' ||
    coalesce(l.clone,'') || ' ' || coalesce(g.location,'') || ' ' ||
    coalesce(",archive_original_sql,",'') || char(10) ||
    coalesce((SELECT group_concat(p.label,char(10)) FROM (",previous_labels_sql,") p
      WHERE p.group_id=g.id),'') AS search_text")
}

inventory_search_rows <- function(rows,search) {
  if (!nrow(rows) || is.null(search)) return(rows)
  rows[grepl(label_keys(search),label_keys(rows$search_text),fixed=TRUE),,drop=FALSE]
}

# Offer only months containing matching ends. Never split a branch at the
# ordinary list's page boundary. A two-month view includes the preceding month.
ended_window <- function(db,search,show_archived,month,span,zone) {
  DBI::dbWithTransaction(db,{
    filters <- inventory_filters(list(status="ended"),!show_archived)
    sql <- paste("SELECT g.id,z.occurred_at",inventory_search_column(search),
      "FROM culture_groups g JOIN group_episodes e ON e.group_id=g.id
       JOIN cell_lines l ON l.id=e.cell_line_id",group_exit_sql,filters$sql)
    matches <- do.call(query,c(list(db,sql),filters$params))
    matches <- inventory_search_rows(matches,search)
    days <- local_day(matches$occurred_at,zone)
    months <- sort(unique(substr(days,1L,7L)),decreasing=TRUE)
    if (!length(months)) {
      list(months=character(),cultures=list(),order=character())
    } else {
      if (!isTRUE(month %in% months)) month <- months[1L]
      first <- as.Date(paste0(month,"-01"))
      from <- as.character(if (identical(span,"2")) seq(first,by="-1 month",length.out=2L)[2L] else first)
      to <- as.character(seq(first,by="month",length.out=2L)[2L]-1L)
      ids <- matches$id[days>=from & days<=to]
      result <- ended_lineage_data(db,ids,from,to,zone)
      result$months <- months
      result$month <- month
      result$window <- c(from,to)
      result
    }
  })
}

list_cultures <- function(db, a, show_archived=NULL, prior_ids=NULL,
                          group_by_lineage=FALSE, origin_id=NULL) {
  # Compare calendar days and precise durations in the same units as the UI.
  # Order the entire result before applying the page boundary.
  # Only the Ended cultures screen filters or marks archived labels.
  ended <- identical(a$status,"ended")
  filters <- inventory_filters(a,ended && identical(show_archived,FALSE))
  sort <- a$sort %||% "last_observation_desc"
  elapsed <- startsWith(sort,"time_since_start")
  by_end <- ended && startsWith(sort,"end_date_")
  by_observation <- !elapsed && !by_end && sort!="label_asc"
  metric <- if (elapsed) "CASE WHEN e.started_at IS NOT NULL THEN julianday('now') - julianday(e.started_at)
    ELSE julianday(?) - julianday(e.started_on) END" else if (by_end) "z.sort_at" else "last.sort_at"
  direction <- if (endsWith(sort,"_asc")) "ASC" else "DESC"
  fields <- paste0("SELECT g.id, g.label,",
    if (ended && isTRUE(show_archived)) paste0(archive_original_sql," IS NOT NULL AS archived,"),
    "e.id AS episode_id, e.cell_line_id, l.name AS cell_line, l.clone,
    e.passage, e.passage_source, e.started_at, e.started_on, e.start_precision,
    g.vessel_id, v.name AS vessel, v.unit AS quantity_unit, v.area_cm2, g.quantity, g.treatment, g.location,
    g.culture_mode,g.volume_per_vessel_ml,
    COALESCE((SELECT f.medium FROM ordered_events f WHERE f.group_id=g.id AND f.kind='feed' AND f.medium IS NOT NULL
              ORDER BY f.sort_at DESC, f.rowid DESC LIMIT 1), g.medium) AS medium,
    g.status, g.revision, last.occurred_at AS last_observed_at, o.effective_pct AS last_confluence_pct,
    o.effective_live_cells_ml AS last_live_cells_ml,o.effective_volume_ml AS last_volume_per_vessel_ml,
    o.total_live_cells AS last_total_live_cells,
    ",observation_volume_sql,",
    last.group_id AS last_observation_group_id,
    observed.label AS last_observation_group_label,
    fed.occurred_at AS last_feed_at, fed.kind AS last_feed_kind")
  # Use the same event for the date and its source, even on a same-day Feed.
  last_feed_join <- paste0("
    LEFT JOIN events fed ON fed.id=(",membership_path("g.id"),", feeds(id) AS (
      SELECT f.id FROM path p JOIN events f ON f.group_id=p.gid
        WHERE f.kind='feed' AND (p.cutoff IS NULL OR f.rowid<p.cutoff)
      UNION ALL
      SELECT r.event_id FROM path p JOIN group_relations r ON r.child_id=p.gid
        WHERE r.relation='passage'
    ) SELECT ev.id FROM feeds JOIN ordered_events ev ON ev.id=feeds.id
      ORDER BY ev.sort_at DESC,ev.rowid DESC LIMIT 1)")
  base_joins <- "FROM culture_groups g JOIN group_episodes e ON e.group_id=g.id
    JOIN cell_lines l ON l.id=e.cell_line_id JOIN vessels v ON v.id=g.vessel_id"
  joins <- paste0(base_joins,last_observation_joins,last_feed_join)
  # Match the final transfer shown by ended_outcomes, including pooled parents.
  ordering <- paste(if (by_end) group_exit_sql,filters$sql,
                    if (sort!="label_asc") paste("ORDER BY",metric,direction,"NULLS LAST, g.label, g.id"))
  args <- c(filters$params,if (elapsed) list(format(Sys.time(),"%Y-%m-%d",tz=display_zone())))
  limit <- a$limit %||% 50L
  offset <- a$offset %||% 0L
  if (!group_by_lineage && is.null(prior_ids) && sort!="label_asc" && is.null(a$search)) {
    sql <- paste(fields,joins,ordering,"LIMIT ? OFFSET ?")
    rows <- do.call(query,c(list(db,sql),args,list(limit,offset)))
    return(list(cultures=inventory_conditions(db,records(rows))))
  }
  # The inventory keeps only the order of matching IDs between saves. Append
  # newcomers after the survivors, then fetch fresh details for this page.
  sql <- paste("SELECT g.id,g.label",inventory_search_column(a$search),base_joins,
               if (by_observation) last_observation_event_join,ordering)
  rows <- do.call(query,c(list(db,sql),args))
  if (group_by_lineage) {
    origins <- inventory_origins(db,rows$id)
    if (!is.null(a$search) && nrow(rows)) {
      labels <- vapply(origins[rows$id],function(roots)
        paste(vapply(roots,`[[`,"","label"),collapse="\n"),"")
      rows$search_text <- paste(rows$search_text,labels,sep="\n")
    }
  }
  rows <- inventory_search_rows(rows,a$search)
  matches <- if (sort=="label_asc") rows$id[label_order(rows$label)] else rows$id
  ids <- if (is.null(prior_ids)) matches else union(intersect(prior_ids,matches),matches)
  if (group_by_lineage) {
    # Keep the flat order for the next refresh. Each set of origins gets one
    # section, ordered by its first match, before the page boundary is applied.
    flat_order <- ids
    if (!is.null(origin_id)) {
      # Use the current origin name even when a search hides every match.
      members <- names(origins)[vapply(origins,function(roots) origin_id %in% names(roots),TRUE)]
      ids <- ids[ids %in% members]
    }
    keys <- inventory_origin_keys(origins[ids])
    ids <- ids[order(match(keys,unique(keys)))]
  }
  page_ids <- if (offset) tail(ids,-offset) else ids
  if (limit>=0L) page_ids <- head(page_ids,limit)
  rows <- query(db,paste(fields,joins,"JOIN json_each(?) page ON page.value=g.id ORDER BY page.key"),
                json(as.list(page_ids)))
  result <- list(cultures=inventory_conditions(db,records(rows)))
  if (!is.null(prior_ids)) result$order <- ids
  if (group_by_lineage) {
    result$flat_order <- flat_order
    if (!is.null(origin_id) && length(members))
      result$origin_display <- origins[[members[1L]]][[origin_id]]$display
    result$origins <- origins[page_ids]
    result$keys <- keys[page_ids]
  }
  result
}

# Shiny pickers need all master rows. MCP supplies a page limit and offset.
reference_cell_lines <- function(db, limit = -1L, offset = 0L) {
  records(query(db, "SELECT * FROM cell_lines ORDER BY name, clone, id LIMIT ? OFFSET ?", limit, offset))
}

reference_vessels <- function(db, limit = -1L, offset = 0L) {
  # Use entry order even when recording earlier work. A passage records the
  # choice on each destination, while a split just inherits the source type.
  records(query(db, "WITH choices(group_id, position) AS (
      SELECT group_id, rowid FROM events WHERE kind IN ('register_group','thaw')
      UNION ALL
      SELECT a.child_id, e.rowid FROM allocations a JOIN events e ON e.id=a.event_id
    ), last_use AS (
      SELECT g.vessel_id, max(c.position) AS position
      FROM choices c JOIN culture_groups g ON g.id=c.group_id GROUP BY g.vessel_id
    )
    SELECT v.* FROM vessels v LEFT JOIN last_use u ON u.vessel_id=v.id
    ORDER BY u.position DESC NULLS LAST, v.name, v.id LIMIT ? OFFSET ?", limit, offset))
}

medium_names <- function(media,preferred=character()) {
  media <- c(preferred,media)
  media <- normalize_text(as.character(media[!is.na(media)]))
  media[nzchar(media) & !duplicated(tolower(media))]
}

recent_freezing_media <- function(db,cell_line_id=NULL) {
  stocks <- query(db,paste(stock_select,"ORDER BY e.rowid DESC"))
  head(medium_names(stocks$freezing_medium,stocks$freezing_medium[stocks$cell_line_id==cell_line_id]),3L)
}

medium_history <- function(db) {
  # Edits update the saved values in place. Keep the original entry order,
  # using destination order within a passage and skipping inherited splits.
  query(db, "WITH choices(position,destination,group_id,medium) AS (
      SELECT rowid,0,group_id,medium FROM events WHERE kind='feed'
      UNION ALL
      SELECT e.rowid,0,g.id,g.medium FROM events e JOIN culture_groups g ON g.id=e.group_id
        WHERE e.kind IN ('register_group','thaw')
      UNION ALL
      SELECT e.rowid,a.rowid,g.id,g.medium FROM allocations a JOIN events e ON e.id=a.event_id
        JOIN culture_groups g ON g.id=a.child_id
    )
    SELECT c.medium,e.cell_line_id FROM choices c JOIN group_episodes e ON e.group_id=c.group_id
    WHERE c.medium IS NOT NULL ORDER BY position DESC,destination DESC")
}

# Keep older names available for prefix matches. Forms with a line picker
# share one fallback list instead of repeating it for every cell line.
media_by_line <- function(db,cell_line_id=NULL) {
  rows <- medium_history(db)
  if (!is.null(cell_line_id))
    return(list(default=medium_names(rows$medium,rows$medium[rows$cell_line_id==cell_line_id])))
  c(list(default=medium_names(rows$medium)),lapply(split(rows$medium,rows$cell_line_id),medium_names))
}

reference_stocks <- function(db, limit, offset) {
  records(query(db, paste(stock_select, "ORDER BY s.label, s.id LIMIT ? OFFSET ?"), limit, offset))
}

reference_data <- function(db, a) {
  limit <- a$limit %||% 50L
  offset <- a$offset %||% 0L
  list(cell_lines = reference_cell_lines(db, limit, offset),
       vessels = reference_vessels(db, limit, offset),
       frozen_stocks = reference_stocks(db, limit, offset),
       quantity_units = as.list(vessel_units), operations = as.list(names(operation_schemas)))
}

require_group <- function(db, id) {
  rows <- records(query(db, "SELECT g.*, e.started_at, e.started_on FROM culture_groups g JOIN episodes e ON e.id=g.episode_id WHERE g.id=?", id))
  if (!length(rows)) cultr_error("NOT_FOUND", "This group is unavailable. Select a group in Cultures and try again.", "group_id")
  rows[[1L]]
}

# A treatment end is a Treat event whose operation points to one or more
# starts. Match IDs, even when multiple entries have the same name and time.
treatment_starts <- function(db,ids) {
  query(db,"SELECT ids.value AS id,e.kind,e.occurred_at,e.sort_at,g.label,
      CASE WHEN a.child_id IS NULL THEN json_extract(d.detail_json,'$.operation.treatment')
        ELSE g.treatment END AS treatment
    FROM json_each(?) ids LEFT JOIN allocations a ON a.child_id=ids.value
    JOIN ordered_events e ON e.id=coalesce(a.event_id,ids.value)
    JOIN culture_groups g ON g.id=coalesce(a.child_id,e.group_id)
    JOIN event_details d ON d.event_id=e.id
    ORDER BY ids.key",json(ids))
}

treatment_ends <- function(db,id) {
  query(db,paste("WITH ends AS (
    SELECT e.group_id AS gid,ids.value AS id,e.rowid AS pos,e.id AS event_id
    FROM ordered_events e JOIN event_details d ON d.event_id=e.id
    JOIN json_each(d.detail_json,'$.operation.treatment_ids') ids WHERE e.kind='treat'
    UNION ALL",passage_stops_sql,")
    SELECT e.id,g.id AS group_id,CASE e.kind WHEN 'passage' THEN 'passage' ELSE 'end_treatment' END AS kind,
      e.occurred_at,e.sort_at,g.label FROM ends z JOIN ordered_events e ON e.id=z.event_id
      JOIN culture_groups g ON g.id=z.gid WHERE z.id=? ORDER BY e.sort_at,e.rowid"),id)
}

check_treatment_removal <- function(db,id,field) {
  ends <- treatment_ends(db,id)
  if (nrow(ends) && ends$kind[1]=="passage")
    invalid(field,sprintf('Undo End treatment in the Passage to "%s" (%s) first.',
      ends$label[1],local_time(ends$occurred_at[1],display_zone())))
  if (nrow(ends))
    invalid(field,sprintf('Void End treatment for "%s" (%s) before removing this ongoing treatment.',
      ends$label[1],local_time(ends$occurred_at[1],display_zone())))
}

check_treatment_end <- function(db,group,op) {
  ids <- unlist(op$treatment_ids,use.names=FALSE)
  active <- ongoing_entries(db,group$id)
  if (anyDuplicated(ids) || !all(ids %in% active$id))
    invalid("treatment_ids","Select each ongoing treatment once. Reopen the group if it has changed.")
  starts <- treatment_starts(db,op$treatment_ids)
  check_not_before(group,op$kind,op$occurred_at,starts,"occurred_at")
  paste(starts$treatment,collapse=", ")
}

# A source can change names while sending vessels to a sibling. Only its
# name change belongs to the branch that stayed behind. Preserve the actual
# event ID and kind, without the other branch's destinations or notes.
inherited_rename <- function(e) {
  ch <- e$details$changes
  e$rename_only <- TRUE
  e$note <- e$original_note <- e$edits <- NULL
  e$details <- list(changes=list(rename=ch$rename[c("previous","replacement")],
    remaining=ch$remaining %||% ch$sources[[1]]$remaining))
  e
}

# History and Export select their own rows, then apply the same corrected
# values. A cleared note must remain an explicit null alongside its original.
decode_event <- function(db,e) {
  e["original_note"] <- list(e$note)
  e["note"] <- list(e$effective_note)
  e$effective_note <- NULL
  if (!is.null(e$detail_json)) e$details <- decode(e$detail_json)
  e$detail_json <- NULL
  if (e$kind=="observe") {
    e$viability_pct <- e$details$operation$viability_pct
    e$details <- NULL
  }
  if (isTRUE(e$rename_only==1L)) return(inherited_rename(e))
  e$rename_only <- NULL
  if (identical(e$details$operation$kind,"end_treatment")) {
    e$kind <- "end_treatment"
    starts <- treatment_starts(db,e$details$operation$treatment_ids)
    e$details$changes$treatment <- paste(starts$treatment,collapse=", ")
    e$details$starts <- records(starts[c("id","treatment","occurred_at")])
  }
  e
}

history_events <- function(db, a, inline=FALSE, with_edits=FALSE, ids=NULL) {
  require_group(db, a$group_id)
  # Inherited records include an ancestor's own arrival, but skip transfers
  # to other branches. Evaluate edits against the original event boundary.
  direction <- if (identical(a$order,"desc")) "DESC" else "ASC"
  # Restrict the result only after establishing branch visibility for edits.
  filters <- c(if (inline) "e.kind!='correct'",
               if (!is.null(ids)) "v.id IN (SELECT value FROM json_each(?))")
  sql <- paste0(membership_path("?"),", candidates(id,depth) AS (
    SELECT e.id,p.depth FROM path p JOIN events e ON e.group_id=p.gid
      LEFT JOIN event_corrections c ON c.correction_event_id=e.id
      LEFT JOIN events original ON original.id=c.target_event_id
      WHERE p.cutoff IS NULL OR (COALESCE(original.rowid,e.rowid)<p.cutoff
        AND NOT EXISTS (SELECT 1 FROM group_relations outgoing
          WHERE outgoing.parent_id=p.gid AND outgoing.event_id=COALESCE(original.id,e.id)))
    UNION ALL
    SELECT r.event_id,p.depth FROM path p JOIN group_relations r ON r.parent_id=p.gid OR r.child_id=p.gid
      JOIN events e ON e.id=r.event_id
      WHERE p.cutoff IS NULL OR (r.child_id=p.gid AND e.rowid<p.cutoff)
    UNION ALL
    SELECT cg.event_id,0 FROM correction_groups cg WHERE cg.group_id=?
  ), visible AS (
    SELECT id,min(depth) AS depth FROM (
      SELECT id,depth FROM candidates
      UNION ALL
      SELECT c.correction_event_id,v.depth FROM candidates v JOIN event_corrections c ON c.target_event_id=v.id
        WHERE c.field NOT IN ('passage','group_label')
    ) GROUP BY id
  ), history_rows AS (
    SELECT id,depth,0 AS rename_only FROM visible
    UNION ALL
    SELECT e.id,p.depth,1 FROM path p JOIN events e ON e.group_id=p.gid AND e.rowid<p.cutoff
      JOIN event_details d ON d.event_id=e.id
      WHERE e.kind IN ('split_group','passage') AND json_extract(d.detail_json,'$.changes.rename') IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM visible v WHERE v.id=e.id)
  )
  SELECT e.*, d.detail_json, o.confluence_pct AS original_confluence_pct, o.effective_pct AS confluence_pct,
    o.effective_live_cells_ml AS live_cells_ml,o.total_live_cells,
    CASE WHEN e.kind IN ('register_group','thaw') THEN owner.culture_mode
      WHEN o.live_cells_ml IS NOT NULL THEN 'suspension' WHEN o.confluence_pct IS NOT NULL THEN 'adherent' END AS culture_mode,
    CASE WHEN e.kind IN ('register_group','thaw') THEN owner.volume_per_vessel_ml
      ELSE o.effective_volume_ml END AS volume_per_vessel_ml,
    owner.label AS owner_label, v.rename_only,
    p.gid AS history_group_id, g.label AS history_group_label, ordered.sort_at",
    if (inline) ", CASE WHEN e.kind='register_group' THEN
      (SELECT coalesce(started_at,started_on) FROM episodes WHERE id=owner.episode_id) END AS registered_start",
    # Passage number and label edits on a shared transfer belong to one child.
    # Use the very same branch membership as the paged correction records.
    if (with_edits) ", (SELECT json_group_array(c.correction_event_id) FROM event_corrections c
      WHERE c.target_event_id=e.id AND c.correction_event_id IN (SELECT id FROM visible)) AS edit_ids","
    FROM history_rows v JOIN path p ON p.depth=v.depth JOIN culture_groups g ON g.id=p.gid
    JOIN effective_events e ON e.id=v.id JOIN culture_groups owner ON owner.id=e.group_id
    LEFT JOIN effective_observations o ON o.event_id=e.id LEFT JOIN event_details d ON d.event_id=e.id
    JOIN ordered_events ordered ON ordered.id=e.id ",
    if (length(filters)) paste("WHERE",paste(filters,collapse=" AND ")),"
    ORDER BY ordered.sort_at ",direction,", e.event_order ",direction," LIMIT ? OFFSET ?")
  args <- c(list(db,sql,a$group_id,a$group_id),
            if (!is.null(ids)) list(json(as.list(ids))),
            list(if (inline) -1L else a$limit %||% 50L,a$offset %||% 0L))
  rows <- do.call(query,args)
  inherited <- passage_inheritance(db,rows$id[rows$kind=="passage" & !rows$rename_only])
  lapply(records(rows),function(e) {
    if (with_edits) {
      if (e$edit_ids!="[]") e$edits <- record_changes(db,e$id,decode(e$edit_ids))
      e$edit_ids <- NULL
    }
    e <- decode_event(db,e)
    if (length(inherited[[e$id]])) e$details$changes$inherited_treatments <- inherited[[e$id]]
    if (!inline) e$event_order <- e$sort_at <- NULL
    e
  })
}

# Resolve current labels for display and validation without rewriting the
# original transfer details or any archived records.
source_group_labels <- function(db,ids) {
  if (!length(ids)) return(character())
  groups <- query(db,"SELECT id,label FROM culture_groups WHERE id IN (SELECT value FROM json_each(?))",
                  json(as.list(unique(ids))))
  stats::setNames(groups$label,groups$id)
}

label_passage_sources <- function(sources,labels,rename=NULL) {
  sources <- lapply(sources,function(s) {
    s$label <- labels[[s$group_id]]
    s
  })
  # Only the primary source can change names during this Passage.
  if (!is.null(rename)) sources[[1]]$label <- rename$previous
  sources
}

history_source_labels <- function(db,events) {
  ids <- unlist(lapply(events,function(e) {
    if (e$kind=="passage") vapply(e$details$changes$sources,`[[`,"","group_id")
    else if (e$kind=="thaw") e$details$changes$source_group_id
  }))
  labels <- source_group_labels(db,ids)
  stock_ids <- unlist(lapply(events,function(e) if (e$kind=="thaw") e$details$stock_id))
  if (length(stock_ids)) {
    rows <- query(db,"SELECT id,label FROM frozen_stocks WHERE id IN (SELECT value FROM json_each(?))",
                  json(as.list(unique(stock_ids))))
    stocks <- stats::setNames(records(rows),rows$id)
  }
  lapply(events,function(e) {
    if (isTRUE(e$rename_only)) return(e)
    if (e$kind=="passage") {
      ch <- e$details$changes
      e$details$changes$sources <- label_passage_sources(ch$sources,labels,ch$rename)
    } else if (e$kind=="thaw" && !is.null(e$details$changes$source_group_id)) {
      e$details$changes$source <- labels[[e$details$changes$source_group_id]]
      e$details$changes["stock_label"] <- list(stocks[[e$details$stock_id]]$label)
    } else if (e$kind %in% c("split_group","freeze",harvest_kinds,"end"))
      e$details$changes$source <- e$details$changes$rename$previous %||% e$owner_label
    e
  })
}

culture_history <- function(db, a, inline=FALSE, with_edits=FALSE) {
  events <- history_source_labels(db,history_events(db,a,inline,with_edits))
  parents <- records(query(db,"SELECT g.id,g.label,r.relation FROM group_relations r JOIN culture_groups g ON g.id=r.parent_id
    WHERE r.child_id=? ORDER BY g.label LIMIT 51",a$group_id))
  list(parents=parents,events=events)
}

# A cancellation keeps the original entry position, including ties between
# records in one minute. Earlier transfers to sibling branches stay excluded.
history_voids <- function(db,id) {
  sql <- paste0(membership_path("?"),"
    SELECT v.*,p.gid,g.label,p.cutoff FROM path p JOIN culture_groups g ON g.id=p.gid
      JOIN voided_records v ON (p.cutoff IS NULL AND (v.group_id=p.gid OR
        p.gid IN (SELECT value FROM json_each(v.affected_json))))
      OR (p.cutoff IS NOT NULL AND v.group_id=p.gid AND v.position<p.cutoff AND
        (json_extract(v.record_json,'$.kind') NOT IN ('split_group','passage','thaw') OR
          json_extract(v.record_json,'$.details.changes.rename') IS NOT NULL))")
  lapply(records(query(db,sql,id)),function(v) {
    e <- decode_voided_record(v)
    if (!is.null(v$cutoff) && !is.null(e$details$changes$rename) && length(e$details$children))
      e <- inherited_rename(e)
    e$history_group_id <- v$gid
    e$history_group_label <- v$label
    e$event_order <- v$position
    e$sort_at <- v$sort_at
    e
  })
}

# The browser reverses this chronological snapshot locally. MCP keeps its
# paged record-by-record interface and orders rows before pagination.
group_history <- function(db,id) {
  DBI::dbWithTransaction(db,{
    history <- culture_history(db,list(group_id=id),inline=TRUE,with_edits=TRUE)
    removed <- history_voids(db,id)
    if (length(removed)) {
      rows <- c(history$events,removed)
      position <- order(vapply(rows,`[[`,"","sort_at"),vapply(rows,`[[`,0,"event_order"))
      history$events <- rows[position]
    }
    history
  })
}

# A combined entry shares the group and time checks with its primary record.
registration_seed <- function(values,mode=values$culture_mode) {
  seed <- Filter(Negate(is.null),values[intersect(seed_keys,names(values))])
  if (length(seed)>1L) invalid("seed_live_per_unit","Choose one initial seeding unit.")
  if (!is.null(seed$seed_live_per_cm2) && identical(mode,"suspension"))
    invalid("seed_live_per_cm2","Use live cells/mL for suspension cultures.")
  if (!is.null(seed$seed_live_per_ml) && !identical(mode,"suspension"))
    invalid("seed_live_per_ml","Use live cells/cm² for adherent cultures.")
  seed
}

has_reading <- function(op) !is.null(op$confluence_pct) || !is.null(op$live_cells_ml)

validate_observation <- function(op,group) {
  if (identical(group$culture_mode,"suspension")) {
    if (!is.null(op$confluence_pct) || is.null(op$live_cells_ml))
      invalid("live_cells_ml","Enter live cells/mL for this suspension group.")
  } else {
    if (!is.null(op$live_cells_ml) || is.null(op$confluence_pct))
      invalid("confluence_pct","Enter confluence for this adherent group.")
    if (!is.null(op$volume_per_vessel_ml))
      invalid("volume_per_vessel_ml","Volume per vessel only applies to suspension readings.")
    if (!is.null(op$viability_pct))
      invalid("viability_pct","Viability only applies to suspension readings.")
  }
  op
}

plan_operation <- function(db, op, draft_id=NULL, scheduled=NULL) {
  kind <- op$kind
  if (!is.null(op$occurred_at)) op$occurred_at <- performed_date(op$occurred_at, "occurred_at")
  if (!is.null(op$started_at)) op$started_at <- utc_instant(op$started_at, "started_at")
  if (!is.null(op$started_on)) op$started_on <- calendar_date(op$started_on, "started_on")
  if (kind=="void") return(plan_void(db,op))
  if (kind=="thaw") return(plan_thaw(db,op,scheduled))
  if (kind %in% lifecycle_kinds) return(plan_lifecycle(db, op, draft_id))
  if (kind %in% reference_edits) return(plan_reference(db,op))
  if (kind %in% branch_kinds) return(plan_branch(db,op))
  revision <- 0L
  changes <- list(kind = kind)
  observation <- NULL
  if (kind == "register_cell_line") {
    if (nrow(query(db, "SELECT 1 FROM cell_lines WHERE name=? AND COALESCE(clone,'')=? COLLATE NOCASE",
                   op$name, op$clone %||% ""))) cultr_error("CONFLICT", duplicate_reference(op), "name")
  } else if (kind == "register_vessel") {
    if (nrow(query(db, "SELECT 1 FROM vessels WHERE name=?", op$name)))
      cultr_error("CONFLICT", duplicate_reference(op), "name")
    if (is.null(op$area_cm2) && !is.null(op$area_source))
      invalid("area_source", "Enter the culture area in cm² or clear the area source.")
  } else if (kind == "register_group") {
    if (group_label_status(db, op$label) == "taken")
      cultr_error("CONFLICT", sprintf('Group label "%s" is already in use. Choose another label.',op$label), "label")
    if (!nrow(query(db, "SELECT 1 FROM cell_lines WHERE id=?", op$cell_line_id)))
      invalid("cell_line_id", "Select an existing cell line or add it under Reference data.")
    destination_vessel(db, op$vessel_id)
    if (!is.null(op$started_at) && !is.null(op$started_on)) invalid("started_at", "Supply either a start date or a start date and time.")
    settings <- culture_settings(op)
    registration_seed(op,settings$culture_mode)
    op[names(settings)] <- settings
    changes <- list(label = op$label, quantity_before = 0L, quantity_after = op$quantity)
  } else {
    group <- require_group(db, op$group_id)
    if (group$status != "active") cultr_error("CONFLICT",sprintf('Group "%s" has ended. Select an active group.',group$label),"group_id")
    revision <- group$revision
    check_time(db,group,op,structural=FALSE)
    if (kind == "observe") {
      op <- validate_observation(op,group)
    } else if (kind %in% c("feed","treat") && has_reading(op)) {
      shared <- c("group_id","occurred_at","performed_by",observation_keys)
      observation <- validate_observation(c(list(kind="observe"),op[intersect(shared,names(op))]),group)
    } else if (kind %in% c("feed","treat") && any(observation_keys %in% names(op))) {
      if (group$culture_mode=="suspension") invalid("live_cells_ml","Enter live cells/mL to record observation details.")
      invalid("confluence_pct","Enter confluence to record observation details.")
    }
    changes <- list(label = group$label, quantity_before = group$quantity, quantity_after = group$quantity,
                    events_added = 1L + !is.null(observation),
                    observations_added = as.integer(kind == "observe" || !is.null(observation)))
    if (kind=="treat") changes$treatment <- op$treatment
    if (kind=="end_treatment") changes$treatment <- check_treatment_end(db,group,op)
  }
  plan <- list(operation = op, expected_revision = revision, changes = changes)
  plan$observation <- observation
  plan
}

# Optional context never changes a balance or creates a placeholder value.
# Keep the warnings in the shared preview for Shiny and MCP.
missing_detail_warnings <- function(plan) {
  op <- plan$operation
  kind <- op$kind
  missing <- c(
    if (kind %in% counter_kinds && !is.null(op$count_mode) && is.null(op$concentration)) "counter reading",
    if (kind %in% c("register_vessel","edit_vessel") && !is.null(op$area_cm2) && is.null(op$area_source)) "area source"
  )
  if (length(missing)) list(paste0("Saving without ",paste(missing,collapse=", "),"."))
}

clear_expired_drafts <- function(db) {
  execute(db, "DELETE FROM operation_drafts WHERE expires_at <= ? AND NOT EXISTS
    (SELECT 1 FROM operation_results r WHERE r.draft_id=operation_drafts.id)", utc_now())
}

preview_operation <- function(db, op, scheduled=NULL, schedule=NULL) {
  write_transaction(db,{
    clear_expired_drafts(db)
    draft_operation(db,op,scheduled,schedule)
  })
}

draft_hash <- function(plan) {
  payload <- list(operation=plan$operation, revision=plan$expected_revision)
  payload$versions <- plan$versions
  # A linked plan or a later Split can change the effects without touching the owner.
  if (plan$operation$kind %in% c("void","correct")) payload$review <- plan$changes
  digest::digest(json(payload),algo="sha256",serialize=FALSE)
}

store_draft <- function(db,id,op,hash,revision=0L,versions=NULL) {
  now <- Sys.time()
  expires <- utc_now(now + 30 * 60)
  execute(db,"INSERT INTO operation_drafts VALUES (?,?,?,?,?,?)", id,json(op),revision,hash,utc_now(now),expires)
  for (target in names(versions)) execute(db,"INSERT INTO draft_versions VALUES (?,?,?)",id,target,versions[[target]])
  list(draft_id=id,expires_at=expires)
}

# Single records and quick-entry batches share this path inside a write transaction.
draft_operation <- function(db, op, scheduled=NULL, schedule=NULL) {
  id <- new_id(db)
  plan <- plan_operation(db, op, id, schedule$item_id %||% scheduled)
  payload <- plan$operation
  hash <- draft_hash(plan)
  if (!is.null(schedule) && op$kind %in% c("correct","void")) {
    if (length(schedule)) invalid("schedule","Schedule choices are unavailable for this operation.")
    plan$warnings <- c(plan$warnings,review_edit_schedule(plan$changes))
  } else if (!is.null(schedule) && (length(schedule) || length(plan_link_scope(plan)$affected))) {
    review <- mcp_record_schedule(db,plan,schedule)
    payload <- list(kind="scheduled_record",operation=payload,schedule=schedule)
    hash <- schedule_hash(hash,review)
    plan$schedule <- review$items
  }
  draft <- store_draft(db,id,payload,hash,plan$expected_revision,plan$versions)
  plan$versions <- NULL
  plan$edit <- NULL
  plan$warnings <- c(plan$warnings,missing_detail_warnings(plan)) %||% list()
  c(draft,plan)
}

apply_operation <- function(db, op, revision, ctx, now) {
  id <- op$group_id %||% new_id(db)
  kind <- op$kind
  if (kind == "register_cell_line") {
    execute(db, "INSERT INTO cell_lines VALUES (?,?,?,?,?,?)", id, op$name, op$clone, op$source, op$note, now)
    return(list(kind = kind, entity_id = id))
  }
  if (kind == "register_vessel") {
    execute(db, "INSERT INTO vessels VALUES (?,?,?,?,?,?)", id, op$name, op$unit, op$area_cm2, op$area_source, now)
    return(list(kind = kind, entity_id = id))
  }
  if (kind == "register_group") {
    episode <- new_id(db)
    precision <- if (!is.null(op$started_at)) "second" else if (!is.null(op$started_on)) "date" else "unknown"
    execute(db, "INSERT INTO episodes VALUES (?,?,?,?,?,?,?)", episode, op$cell_line_id,
            op$started_at, op$started_on, precision, op[["passage"]], NULL)
    insert_culture_group(db,id,episode,op)
    quantity <- op$quantity
  } else {
    quantity <- query(db, "UPDATE culture_groups SET revision=revision+1 WHERE id=? RETURNING quantity", id)$quantity
  }
  event <- insert_event(db,id,op,quantity,revision,ctx,now,medium=op$medium)
  if (kind=="register_group" && length(seed <- registration_seed(op)))
    execute(db,"INSERT INTO event_details VALUES (?,?)",event,json(seed))
  if (kind=="feed" && isTRUE(op$washed))
    execute(db,"INSERT INTO event_details VALUES (?,?)",event,json(list(operation=list(kind="feed",washed=TRUE))))
  if (kind %in% c("treat","end_treatment")) {
    op[observation_keys] <- NULL
    detail <- list(operation=op)
    if (kind=="treat") detail$changes <- list(treatment=op$treatment)
    execute(db,"INSERT INTO event_details VALUES (?,?)",event,json(detail))
  }
  if (kind == "observe") {
    execute(db, "INSERT INTO observations
      (event_id,confluence_pct,live_cells_ml,volume_per_vessel_ml)
      VALUES (?,?,?,?)",event,op$confluence_pct,op$live_cells_ml,op$volume_per_vessel_ml)
    # Viability describes the sample. The stored concentration is already live cells/mL.
    if (!is.null(op$viability_pct))
      execute(db,"INSERT INTO event_details VALUES (?,?)",event,json(list(operation=op[c("kind","viability_pct")])))
  }
  list(kind = kind, entity_id = id, event_id = event, revision = revision + 1L)
}

commit_operation <- function(db, draft_id, key, ctx) {
  write_transaction(db, commit_draft(db, draft_id, key, ctx))
}

# Single records and quick-entry batches share this path inside a write transaction.
commit_draft <- function(db, draft_id, key, ctx) {
  # Preview choices made after drafting are also part of the committed
  # request. A retried key must never silently accept different choices.
  link_hash <- if (!is.null(ctx$plan_links))
    digest::digest(json(ctx$plan_links),algo="sha256",serialize=FALSE)
  drafts <- records(query(db, "SELECT * FROM operation_drafts WHERE id=?", draft_id))
  if (!length(drafts)) cultr_error("DRAFT_UNAVAILABLE", "Draft is unknown or expired. Preview again.", "draft_id")
  d <- drafts[[1]]
  previous <- records(query(db, "SELECT r.result_json, d.payload_hash FROM operation_results r
    JOIN operation_drafts d ON d.id=r.draft_id WHERE r.request_id=?", key))
  if (length(previous)) {
    if (previous[[1]]$payload_hash != d$payload_hash)
      cultr_error("CONFLICT", "Request ID was used for a different operation or revision.", "request_id")
    receipt <- decode(previous[[1]]$result_json)
    if (!identical(receipt$plan_choice_hash,link_hash))
      cultr_error("CONFLICT","Request ID was used with different schedule choices.","request_id")
    receipt
  } else {
    if (nrow(query(db, "SELECT 1 FROM operation_results WHERE draft_id=?", draft_id)))
      cultr_error("CONFLICT", "Draft was committed with a different request ID.", "draft_id")
    now <- utc_now()
    if (d$expires_at <= now) cultr_error("DRAFT_UNAVAILABLE", "Draft expired. Preview again.", "draft_id")
    op <- decode(d$operation_json)
    change <- if (op$kind=="plan_changes") commit_plan_changes(db,d,op) else commit_record_draft(db,d,op,ctx,now)
    result <- c(list(request_id=key),change)
    result$plan_choice_hash <- link_hash
    execute(db, "INSERT INTO operation_results VALUES (?,?,?,?,?,?,?)", key, draft_id, json(result),
            now, ctx$channel, ctx$client, "local_operator")
    result
  }
}

commit_record_draft <- function(db,d,op,ctx,now) {
  draft_id <- d$id
  if (op$kind=="scheduled_record") {
    schedule <- op$schedule
    op <- op$operation
  } else schedule <- NULL
  validate_fields(list(operation=op),catalog$preview_operation$inputSchema)
  check_dependencies(db,op,draft_id)
  if (!is.null(op$group_id)) {
    group <- require_group(db,op$group_id)
    if (group$revision != d$expected_revision)
      cultr_error("CONFLICT",sprintf('Group "%s" changed after preview. Review it and preview again.',group$label),"group_id")
  }
  if (op$kind=="passage") {
    changed <- query(db,"SELECT g.label FROM draft_versions v JOIN culture_groups g ON g.id=v.group_id
      WHERE v.draft_id=? AND v.revision!=g.revision LIMIT 1",draft_id)
    if (nrow(changed)) cultr_error("CONFLICT",sprintf('Pooled source "%s" changed. Preview again.',changed$label),"group_id")
  }
  if (op$kind == "thaw" && !is.null(op$stock_id) && !isTRUE(query(db, "SELECT revision FROM frozen_stocks WHERE id=?", op$stock_id)$revision == d$expected_revision))
    cultr_error("CONFLICT", "This frozen stock changed after preview. Check the remaining vials and preview again.", "stock_id")
  # Recheck the reservation against the operator's final choice, including unlinking.
  plan <- plan_operation(db, op, draft_id, schedule$item_id %||% ctx$plan_links$link$id)
  if (!is.null(schedule)) {
    review <- mcp_record_schedule(db,plan,schedule)
    if (schedule_hash(draft_hash(plan),review)!=d$payload_hash)
      cultr_error("CONFLICT","The related schedule changed. Preview the record again.","draft_id")
    ctx$plan_links <- review$choices
  }
  if (!identical(op,plan$operation))
    cultr_error("DRAFT_UNAVAILABLE","The operation changed since preview. Preview again.","draft_id")
  history_edit <- op$kind=="void" || !is.null(plan$edit)
  if (op$kind %in% c("void","correct") && draft_hash(plan)!=d$payload_hash)
    cultr_error("CONFLICT","The effects of this edit changed. Preview again.","draft_id")
  change <- if (op$kind=="void") apply_planned_void(db,plan,ctx) else
    if (!is.null(plan$edit)) apply_planned_edit(db,plan,ctx) else
    if (op$kind %in% lifecycle_kinds) apply_lifecycle(db, plan, ctx, now) else
    if (op$kind %in% reference_edits) apply_reference(db,plan,ctx,now) else
    if (op$kind %in% branch_kinds) apply_branch(db,plan,ctx,now) else apply_operation(db,op,d$expected_revision,ctx,now)
  if (day_only(op$occurred_at)) save_day_order(db,change$event_id,op$occurred_at)
  if (!is.null(plan$observation)) {
    extra <- apply_operation(db,plan$observation,change$revision,ctx,now)
    if (day_only(op$occurred_at)) save_day_order(db,extra$event_id,op$occurred_at)
    change$observation_event_id <- extra$event_id
    change$revision <- extra$revision
  }
  if (!history_edit) apply_plan_links(db,plan,change,ctx$plan_links)
  execute(db, "UPDATE change_state SET version=version+1 WHERE singleton=1")
  change
}

# Ask Cultr only receives this entry point and the read catalog.
dispatch_read_tool <- function(db, name, args=object()) {
  if (!scalar_text(name) || !name %in% names(read_catalog)) invalid("tool","Unknown read tool.")
  a <- validate_fields(args,read_catalog[[name]]$inputSchema)
  result <- switch(name,
    list_cultures = {
      result <- list_cultures(db,a)
      if (!length(result$cultures) && !is.null(a$cell_line))
        result$lookup_hint <- cell_line_hint(db,a$cell_line)
      if (length(a$fields)) result$cultures <- lapply(result$cultures,`[`,unique(unlist(a$fields)))
      result
    },
    search_records = search_records(db,a),
    get_culture_history = culture_history(db, a),
    get_reference_data = reference_data(db, a),
    get_review_snapshot = review_snapshot(db, a))
  c(list(schema_version=1L),result)
}

dispatch_tool <- function(db, name, args, context) {
  if (!scalar_text(name) || !name %in% names(catalog)) invalid("tool","Unknown tool.")
  if (name %in% names(read_catalog)) return(dispatch_read_tool(db,name,args))
  a <- validate_fields(args, catalog[[name]]$inputSchema)
  result <- switch(name,
    preview_operation = preview_operation(db,a$operation,context$plan_item,
      if (identical(context$channel,"mcp")) a$schedule %||% object()),
    preview_plan_changes = preview_plan_changes(db,a),
    commit_operation = commit_operation(db, a$draft_id, a$request_id, context),
    get_operation_result = {
      r <- query(db, "SELECT result_json FROM operation_results WHERE request_id=?", a$request_id)
      list(status = if (nrow(r)) "committed" else "unknown", result = if (nrow(r)) decode(r$result_json[[1L]]))
    })
  c(list(schema_version = 1L), result)
}
