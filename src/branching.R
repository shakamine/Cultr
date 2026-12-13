branch_kinds <- c("passage", "seed_more", "split_group", "identify")

group_snapshot <- function(db, id) {
  rows <- records(query(db, "SELECT g.*, e.cell_line_id, e.passage,e.started_at,e.started_on,e.start_precision,
    u.id AS unit_id,u.unit_label,u.identified_at,
    COALESCE((SELECT f.medium FROM ordered_events f WHERE f.group_id=g.id AND f.kind='feed' AND f.medium IS NOT NULL
      ORDER BY f.sort_at DESC,f.rowid DESC LIMIT 1),g.medium) AS current_medium
    FROM culture_groups g JOIN group_episodes e ON e.group_id=g.id
    LEFT JOIN identified_units u ON u.group_id=g.id WHERE g.id=?", id))
  if (!length(rows)) cultr_error("NOT_FOUND","Unknown source group.","group_id")
  rows[[1]]
}

check_time <- function(db, g, at, structural = TRUE) {
  birth <- query(db,"SELECT max(e.sort_at) AS t FROM group_relations r
    JOIN ordered_events e ON e.id=r.event_id WHERE r.child_id=?",g$id)$t
  bounds <- c(earliest_at(g$started_at %||% g$started_on), earliest_at(g$identified_at), birth)
  bounds <- c(bounds,query(db,"SELECT max(e.sort_at) AS t FROM ordered_events e JOIN group_relations r ON r.event_id=e.id
    WHERE r.parent_id=? AND e.kind IN ('passage','identify','split_group')",g$id)$t)
  bounds <- c(bounds, query(db, "SELECT max(sort_at) AS t FROM ordered_events
    WHERE group_id=? AND kind IN ('freeze','harvest_cells','end')", g$id)$t)
  if (structural) bounds <- c(bounds, query(db,"SELECT max(e.sort_at) AS t FROM ordered_events e
    WHERE e.kind NOT IN ('register_group','correct') AND (e.group_id=? OR EXISTS
      (SELECT 1 FROM group_relations r WHERE r.event_id=e.id AND r.parent_id=? AND r.relation!='thaw'))",g$id,g$id)$t)
  if (any(latest_at(at) < bounds, na.rm=TRUE)) invalid("occurred_at","Operation precedes recorded group history.")
}

# Keep original labels for display. Older records may have Unicode padding
# that was accepted before the current input rules.
label_keys <- function(labels) tolower(normalize_text(labels))

stored_group_labels <- function(db) {
  groups <- query(db,"SELECT id,status,label FROM culture_groups")
  groups$label <- label_keys(groups$label)
  groups
}

# Increment the suffix as decimal digits so leading zeroes and long IDs survive.
next_group_label <- function(db,base,others=character(),identify=FALSE) {
  base <- checked_text(base,"label",120L)
  prefix <- sub("[0-9]+$","",base)
  suffix <- substring(base,nchar(prefix)+1L)
  if (!nzchar(suffix)) {
    prefix <- paste0(base,"-")
    suffix <- "0"
  }
  # Reserve even an exhausted or reusable parent. Explicit reuse is still
  # available via the separate Use source label action.
  used <- query(db,"SELECT label FROM culture_groups")$label
  if (identify) used <- c(used,query(db,"SELECT unit_label FROM identified_units")$unit_label)
  keys <- label_keys(c(used,others))
  reserved <- new.env(hash=TRUE,parent=emptyenv())
  for (name in keys[startsWith(keys,tolower(prefix))]) if (nzchar(name)) reserved[[name]] <- TRUE
  digits <- utf8ToInt(suffix)-48L
  repeat {
    pos <- length(digits)
    while (pos>0L && digits[pos]==9L) {
      digits[pos] <- 0L
      pos <- pos-1L
    }
    if (pos) digits[pos] <- digits[pos]+1L else digits <- c(1L,digits)
    candidate <- paste0(prefix,intToUtf8(digits+48L))
    if (nchar(candidate)>120L) invalid("label","Shorten the base name to leave room for a number.")
    if (is.null(reserved[[tolower(candidate)]])) return(candidate)
  }
}

group_label_status <- function(db, label, replaced_parents=character(), stored=stored_group_labels(db)) {
  matches <- stored$label == label_keys(label)
  if (!any(matches)) return("available")
  active <- stored$id[matches & stored$status == "active"]
  if (length(active) == 1L && active %in% replaced_parents) return("reusable")
  "taken"
}

check_labels <- function(db, rows, replaced_parents=character()) {
  labels <- vapply(rows, `[[`, "", "label")
  if (anyDuplicated(label_keys(labels))) invalid("label","Destination labels must be distinct.")
  stored <- stored_group_labels(db)
  for (label in labels) {
    if (group_label_status(db, label, replaced_parents, stored) == "taken")
      cultr_error("CONFLICT","That label is already used. A passage can reuse the label of a fully harvested parent.","label")
  }
}

measurement <- function(op) {
  raw <- op[intersect(c("count_mode","concentration","volume_ml","viability_pct","uncorrected_dilution",
                         "instrument","counted_at","consumed_ml"), names(op))]
  if (is.null(op$count_mode)) {
    if (length(setdiff(names(raw),c("volume_ml","consumed_ml")))) invalid("count_mode","Select Live or Total for the counter reading.")
    return(list(input=raw, formula_version=2L, counts=NULL))
  }
  if (!is.null(op$counted_at) && op$counted_at>latest_at(op$occurred_at)) invalid("counted_at","Counting must precede or coincide with seeding.")
  counts <- if (!is.null(op$concentration)) tryCatch(cell_counts(op$count_mode,op$concentration,op$volume_ml,op$viability_pct,
                                 op$uncorrected_dilution %||% 1), error=function(e) invalid("concentration", conditionMessage(e)))
  list(input=raw, concentration_unit="cells/mL", volume_unit="mL", measured_at=op$counted_at %||% op$occurred_at,
       formula_version=2L, counts=counts)
}

plan_allocations <- function(db, rows, parents, volume, live, available, template, measurement, exact) {
  concentration <- measurement$counts$live_cells_ml
  if (length(concentration) && is.na(concentration)) concentration <- NULL
  if (isTRUE(measurement$input$viability_pct == 0)) concentration <- 0
  labels <- unlist(lapply(rows,`[[`,"unit_label"), use.names=FALSE)
  if (anyDuplicated(tolower(labels))) invalid("unit_label","Individual labels must be distinct.")
  allocations <- lapply(rows,function(d) {
    if (!is.null(d$unit_label) && (d$quantity!=1L || nrow(query(db,"SELECT 1 FROM identified_units WHERE unit_label=?",d$unit_label))))
      invalid("unit_label","An identified destination requires a single vessel with a unique physical label.")
    vessel <- destination_vessel(db,d$vessel_id)
    amounts <- tryCatch(allocation_per_unit(d$mode,d$dose,parents,volume,live,vessel$area_cm2,concentration),
                       error=function(e) invalid("dose",conditionMessage(e)))
    c(list(unit_label=d$unit_label, medium=d$medium %||% template$current_medium,
           treatment=d$treatment, location=d$location %||% template$location,
           label=d$label,vessel_id=d$vessel_id,vessel=vessel$name,quantity=d$quantity,
           unit=vessel$unit,mode=d$mode,dose=d$dose), amounts)
  })
  numeric_column <- function(name) vapply(allocations, function(a) a[[name]] %||% NA_real_, numeric(1))
  balance <- tryCatch(allocation_balance(numeric_column("fraction_per_unit"),numeric_column("quantity"),
                                         available,volume,exact,numeric_column("ml_per_unit")),
                      error=function(e) cultr_error("INSUFFICIENT_QUANTITY",conditionMessage(e),"outputs"))
  c(list(allocations=allocations),balance)
}

allocation_warnings <- function(allocations) {
  warnings <- list()
  if (any(vapply(allocations, function(a) a$mode=="live_cells" && is.null(a$ml_per_unit), logical(1))))
    warnings <- list("The live-cell dose will be saved as a target. A live concentration is needed to calculate mL per destination.")
  if (any(vapply(allocations, function(a) a$mode=="ratio" && is.null(a$live_per_unit), logical(1))))
    warnings <- c(warnings, list("Live cells per destination are unknown for the split ratio."))
  warnings
}

# A number entered at passage describes the new groups, including any
# later destinations from the same suspension. The source remains unknown.
passage_for_destination <- function(template) {
  number <- template$destination_passage
  if (!is.null(template$passage)) number <- template$passage+1L
  if (!is.null(number) && number>1000000L) invalid("destination_passage","The resulting passage would exceed 1,000,000.")
  number
}

plan_branch <- function(db,op) {
  kind <- op$kind
  if (!is.null(op$counted_at)) op$counted_at <- utc_instant(op$counted_at,"counted_at")
  if (kind == "seed_more") {
    stocks <- records(query(db,"SELECT * FROM suspensions WHERE id=?",op$suspension_id))
    if (!length(stocks)) cultr_error("NOT_FOUND","Unknown suspension.","suspension_id")
    stock <- stocks[[1]]
    latest <- query(db,"SELECT max(e.sort_at) AS t FROM allocations a JOIN ordered_events e ON e.id=a.event_id WHERE a.suspension_id=?",stock$id)$t
    if (any(latest_at(op$occurred_at) < c(latest,earliest_at(stock$collected_at)),na.rm=TRUE)) invalid("occurred_at","Seeding precedes collection or an existing allocation.")
    check_labels(db,op$outputs)
    measured <- decode(stock$measurement_json)
    available <- stock$available_fraction
    exact <- !is.null(available)
    if (!exact) {
      # Known prior fractions still bound subsequent draws when a target has no measured fraction.
      used <- query(db, "SELECT COALESCE(SUM(quantity*fraction_per_unit),0) AS used FROM allocations WHERE suspension_id=?",stock$id)$used
      sampled <- if (is.null(stock$reference_ml)) 0 else (measured$input$consumed_ml %||% 0)/stock$reference_ml
      available <- max(0, 1 - sampled - used)
    }
    template <- decode(stock$template_json)
    changes <- plan_allocations(db,op$outputs,stock$parents,stock$reference_ml,stock$reference_live,available,
                                template,measured,exact)
    changes$destination_passage <- passage_for_destination(template)
    return(list(operation=op,expected_revision=stock$revision,changes=changes,warnings=allocation_warnings(changes$allocations)))
  }
  g <- group_snapshot(db,op$group_id)
  if (g$status!="active") cultr_error("CONFLICT","Source group has ended.","group_id")
  check_time(db,g,op$occurred_at)
  changes <- list(source=g$label, quantity_before=g$quantity)
  versions <- list()
  warnings <- list()
  if (kind=="passage") {
    if (!is.null(g$passage) && !is.null(op$destination_passage))
      invalid("destination_passage","The parent passage is known. The destination uses the parent passage plus one.")
    g$destination_passage <- op$destination_passage
    sources <- c(list(list(group_id=g$id,harvested=op$harvested)),op$additional_pooled_sources)
    if (anyDuplicated(vapply(sources,`[[`,"","group_id"))) invalid("group_id","Choose distinct source groups.")
    for (i in seq_along(sources)) {
      s <- sources[[i]]
      parent <- group_snapshot(db,s$group_id)
      if (parent$status!="active" || s$harvested>parent$quantity)
        cultr_error("INSUFFICIENT_QUANTITY","Insufficient active source vessels.","harvested")
      if (i>1 && (is.null(g$passage) || !identical(parent$passage,g$passage) ||
                   g$cell_line_id!=parent$cell_line_id || g$vessel_id!=parent$vessel_id))
        invalid("additional_pooled_sources","Pooling requires the same line, vessel and known passage.")
      check_time(db,parent,op$occurred_at)
      versions[[parent$id]] <- parent$revision
      sources[[i]] <- c(s,list(label=parent$label,unit_id=parent$unit_id,remaining=parent$quantity-s$harvested))
    }
    measured <- measurement(op)
    live <- measured$counts$live_cells
    if (length(live) && is.na(live)) live <- NULL
    sampled <- op$consumed_ml %||% 0
    if (!is.null(op$volume_ml) && sampled>op$volume_ml)
      invalid("consumed_ml","The volume taken for counting exceeds the recorded tube volume.")
    exact <- sampled == 0 || !is.null(op$volume_ml)
    available <- if (is.null(op$volume_ml)) 1 else 1-sampled/op$volume_ml
    parents <- sum(vapply(sources,`[[`,0,"harvested"))
    exhausted <- Filter(function(s) s$remaining == 0L, sources)
    check_labels(db,op$outputs,vapply(exhausted,`[[`,"","group_id"))
    changes <- c(list(sources=sources,parents=parents,measurement=measured,destination_passage=passage_for_destination(g)),
                 plan_allocations(db,op$outputs,parents,op$volume_ml,live,available,g,measured,exact))
    warnings <- allocation_warnings(changes$allocations)
  } else if (kind=="split_group") {
    check_labels(db,op$outputs)
    remaining <- g$quantity-sum(vapply(op$outputs,`[[`,0,"quantity"))
    if (remaining<0) invalid("outputs","The split exceeds the available quantity.")
    if (!remaining && length(op$outputs)==1L)
      invalid("outputs","Leave some in the source or divide the group between at least two destinations.")
    changes <- c(changes,list(remaining=remaining, successors=op$outputs,episode_id=g$episode_id))
  } else if (kind=="identify") {
    if (!is.null(g$unit_id)) invalid("group_id","This vessel is already identified.")
    check_labels(db,list(op))
    if (nrow(query(db,"SELECT 1 FROM identified_units WHERE unit_label=?",op$label))) invalid("label","Unit label already exists.")
    changes <- c(changes,list(unit_label=op$label,remaining=g$quantity-1L,identified_at=op$occurred_at))
  }
  list(operation=op,expected_revision=g$revision,changes=changes,versions=versions,warnings=warnings)
}

consume_parent <- function(db,id,n) {
  execute(db,"UPDATE culture_groups SET quantity=quantity-?,status=CASE WHEN quantity=? THEN 'ended' ELSE 'active' END,
    revision=revision+1 WHERE id=?",n,n,id)
}

apply_branch <- function(db,plan,ctx,now) {
  op <- plan$operation
  kind <- op$kind
  changes <- plan$changes
  event <- new_id(db)
  stock_id <- op$suspension_id
  if (kind=="seed_more") {
    stock <- records(query(db,"SELECT * FROM suspensions WHERE id=?",stock_id))[[1]]
    template <- decode(stock$template_json)
    sources <- records(query(db,"SELECT group_id,harvested,unit_id FROM suspension_sources WHERE suspension_id=?",stock_id))
  } else {
    template <- group_snapshot(db,op$group_id)
    # Old groups can still contain a cached Treat. Carry only initial metadata
    # into a membership split. A new episode takes its own destination input.
    if (!is.null(template$treatment)) {
      template$treatment <- if (kind!="passage") inventory_conditions(db,list(template))[[1]]$initial_treatment
    }
    sources <- changes$sources %||% list(list(group_id=template$id))
  }
  source_id <- template$id
  execute(db,"INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)",event,source_id,kind,op$occurred_at,now,
          "local_operator",ctx$channel,ctx$client,op$performed_by,if(kind=="seed_more") 0L else template$quantity,plan$expected_revision,op$note,NULL)
  if (kind=="passage") {
    template$destination_passage <- op$destination_passage
    stock_id <- new_id(db)
    execute(db,"INSERT INTO suspensions VALUES (?,?,?,?,?,?,?,1,?,?)",stock_id,event,op$occurred_at,changes$parents,
            op$volume_ml,changes$measurement$counts$live_cells,changes$available_fraction,json(changes$measurement),json(template))
    for (s in sources) {
      execute(db,"INSERT INTO suspension_sources VALUES (?,?,?,?)",stock_id,s$group_id,s$harvested,s$unit_id)
      consume_parent(db,s$group_id,s$harvested)
    }
  } else if (kind=="seed_more") {
    execute(db,"UPDATE suspensions SET available_fraction=?, revision=revision+1 WHERE id=?",changes$available_fraction,stock_id)
  } else consume_parent(db,source_id,template$quantity-changes$remaining)

  outputs <- if(kind=="identify") list(list(label=op$label,quantity=1L)) else op$outputs
  children <- list()
  for (i in seq_along(outputs)) {
    d <- outputs[[i]]
    child <- new_id(db)
    episode <- template$episode_id
    seeding <- kind %in% c("passage","seed_more")
    if (seeding) {
      episode <- new_id(db)
      passage <- passage_for_destination(template)
      insert_episode(db,episode,template$cell_line_id,
              op$occurred_at,passage,if (!is.null(template$passage)) "Parent passage + 1" else
                if (!is.null(passage)) "Reported at passage")
    }
    execute(db,"INSERT INTO culture_groups VALUES (?,?,?,?,?,?,?,?,'active',1)",child,episode,d$label,
            d$vessel_id %||% template$vessel_id,d$quantity,d$medium %||% template$current_medium,
            if (seeding) d$treatment else template$treatment,d$location %||% template$location)
    for (s in sources) execute(db,"INSERT INTO group_relations VALUES (?,?,?,?)",event,s$group_id,child,
                               if(seeding) "passage" else if(kind=="identify") "identify" else "split")
    if (seeding) {
      a <- changes$allocations[[i]]
      execute(db,"INSERT INTO allocations VALUES (?,?,?,?,?,?,?,?,?,?)",stock_id,child,event,d$quantity,d$mode,d$dose,
              a$fraction_per_unit,a$ml_per_unit,a$live_per_unit,a$live_per_cm2)
    }
    unit_label <- if (kind=="identify") d$label else d$unit_label
    if (!is.null(unit_label)) execute(db,"INSERT INTO identified_units VALUES (?,?,?,?)",new_id(db),child,unit_label,op$occurred_at)
    children[[i]] <- list(group_id=child,label=d$label,quantity=d$quantity)
  }
  detail <- list(operation=op,changes=changes,children=children,suspension_id=stock_id)
  execute(db,"INSERT INTO event_details VALUES (?,?)",event,json(detail))
  list(kind=kind,entity_id=source_id,event_id=event,children=children,suspension_id=stock_id)
}
