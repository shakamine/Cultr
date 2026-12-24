# Read all groups for a single line and clone, independent of the inventory's
# search, status and page. Membership splits keep the original start and dose.
compare_groups <- function(db,group_id) {
  roots <- "group_id FROM group_episodes WHERE cell_line_id=(
    SELECT cell_line_id FROM group_episodes WHERE group_id=?)"
  groups <- query(db,paste0(membership_path(roots),"
    SELECT g.id,g.label,g.status,g.quantity,g.culture_mode,l.name AS cell_line,l.clone,ep.passage,
      ep.started_at,ep.started_on,v.name AS vessel,v.unit,origin.medium,g.treatment,
      origin.id AS seed_origin,entry.id AS seed_event,entry.kind AS seed_kind,entry.group_id AS seed_owner,
      coalesce(a.quantity,entry.target_quantity) AS seed_quantity,v.area_cm2 AS seed_area,
      coalesce(a.live_per_cm2,json_extract(d.detail_json,'$.seed_live_per_cm2')) AS seed_density,
      json_extract(d.detail_json,'$.seed_live_per_ml') AS entered_ml,
      origin.culture_mode AS seed_mode,origin.volume_per_vessel_ml AS seed_volume_ml,
      CASE WHEN entry.kind='passage' THEN entry.sort_at ELSE ep.started_at END AS seed_sort_at,
      CASE entry.kind WHEN 'register_group' THEN 'Registration'
        WHEN 'passage' THEN 'Passage'
        WHEN 'thaw' THEN 'Thaw' END AS start_type,
      CAST(coalesce(a.live_per_unit,json_extract(d.detail_json,'$.seed_live_per_unit'))
        AS REAL) AS initial,
      CAST(json_extract(d.detail_json,'$.changes.measurement.counts.live_cells') AS REAL) AS seed_thaw_live,
      CAST(json_extract(d.detail_json,'$.operation.cells_per_vial') AS REAL)
        *json_extract(d.detail_json,'$.operation.vials') AS seed_estimate,
      CASE WHEN a.live_per_unit IS NOT NULL THEN
        CASE a.mode WHEN 'live_cells' THEN 'target' ELSE 'from_count' END
        WHEN json_extract(d.detail_json,'$.seed_live_per_unit') IS NOT NULL THEN 'recorded'
        END AS basis
    FROM path p JOIN culture_groups g ON g.id=p.root_id
    JOIN group_episodes ep ON ep.group_id=g.id
    JOIN cell_lines l ON l.id=ep.cell_line_id JOIN vessels v ON v.id=g.vessel_id
    JOIN culture_groups origin ON origin.id=p.gid
    LEFT JOIN allocations a ON a.child_id=p.gid
    LEFT JOIN ordered_events entry ON entry.id=coalesce(a.event_id,(
      SELECT id FROM events WHERE group_id=p.gid AND kind IN ('register_group','thaw')))
    LEFT JOIN event_details d ON d.event_id=entry.id AND entry.kind IN ('register_group','thaw')
    WHERE NOT EXISTS (SELECT 1 FROM group_relations r WHERE r.child_id=p.gid
      AND r.relation='split')
    ORDER BY g.label,g.id"),group_id)
  # A thaw measurement covers the entire suspension. Even a measured zero
  # takes precedence over the nominal cell count on the vials.
  measured <- is.finite(groups$seed_thaw_live)
  estimated <- !measured & is.finite(groups$seed_estimate)
  groups$initial[measured] <- groups$seed_thaw_live[measured]/groups$seed_quantity[measured]
  groups$initial[estimated] <- groups$seed_estimate[estimated]/groups$seed_quantity[estimated]
  groups$basis[measured] <- "thaw_measured"
  groups$basis[estimated] <- "vial_label"
  # Use the starting culture volume, never a later observation volume or
  # the total collected for counting. A vial label is not a live count.
  area <- is.finite(groups$seed_density)
  volume <- is.finite(groups$entered_ml)
  registered <- groups$seed_kind=="register_group" & (area | volume)
  groups$basis[registered] <- "recorded"
  groups$basis[area & is.na(groups$initial) & !registered] <- "target"
  groups$initial[area & registered] <- (groups$seed_density*groups$seed_area)[area & registered]
  groups$initial[volume] <- (groups$entered_ml*groups$seed_volume_ml)[volume]
  groups$seed_live_cells_ml <- groups$initial / groups$seed_volume_ml
  groups$seed_live_cells_ml[volume] <- groups$entered_ml[volume]
  groups$seed_live_cells_ml[estimated] <- NA_real_
  passage <- which(groups$seed_mode=="suspension" & groups$seed_kind=="passage" &
                   groups$id==groups$seed_origin)
  groups$seed_live_cells_ml[passage] <- suspension_passage_density(db,groups$id[passage])
  target <- passage[is.na(groups$initial[passage]) & is.finite(groups$seed_live_cells_ml[passage])]
  groups$basis[target] <- "target"
  labels <- c(target="Target",recorded="Recorded",from_count="From count",
              thaw_measured="Measured at thaw",vial_label="Vial label (estimate)")
  groups$basis_label <- unname(labels[groups$basis])
  groups
}

# A split inherits the original entry, including its quantity. Each destination
# has its own seed point even when a single passage created several groups.
compare_seeds <- function(groups,zone) {
  seeds <- groups[groups$id==groups$seed_origin & !is.na(groups$start_label),]
  if (!nrow(seeds)) return(list())
  suspension <- seeds$culture_mode=="suspension"
  points <- data.frame(id=seeds$seed_event,kind="seeding",key=paste0("seeding:",seeds$id),
    event_kind=seeds$seed_kind,group_id=seeds$seed_owner,group_label=seeds$label,
    occurred_at=ifelse(is.na(seeds$started_at),seeds$started_on,seeds$started_at),
    sort_at=seeds$seed_sort_at,time_label=seeds$start_label,basis=seeds$basis,
    basis_label=seeds$basis_label,quantity=seeds$seed_quantity,
    live_cells=ifelse(seeds$seed_kind=="thaw",seeds$seed_thaw_live,seeds$initial*seeds$seed_quantity),
    estimated_cells=ifelse(seeds$basis=="vial_label",seeds$seed_estimate,NA_real_),
    unit=seeds$unit,area_cm2=ifelse(suspension,NA_real_,seeds$seed_area),
    volume_per_vessel_ml=seeds$seed_volume_ml,live_cells_ml=seeds$seed_live_cells_ml,
    density=ifelse(suspension,NA_real_,seeds$initial/seeds$seed_area))
  direct <- !suspension & is.finite(seeds$seed_density)
  points$density[direct] <- seeds$seed_density[direct]
  valid <- ifelse(suspension,is.finite(points$live_cells_ml),
    is.finite(points$density))
  # Only plotted date-only entries need a local midnight for layout.
  dated <- valid & is.na(points$sort_at)
  if (any(dated)) {
    days <- unique(points$occurred_at[dated])
    starts <- vapply(days,function(day) day_bounds(day,zone)[1],"")
    points$sort_at[dated] <- starts[points$occurred_at[dated]]
  }
  split(records(points[valid,]),seeds$id[valid])
}

# A passage count belongs to the vessels taken from its source. A pooled
# measurement cannot be attributed to any one group, even the event owner.
compare_passages <- function(db,ids,zone) {
  points <- query(db,"SELECT e.id,e.kind,e.kind AS event_kind,'passage:'||e.id AS key,
      e.group_id,g.label AS group_label,
      e.occurred_at,e.sort_at,src.harvested AS quantity,v.unit,v.area_cm2,
      CAST(json_extract(d.detail_json,'$.changes.measurement.counts.live_cells') AS REAL) AS live_cells
    FROM ordered_events e JOIN event_details d ON d.event_id=e.id
    JOIN suspensions s ON s.event_id=e.id
    JOIN suspension_sources src ON src.suspension_id=s.id AND src.group_id=e.group_id
    JOIN culture_groups g ON g.id=src.group_id JOIN vessels v ON v.id=g.vessel_id
    WHERE e.kind='passage' AND e.group_id IN (SELECT value FROM json_each(?))
      AND g.culture_mode='adherent' AND v.area_cm2 IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM suspension_sources other
        WHERE other.suspension_id=s.id AND other.group_id!=src.group_id)
    ORDER BY e.sort_at,e.rowid",ids)
  points$time_label <- local_time(points$occurred_at,zone)
  points$density <- points$live_cells/points$quantity/points$area_cm2
  points <- points[is.finite(points$density),]
  split(records(points),points$group_id)
}

compare_data <- function(db,group_id,zone) {
  # One read transaction prevents a correction from appearing halfway through
  # the projection. Project each source record once, even with many branches.
  DBI::dbWithTransaction(db,{
    groups <- compare_groups(db,group_id)
    if (!nrow(groups)) cultr_error("NOT_FOUND","Group does not exist.","group_id")
    groups$start_label <- local_time(ifelse(is.na(groups$started_at),groups$started_on,groups$started_at),zone)
    ids <- json(as.list(groups$id))
    inherited <- passage_inheritance(db,groups$seed_event[groups$seed_kind=="passage"],by_child=TRUE)
    passages <- compare_passages(db,ids,zone)
    events <- query(db,"SELECT e.id,e.group_id,g.label AS group_label,e.kind,e.occurred_at,
        ordered.sort_at,e.target_quantity,e.effective_note AS note,e.medium,
        json_extract(d.detail_json,'$.operation.treatment') AS treatment,
        o.effective_pct AS confluence_pct,
        o.effective_live_cells_ml AS live_cells_ml,o.effective_volume_ml AS volume_per_vessel_ml,o.total_live_cells
      FROM effective_events e JOIN culture_groups g ON g.id=e.group_id
      JOIN ordered_events ordered ON ordered.id=e.id
      LEFT JOIN effective_observations o ON o.event_id=e.id
      LEFT JOIN event_details d ON d.event_id=e.id AND e.kind='treat'
      WHERE e.group_id IN (SELECT value FROM json_each(?))
        AND e.kind IN ('observe','feed','treat','split_group')
        AND (e.kind!='split_group' OR EXISTS (SELECT 1 FROM group_relations r WHERE r.event_id=e.id))
        AND json_extract(d.detail_json,'$.operation.kind') IS NOT 'end_treatment'
      ORDER BY ordered.sort_at,e.event_order",ids)
    # For an ancestor include only the transfer on this path, never an earlier
    # sibling transfer. Commit order, not the displayed date, fixes membership.
    links <- query(db,paste0(membership_path("value FROM json_each(?)"),"
      SELECT p.root_id,e.id FROM path p JOIN events e ON e.group_id=p.gid
      WHERE e.kind IN ('observe','feed','treat','split_group')
        AND (p.cutoff IS NULL OR CASE WHEN e.kind='split_group'
          THEN e.rowid=p.cutoff ELSE e.rowid<p.cutoff END)"),ids)
  })
  seeds <- compare_seeds(groups,zone)
  rows <- records(groups[!startsWith(names(groups),"seed_")])
  events$time_label <- local_time(events$occurred_at,zone)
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
    # Starts arrive newest first in History. Compare them in chronological
    # order, followed by a distinct initial condition and this episode's Treats.
    continued <- rev(vapply(inherited[[groups$seed_origin[i]]],`[[`,"","treatment"))
    initial <- row$treatment
    if (length(initial) && initial %in% continued) initial <- NULL
    row["treatment"] <- list(combined(c(continued,initial,events$treatment[at])))
    row$event_ids <- as.list(events$id[at])
    # A mode correction on a parent does not change its earlier split groups.
    seed <- if (row$culture_mode==groups$seed_mode[i]) seeds[[groups$seed_origin[i]]]
    if (row$culture_mode=="suspension") {
      row$density <- list()
      if (length(seed)) row$suspension_seed <- seed[[1]]
    } else row$density <- c(seed,passages[[row$id]]) %||% list()
    row
  })
  list(reference=group_id,zone=zone,groups=groups,events=records(events))
}
