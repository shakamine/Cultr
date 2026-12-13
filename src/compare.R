# Read all groups for a single line and clone, independent of the inventory's
# search, status and page. Membership splits keep the original start and dose.
compare_groups <- function(db,group_id) {
  roots <- "group_id FROM group_episodes WHERE cell_line_id=(
    SELECT cell_line_id FROM group_episodes WHERE group_id=?)"
  query(db,paste0(membership_path(roots),"
    SELECT g.id,g.label,g.status,g.quantity,l.name AS cell_line,l.clone,ep.passage,
      ep.started_at,ep.started_on,v.name AS vessel,v.unit,origin.medium,g.treatment,
      CASE entry.kind WHEN 'register_group' THEN 'Registration'
        WHEN 'passage' THEN 'Passage' WHEN 'seed_more' THEN 'Additional seeding'
        WHEN 'thaw' THEN 'Thaw' END AS start_type,
      CAST(coalesce(a.live_per_unit,json_extract(d.detail_json,'$.seed_live_per_unit'))
        AS REAL) AS initial,
      CASE WHEN a.live_per_unit IS NOT NULL THEN
        CASE a.mode WHEN 'live_cells' THEN 'target' ELSE 'from_count' END
        WHEN json_extract(d.detail_json,'$.seed_live_per_unit') IS NOT NULL THEN 'recorded'
        END AS basis
    FROM path p JOIN culture_groups g ON g.id=p.root_id
    JOIN group_episodes ep ON ep.group_id=g.id
    JOIN cell_lines l ON l.id=ep.cell_line_id JOIN vessels v ON v.id=g.vessel_id
    JOIN culture_groups origin ON origin.id=p.gid
    LEFT JOIN allocations a ON a.child_id=p.gid
    LEFT JOIN events entry ON entry.id=coalesce(a.event_id,(
      SELECT id FROM events WHERE group_id=p.gid AND kind IN ('register_group','thaw')))
    LEFT JOIN event_details d ON d.event_id=entry.id AND entry.kind='register_group'
    WHERE NOT EXISTS (SELECT 1 FROM group_relations r WHERE r.child_id=p.gid
      AND r.relation IN ('split','identify'))
    ORDER BY g.label,g.id"),group_id)
}

# Time labels retain calendar precision. An ordering key is never a displayed time.
compare_labels <- function(values,zone) {
  timed <- !is.na(values) & nchar(values)>10L
  if (any(timed)) {
    instants <- as.POSIXct(values[timed],format="%Y-%m-%dT%H:%M:%SZ",tz="UTC")
    values[timed] <- format(instants,"%Y-%m-%d %H:%M",tz=zone)
  }
  values
}

compare_data <- function(db,group_id,zone) {
  # One read transaction prevents a correction from appearing halfway through
  # the projection. Project each source record once, even with many branches.
  DBI::dbWithTransaction(db,{
    groups <- compare_groups(db,group_id)
    if (!nrow(groups)) cultr_error("NOT_FOUND","Group does not exist.","group_id")
    # Elapsed and calendar axes must agree even for legacy sub-minute times.
    groups$started_at <- utc_minute(groups$started_at)
    groups$start_label <- compare_labels(ifelse(is.na(groups$started_at),groups$started_on,groups$started_at),zone)
    rows <- records(groups)
    conditions <- inventory_conditions(db,rows)
    ids <- json(as.list(groups$id))
    events <- query(db,"SELECT e.id,e.group_id,g.label AS group_label,e.kind,e.occurred_at,
        ordered.sort_at,e.target_quantity,e.effective_note AS note,e.medium,
        json_extract(d.detail_json,'$.operation.treatment') AS treatment,
        o.effective_pct AS confluence_pct,o.value_basis,o.method,o.scope,o.sampled_quantity
      FROM effective_events e JOIN culture_groups g ON g.id=e.group_id
      JOIN ordered_events ordered ON ordered.id=e.id
      LEFT JOIN effective_observations o ON o.event_id=e.id
      LEFT JOIN event_details d ON d.event_id=e.id AND e.kind='treat'
      WHERE e.group_id IN (SELECT value FROM json_each(?))
        AND e.kind IN ('observe','feed','treat','split_group','identify')
      ORDER BY ordered.sort_at,e.event_order",ids)
    # For an ancestor include only the transfer on this path, never an earlier
    # sibling transfer. Commit order, not the displayed date, fixes membership.
    links <- query(db,paste0(membership_path("value FROM json_each(?)"),"
      SELECT p.root_id,e.id FROM path p JOIN events e ON e.group_id=p.gid
      WHERE e.kind IN ('observe','feed','treat','split_group','identify')
        AND (p.cutoff IS NULL OR CASE WHEN e.kind IN ('split_group','identify')
          THEN e.rowid=p.cutoff ELSE e.rowid<p.cutoff END)"),ids)
  })
  events$occurred_at <- utc_minute(events$occurred_at)
  events$time_label <- compare_labels(events$occurred_at,zone)
  index <- if (nrow(links)) split(match(links$id,events$id),links$root_id) else list()
  combined <- function(values) {
    values <- values[!is.na(values)]
    if (length(values)) paste(values,collapse=" · ")
  }
  groups <- lapply(seq_along(rows),function(i) {
    row <- rows[[i]]
    # Sort by position in the corrected, chronological record array.
    at <- sort(index[[row$id]] %||% integer())
    media <- events$medium[at]
    if (any(!is.na(media))) row$medium <- tail(media[!is.na(media)],1L)
    row["treatment"] <- list(combined(c(conditions[[i]]$initial_treatment,events$treatment[at])))
    row["method"] <- list(combined(sort(unique(events$method[at]))))
    row$observations <- sum(events$kind[at]=="observe")
    row$event_ids <- as.list(events$id[at])
    row
  })
  list(reference=group_id,zone=zone,groups=groups,events=records(events))
}
