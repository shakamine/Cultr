branch_kinds <- c("passage","split_group")

culture_settings <- function(op,default_mode="adherent") {
  settings <- list(culture_mode=op$culture_mode %||% default_mode)
  settings$volume_per_vessel_ml <- op$volume_per_vessel_ml
  if (!is.null(settings$volume_per_vessel_ml) && !identical(settings$culture_mode,"suspension"))
    invalid("volume_per_vessel_ml","Volume per vessel applies only to suspension cultures.")
  validate_fields(settings,schema_object(culture_fields))
}

is_rename_only <- function(detail) {
  !is.null(detail$changes$rename) && !length(detail$operation$outputs)
}

normalize_regroup <- function(op,g) {
  if (identical(op$retained_label,g$label)) op$retained_label <- NULL
  # Moving everything to one name keeps the same group and all its links.
  if (length(op$outputs)==1L && op$outputs[[1]]$quantity==g$quantity) {
    if (!is.null(op$retained_label))
      invalid("retained_label","Leave at least one vessel in the group to rename it.")
    op$retained_label <- op$outputs[[1]]$label
    op$outputs <- list()
  }
  if (!length(op$outputs) && (is.null(op$retained_label) || identical(op$retained_label,g$label)))
    invalid("retained_label","Change the group label or add a group.")
  op
}

group_snapshot <- function(db, id) {
  rows <- records(query(db, "SELECT g.*, e.cell_line_id, e.passage,e.started_at,e.started_on,e.start_precision,
    COALESCE((SELECT f.medium FROM ordered_events f WHERE f.group_id=g.id AND f.kind='feed' AND f.medium IS NOT NULL
      ORDER BY f.sort_at DESC,f.rowid DESC LIMIT 1),g.medium) AS current_medium
    FROM culture_groups g JOIN group_episodes e ON e.group_id=g.id WHERE g.id=?", id))
  if (!length(rows)) cultr_error("NOT_FOUND","Source group not found. Refresh the list and choose a group.","group_id")
  rows[[1]]
}

check_time <- function(db,g,op,structural=TRUE) {
  # A rename follows earlier names and membership changes. Readings and
  # notes can be entered on either side of a standalone rename.
  rename <- op$kind=="split_group" && !length(op$outputs)
  prior <- query(db,paste0("SELECT ",record_action_sql," AS kind,e.occurred_at,e.sort_at,g.label
    FROM ordered_events e JOIN culture_groups g ON g.id=e.group_id
    WHERE (e.group_id=? AND (e.kind IN ('thaw','freeze','harvest_cells','end')
      OR (? AND e.kind='split_group')
      OR (? AND e.kind NOT IN ('register_group','correct'))))
    OR e.id IN (SELECT event_id FROM group_relations
      WHERE child_id=? OR (parent_id=? AND relation!='thaw'))
    ORDER BY e.sort_at DESC,e.rowid DESC LIMIT 1"),g$id,rename,structural && !rename,g$id,g$id)
  kind <- if (rename) "rename" else if (op$kind=="split_group" && !is.null(op$retained_label)) "regroup" else
    if (is.null(op$freeze)) op$kind else "freeze_passage"
  check_not_before(g,kind,op$occurred_at,prior,"occurred_at")
}

label_keys <- function(labels) tolower(normalize_text(labels))

# Regroup and Passage can rename the source. Corrections to an original
# label and voided records do not reserve earlier names.
previous_labels_sql <- "SELECT r.group_id,r.rowid AS position,
    json_extract(d.detail_json,'$.changes.rename.previous') AS label,
    coalesce(json_extract(d.detail_json,'$.changes.rename.transferred'),0) AS transferred
  FROM events r JOIN event_details d ON d.event_id=r.id
  WHERE r.kind IN ('split_group','passage') AND json_extract(d.detail_json,'$.changes.rename.previous') IS NOT NULL"

group_has_rename <- function(db,id) {
  nrow(query(db,paste0("SELECT 1 FROM (",previous_labels_sql,") WHERE group_id=? LIMIT 1"),id))>0L
}

stored_group_labels <- function(db) {
  # Archive releases the names held up to that point, even if the group is
  # reopened later. Prefer the current name, then the latest change so an
  # earlier case-only rename cannot hide a subsequent Passage handoff.
  groups <- query(db,paste0("SELECT id,status,label,NULL AS position,0 AS transferred FROM culture_groups
    UNION ALL
    SELECT g.id,g.status,p.label,p.position,p.transferred FROM (",previous_labels_sql,") p
    JOIN culture_groups g ON g.id=p.group_id
    WHERE NOT EXISTS (SELECT 1 FROM (",archive_history_sql,") a
      WHERE a.group_id=p.group_id AND a.position>p.position)
    ORDER BY position DESC NULLS FIRST"))
  groups$previous <- !is.na(groups$position)
  groups$transferred <- as.logical(groups$transferred)
  groups$name <- groups$label
  groups$label <- label_keys(groups$label)
  groups[!duplicated(groups[c("id","label")]),,drop=FALSE]
}

planned_label_keys <- function(db,thaw_id=NULL,thaw_event=NULL) {
  groups <- query(db,paste0("SELECT id,label FROM planned_groups WHERE id IN (",pending_planned_ids,")"))
  # A follow-up can still reserve the linked Thaw's output after completion.
  # Exclude only that ID, as the same label may later belong to a different plan.
  if (!is.null(thaw_id) || !is.null(thaw_event)) {
    own <- query(db,"SELECT d.planned_id FROM plan_destinations d JOIN plan_items i ON i.id=d.item_id
      WHERE i.kind='thaw' AND ((i.status='pending' AND i.id=?) OR (i.status='completed' AND i.event_id=?))",
      thaw_id %||% NA_character_,thaw_event %||% NA_character_)$planned_id
    groups <- groups[!groups$id %in% own,,drop=FALSE]
  }
  keys <- label_keys(groups$label)
  keys[nzchar(keys)]
}

# An eligible Passage can use its proposed names.
reserved_plan_labels <- function(db,sources=character(),planned=planned_label_keys(db)) {
  if (!length(planned) || !length(sources)) return(planned)
  proposed <- query(db,"SELECT g.label FROM planned_groups g
    JOIN plan_destinations d ON d.planned_id=g.id JOIN plan_items i ON i.id=d.item_id
    WHERE i.kind='passage' AND i.status='pending' AND i.planned_id IS NULL
      AND (i.group_id IS NULL OR i.group_id IN (SELECT value FROM json_each(?)))",
    json(as.list(sources)))$label
  setdiff(planned,label_keys(proposed))
}

# Increment the suffix as decimal digits so leading zeroes and long IDs survive.
next_group_label <- function(db,base,others=character(),
                             used=c(stored_group_labels(db)$label,planned_label_keys(db))) {
  base <- checked_text(base,"label",120L)
  if (endsWith(base,"]")) base <- archive_base(db,base)
  prefix <- sub("[0-9]+$","",base)
  suffix <- substring(base,nchar(prefix)+1L)
  if (!nzchar(suffix)) {
    prefix <- paste0(base,"-")
    suffix <- "0"
  }
  # Keep reserves even an exhausted parent. New always skips that name.
  keys <- c(used,label_keys(others))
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

# Only a group already holding the name can Keep it or reopen under it.
# After a handoff, that group must be the recipient or a later Passage
# successor. An older ended parent can have the same label too.
prior_label_reserved <- function(db,label,id,stored=stored_group_labels(db)) {
  held <- stored$previous & stored$label==label_keys(label)
  if (!any(held)) return(FALSE)
  if (!all(stored$transferred[held])) return(TRUE)
  !nrow(query(db,"SELECT 1 FROM allocations a JOIN events e ON e.id=a.event_id
    WHERE a.child_id=? AND e.rowid>=?",id,max(stored$position[held])))
}

group_label_status <- function(db, label, replaced_parents=character(), stored=stored_group_labels(db)) {
  matches <- stored$label == label_keys(label)
  if (!any(matches)) return("available")
  active <- stored$id[matches & !stored$previous & stored$status == "active"]
  if (length(active) == 1L && active %in% replaced_parents &&
      !prior_label_reserved(db,label,active,stored)) return("reusable")
  "taken"
}

check_destination_labels <- function(labels) {
  repeated <- anyDuplicated(label_keys(labels))
  if (repeated) with_input_row(
    invalid("label",sprintf('Two destinations use "%s". Give each a different label.',labels[repeated])),
    destination=repeated)
}

check_labels <- function(db, rows, replaced_parents=character(),sources=character(),
                         stored=stored_group_labels(db)) {
  labels <- vapply(rows, `[[`, "", "label")
  check_destination_labels(labels)
  check_label_availability(db,labels,replaced_parents,sources,stored)
}

# Edits check siblings together, then check availability only for new names.
check_label_availability <- function(db,labels,replaced_parents=character(),sources=character(),
                                     stored=stored_group_labels(db),positions=seq_along(labels),
                                     reserved=reserved_plan_labels(db,sources)) {
  conflict <- function(i,message)
    with_input_row(cultr_error("CONFLICT",message,"label"),destination=positions[i])
  for (i in seq_along(labels)) {
    label <- labels[i]
    if (label_keys(label) %in% reserved)
      conflict(i,sprintf('"%s" is reserved for a planned group. Choose a different label.',label))
    if (group_label_status(db, label, replaced_parents, stored) == "taken") {
      hint <- if (length(sources)) "The source must be fully harvested or its remaining vessels renamed."
              else "Choose a different label."
      conflict(i,sprintf('A group already uses "%s". %s',label,hint))
    }
  }
}

retained_name_change <- function(db,g,op,remaining) {
  label <- op$retained_label
  if (is.null(label)) return(NULL)
  if (!remaining) invalid("retained_label","Leave at least one vessel in the group to rename it.")
  key <- label_keys(label)
  outputs <- label_keys(vapply(op$outputs,`[[`,"","label"))
  if (key %in% outputs)
    invalid("retained_label",sprintf('Another row uses "%s". Choose a different label.',label))
  if (key==label_keys(g$label)) {
    if (op$kind=="passage") invalid("retained_label","Choose a different label for the remaining group.")
  } else {
    if (key %in% planned_label_keys(db))
      cultr_error("CONFLICT",sprintf('"%s" is reserved for a planned group.',label),"retained_label")
    if (group_label_status(db,label)=="taken")
      cultr_error("CONFLICT",sprintf('A group already uses "%s". Choose a different label.',label),"retained_label")
  }
  change <- list(previous=g$label,replacement=label)
  if (op$kind=="passage" && label_keys(g$label) %in% outputs) change$transferred <- TRUE
  change
}

measurement_input <- function(op) {
  op[intersect(names(counter_fields),names(op))]
}

measurement <- function(op) {
  raw <- measurement_input(op)
  if (is.null(op$count_mode)) {
    # Only Passage can record suspension volume without a reading.
    if (op$kind=="passage" && !length(setdiff(names(raw),c("volume_ml","consumed_ml"))))
      return(list(input=raw, formula_version=2L, counts=NULL))
    if (!length(raw)) return(NULL)
    invalid("count_mode","Select Live or Total for the counter reading.")
  }
  counts <- if (!is.null(op$concentration)) tryCatch(cell_counts(op$count_mode,op$concentration,op$volume_ml,op$viability_pct,
                                 op$uncorrected_dilution %||% 1), error=function(e) invalid("concentration", conditionMessage(e)))
  list(input=raw, concentration_unit="cells/mL", volume_unit="mL",
       formula_version=2L, counts=counts)
}

missing_seeding_amounts <- function(op) {
  if (op$kind!="passage") return(character())
  vapply(Filter(function(d) is.null(d$dose),op$outputs),`[[`,"","label")
}

pool_mode_warning <- function(sources) {
  modes <- vapply(sources,function(s) s$culture_mode %||% "adherent","")
  if (length(unique(modes))>1L) list("Mixed culture modes. Check destinations.")
}

allocation_warnings <- function(changes) {
  allocations <- Filter(function(a) !is.null(a$dose), changes$allocations)
  warnings <- list()
  if (any(vapply(allocations,function(a) a$mode=="live_cells_ml" && is.null(a$volume_per_vessel_ml),TRUE)))
    warnings <- list("No destination volume. Only the target live cells/mL will be saved.")
  if (any(vapply(allocations,function(a) a$mode=="live_cells_cm2" && is.null(a$live_per_unit),TRUE)))
    warnings <- c(warnings,list("No vessel area. Only the target live cells/cm² will be saved."))
  if (!is.null(changes$shortfall)) return(c(list(changes$shortfall),warnings))
  if (any(vapply(allocations, function(a) a$mode!="ratio" && !is.null(a$live_per_unit) && is.null(a$ml_per_unit), TRUE)))
    warnings <- c(warnings,list("The live-cell dose will be saved as a target. A live concentration is needed to calculate mL per destination."))
  if (any(vapply(allocations, function(a) a$mode=="ratio" && is.null(a$live_per_unit), logical(1)))) {
    input <- changes$measurement$input
    missing <- c(if (is.null(input$count_mode)) "Counter reading",
                 if (is.null(input$concentration)) "Concentration (cells/mL)",
                 if (identical(input$count_mode,"total") && is.null(input$viability_pct) &&
                     !isTRUE(input$concentration == 0)) "Viability (%)",
                 if (is.null(input$volume_ml)) "Cell suspension (mL, total)")
    warnings <- c(warnings, list(paste0("To calculate live cells from the split ratio, enter ",
                                       paste(missing,collapse=", "), ".")))
  }
  warnings
}

# A number entered at passage describes the new groups. The source remains unknown.
passage_for_destination <- function(template) {
  number <- template$destination_passage
  if (!is.null(template$passage)) number <- template$passage+1L
  if (!is.null(number) && number>1000000L) invalid("destination_passage","The resulting passage would exceed 1,000,000.")
  number
}

exhausted_source_ids <- function(sources) {
  exhausted <- Filter(function(s) s$remaining==0L,sources)
  vapply(exhausted,`[[`,"","group_id")
}

allocation_density <- function(a) {
  if (!identical(a$culture_mode,"suspension")) return(a$live_per_cm2)
  if (identical(a$mode,"live_cells_ml")) return(a$dose)
  if (!is.null(a$live_per_unit) && !is.null(a$volume_per_vessel_ml))
    a$live_per_unit / a$volume_per_vessel_ml
}

# Keep the entered method and dose in the event. The allocations table
# indexes per-vessel amounts and keeps its existing two storage modes.
vessel_dose <- function(d,area=NULL) {
  if (identical(d$mode,"live_cells_cm2")) {
    if (identical(d$culture_mode,"suspension"))
      invalid("mode","Choose an adherent culture to use live cells/cm².")
    return(list(mode="live_cells",dose=if (!is.null(d$dose) && !is.null(area)) as.double(d$dose)*area))
  }
  if (!identical(d$mode,"live_cells_ml")) return(list(mode=d$mode,dose=d$dose))
  if (!identical(d$culture_mode,"suspension"))
    invalid("mode","Choose a suspension culture to use live cells/mL.")
  list(mode="live_cells",dose=if (!is.null(d$dose) && !is.null(d$volume_per_vessel_ml))
    as.double(d$dose)*d$volume_per_vessel_ml)
}

passage_amounts <- function(db,op,sources) {
  measured <- measurement(op)
  live <- measured$counts$live_cells
  if (length(live) && is.na(live)) live <- NULL
  concentration <- measured$counts$live_cells_ml
  if (length(concentration) && is.na(concentration)) concentration <- NULL
  if (isTRUE(op$viability_pct == 0)) concentration <- 0
  sampled <- op$consumed_ml %||% 0
  volume <- op$volume_ml
  available <- if (is.null(volume)) 1 else 1-sampled/volume
  parents <- sum(vapply(sources,`[[`,0,"harvested"))
  allocations <- lapply(seq_along(op$outputs),function(i) with_input_row({
    d <- op$outputs[[i]]
    vessel <- destination_vessel(db,d$vessel_id)
    area <- if (!identical(d$culture_mode,"suspension")) vessel$area_cm2
    target <- vessel_dose(d,area)
    amounts <- tryCatch(allocation_per_unit(target$mode,target$dose,parents,volume,live,area,concentration),
                        error=function(e) invalid("dose",conditionMessage(e)))
    a <- c(d,list(vessel=vessel$name,unit=vessel$unit),amounts)
    if (d$mode=="live_cells_cm2" && !is.null(d$dose)) {
      a$live_per_cm2 <- d$dose
      a$live_basis <- "target"
    }
    if (identical(d$culture_mode,"suspension")) {
      a$live_per_ml <- allocation_density(a)
      if (!is.null(a$live_per_ml) && !is.finite(a$live_per_ml)) invalid("dose","Live cells/mL exceeds the numeric range.")
      if (d$mode=="live_cells_ml" && !is.null(d$dose)) a$live_basis <- "target"
    }
    a
  },destination=i))
  # Include a stock in the same balance check without creating a culture or
  # counting the harvested vessels twice. Unknown contents stay unquantified.
  uses <- allocations
  if (!is.null(op$freeze)) {
    frozen <- tryCatch(allocation_per_unit("live_cells",op$freeze$cells_per_vial,parents,
      volume,live,NULL,concentration),error=function(e) invalid("cells_per_vial",conditionMessage(e)))
    frozen$quantity <- op$freeze$vials
    uses[[length(uses)+1L]] <- frozen
  }
  column <- function(name) vapply(uses,function(a) a[[name]] %||% NA_real_,0)
  totals <- tryCatch(allocation_totals(column("fraction_per_unit"),column("quantity"),available,column("ml_per_unit")),
                     error=function(e) invalid("outputs",conditionMessage(e)))
  if (available < 0) totals$shortfall <- "Counting volume exceeds the recorded suspension."
  else if (any(vapply(uses,function(a) identical(a$live_basis,"target"),TRUE))) {
    if (isTRUE(concentration == 0)) totals$shortfall <- "Targets exceed the measured live count of zero."
    else if (!is.null(totals$shortfall)) totals$shortfall <- "Targets exceed the available volume or live cell count."
  }
  c(list(parents=parents,measurement=measured,allocations=allocations),totals)
}

destination_fields <- function(d) d[intersect(names(destination$properties),names(d))]

# Keep a repeated initial condition as entered, but continue the source's
# original start and elapsed time instead of starting it twice.
resolve_passage_treatments <- function(outputs,inherited,previous=NULL) {
  ids <- vapply(inherited,`[[`,"","id")
  active_names <- vapply(inherited,`[[`,"","treatment")
  lapply(seq_along(outputs),function(i) {
    d <- outputs[[i]]
    ends <- unlist(d$end_treatment_ids,use.names=FALSE)
    if (anyDuplicated(ends) || !all(ends %in% ids))
      with_input_row(invalid("end_treatment_ids",
        "Choose each active source treatment only once. Check the selected source groups."),destination=i)
    d$end_treatment_ids <- if (length(ends)) as.list(sort(ends))
    old <- if (length(previous)) previous[[i]]
    # A later source rename must not clear an untouched destination's start.
    existing <- isTRUE(old$ongoing) && identical(old$treatment,d$treatment)
    if (!existing && isTRUE(d$ongoing) && d$treatment %in% active_names[!ids %in% ends]) d$ongoing <- NULL
    d
  })
}

# Resolve defaults once, always from the primary source. A recorded blank
# must stay blank when a later correction recalculates the allocations.
passage_outputs <- function(rows,source) {
  condition <- function(value,default) if (identical(value,"")) NULL else value %||% default
  lapply(seq_along(rows),function(i) with_input_row({
    d <- rows[[i]]
    d$medium <- condition(d$medium,source$current_medium)
    d$location <- condition(d$location,source$location)
    settings <- culture_settings(d,source$culture_mode %||% "adherent")
    d$culture_mode <- settings$culture_mode
    if (!is.null(d$clear_volume_per_vessel_ml)) {
      if (!isTRUE(d$clear_volume_per_vessel_ml) || !is.null(d$volume_per_vessel_ml))
        invalid("clear_volume_per_vessel_ml","To clear the volume, set the flag to true and omit the volume.")
      d$clear_volume_per_vessel_ml <- NULL
    } else if (d$culture_mode=="suspension" && identical(d$vessel_id,source$vessel_id)) {
      d$volume_per_vessel_ml <- d$volume_per_vessel_ml %||% source$volume_per_vessel_ml
    }
    destination_fields(d)
  },destination=i))
}

# Keep the original unit in the event. Schema 3 allocations store per-vessel targets.
allocation_target <- function(a) {
  if (a$mode=="ratio") list(mode="ratio",dose=a$dose) else list(mode="live_cells",dose=a$live_per_unit)
}

update_allocation <- function(db,child,a) {
  target <- allocation_target(a)
  execute(db,"UPDATE allocations SET quantity=?,mode=?,dose=?,fraction_per_unit=?,ml_per_unit=?,
    live_per_unit=?,live_per_cm2=? WHERE child_id=?",a$quantity,target$mode,target$dose,a$fraction_per_unit,
    a$ml_per_unit,a$live_per_unit,a$live_per_cm2,child)
}

split_remaining <- function(quantity,outputs,label,at) {
  remaining <- quantity-sum(vapply(outputs,`[[`,0,"quantity"))
  if (remaining<0) invalid("outputs",inventory_limit("split_group",label,at,quantity,quantity-remaining))
  if (!remaining && length(outputs)==1L) {
    action <- inventory_action("split_group",label,at)
    if (quantity==1L) invalid("outputs",sprintf("%s needs at least 2 vessels. Only 1 is available.",action))
    invalid("outputs",sprintf("%s would move all %d vessels to one group. Leave at least one in the source or add another destination.",
                              action,quantity))
  }
  remaining
}

plan_branch <- function(db,op) {
  kind <- op$kind
  if (!kind %in% branch_kinds) invalid("kind","Unsupported operation.")
  g <- group_snapshot(db,op$group_id)
  if (g$status!="active") cultr_error("CONFLICT",sprintf('Group "%s" has ended. Choose an active group.',g$label),"group_id")
  if (kind=="split_group") op <- normalize_regroup(op,g)
  check_time(db,g,op)
  changes <- list(source=g$label, quantity_before=g$quantity)
  versions <- list()
  warnings <- list()
  if (kind=="passage") {
    if (!is.null(g$passage) && !is.null(op$destination_passage))
      invalid("destination_passage","The parent passage is known. The destination uses the parent passage plus one.")
    g$destination_passage <- op$destination_passage
    sources <- c(list(list(group_id=g$id,harvested=op$harvested)),op$additional_pooled_sources)
    repeated <- anyDuplicated(vapply(sources,`[[`,"","group_id"))
    if (repeated) invalid("group_id",sprintf("Source %d repeats an earlier group. Choose each source only once.",repeated))
    for (i in seq_along(sources)) {
      s <- sources[[i]]
      parent <- if (i==1L) g else group_snapshot(db,s$group_id)
      if (parent$status!="active")
        cultr_error("INSUFFICIENT_QUANTITY",sprintf('Group "%s" has ended. Choose an active source.',parent$label),"harvested")
      if (s$harvested>parent$quantity)
        with_input_row(cultr_error("INSUFFICIENT_QUANTITY",inventory_limit(if (is.null(op$freeze)) kind else "freeze_passage",
          parent$label,op$occurred_at,parent$quantity,s$harvested),"harvested"),source=if (i>1L) s$group_id)
      if (i>1L) {
        mismatch <- if (is.null(g$passage) || is.null(parent$passage)) "Both groups need a known passage number."
          else if (!identical(parent$passage,g$passage)) sprintf("Their passage numbers differ (%d and %d).",g$passage,parent$passage)
          else if (g$cell_line_id!=parent$cell_line_id) "Choose groups with the same cell line."
          else if (g$vessel_id!=parent$vessel_id) "Choose groups with the same vessel type."
        if (!is.null(mismatch))
          invalid("additional_pooled_sources",sprintf('Cannot pool "%s" and "%s". %s',g$label,parent$label,mismatch))
        check_time(db,parent,op)
      }
      versions[[parent$id]] <- parent$revision
      sources[[i]] <- c(s,list(label=parent$label,remaining=parent$quantity-s$harvested,
                               culture_mode=parent$culture_mode))
    }
    rename <- retained_name_change(db,g,op,sources[[1]]$remaining)
    eligible <- c(exhausted_source_ids(sources),if (!is.null(rename)) g$id)
    check_labels(db,op$outputs,eligible,names(versions))
    resolved <- op
    inherited <- passage_treatments(db,sources)
    resolved$outputs <- resolve_passage_treatments(passage_outputs(op$outputs,g),inherited)
    changes <- c(list(sources=sources,destination_passage=passage_for_destination(g)),
                 passage_amounts(db,resolved,sources))
    changes$inherit_treatments <- TRUE
    if (length(inherited)) changes$inherited_treatments <- inherited
    changes$rename <- rename
    warnings <- c(allocation_warnings(changes),pool_mode_warning(sources))
    if (!is.null(op$freeze)) {
      validate_stock(db,op$freeze)
      changes$stock_culture_mode <- g$culture_mode
      if (is.null(op$freeze$label)) warnings <- c(warnings,list("Missing stock label"))
    }
  } else if (kind=="split_group") {
    if (length(op$outputs)) check_labels(db,op$outputs)
    remaining <- split_remaining(g$quantity,op$outputs,g$label,op$occurred_at)
    changes$rename <- retained_name_change(db,g,op,remaining)
    changes <- c(changes,list(remaining=remaining, successors=op$outputs,episode_id=g$episode_id))
  }
  list(operation=op,expected_revision=g$revision,changes=changes,versions=versions,warnings=warnings)
}

consume_parent <- function(db,id,n) {
  execute(db,"UPDATE culture_groups SET quantity=quantity-?,status=CASE WHEN quantity=? THEN 'ended' ELSE 'active' END,
    revision=revision+1 WHERE id=?",n,n,id)
}

insert_branch_destination <- function(db,event,detail,template,i,child=new_id(db)) {
  d <- detail$operation$outputs[[i]]
  seeding <- detail$operation$kind=="passage"
  episode <- template$episode_id
  if (seeding) {
    episode <- new_id(db)
    passage <- passage_for_destination(template)
    insert_episode(db,episode,template$cell_line_id,detail$operation$occurred_at,passage,
      if (!is.null(template$passage)) "Parent passage + 1" else if (!is.null(passage)) "Reported at passage")
    group <- d
  } else {
    # A split keeps the source conditions, including the most recent medium.
    group <- template
    group$label <- d$label
    group$quantity <- d$quantity
    group$medium <- template$current_medium
  }
  insert_culture_group(db,child,episode,group)
  # The inherit_group_passage trigger copies a corrected passage when the
  # split relation is inserted, including an explicit unknown.
  sources <- detail$changes$sources %||% list(list(group_id=template$id))
  for (s in sources) execute(db,"INSERT INTO group_relations VALUES (?,?,?,?)",event,s$group_id,child,
                             if(seeding) "passage" else "split")
  if (seeding) {
    a <- detail$changes$allocations[[i]]
    target <- allocation_target(a)
    execute(db,"INSERT INTO allocations VALUES (?,?,?,?,?,?,?,?,?,?)",detail$suspension_id,child,event,d$quantity,target$mode,target$dose,
            a$fraction_per_unit,a$ml_per_unit,a$live_per_unit,a$live_per_cm2)
  }
  list(group_id=child,label=d$label,quantity=d$quantity)
}

apply_branch <- function(db,plan,ctx,now) {
  op <- plan$operation
  kind <- op$kind
  changes <- plan$changes
  suspension_id <- NULL
  template <- group_snapshot(db,op$group_id)
  sources <- changes$sources %||% list(list(group_id=template$id))
  source_id <- template$id
  event <- insert_event(db,source_id,op,template$quantity,plan$expected_revision,ctx,now)
  if (kind=="passage") {
    # History reads the corrected starts at the transfer boundary.
    changes$inherited_treatments <- NULL
    template$destination_passage <- op$destination_passage
    suspension_id <- new_id(db)
    op$outputs <- lapply(changes$allocations,destination_fields)
    conditions <- template[intersect(c("cell_line_id","passage","destination_passage","current_medium","location",
                                       "vessel_id","culture_mode","volume_per_vessel_ml"),names(template))]
    execute(db,"INSERT INTO suspensions VALUES (?,?,?,?)",suspension_id,event,changes$parents,json(conditions))
    for (s in sources) {
      execute(db,"INSERT INTO suspension_sources VALUES (?,?,?)",suspension_id,s$group_id,s$harvested)
      consume_parent(db,s$group_id,s$harvested)
    }
  } else consume_parent(db,source_id,template$quantity-changes$remaining)
  # The old name must be free before inserting an inheriting destination.
  if (!is.null(changes$rename))
    execute(db,"UPDATE culture_groups SET label=? WHERE id=?",changes$rename$replacement,source_id)

  detail <- list(operation=op,changes=changes,suspension_id=suspension_id)
  if (!is.null(op$freeze)) detail$stock_id <- insert_stock(db,event,op$freeze,template$culture_mode)
  detail$children <- lapply(seq_along(op$outputs),function(i) insert_branch_destination(db,event,detail,template,i))
  if (isTRUE(changes$rename$transferred)) {
    labels <- vapply(detail$children,`[[`,"","label")
    pos <- match(label_keys(changes$rename$previous),label_keys(labels))
    detail$changes$rename$recipient_id <- detail$children[[pos]]$group_id
  }
  execute(db,"INSERT INTO event_details VALUES (?,?)",event,json(detail))
  result <- list(kind=kind,entity_id=source_id,event_id=event,children=detail$children,suspension_id=suspension_id)
  result$stock_id <- detail$stock_id
  result$retained_label <- changes$rename$replacement
  result
}
