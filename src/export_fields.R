# Project only known scalar fields. Never copy an operation, audit snapshot,
# or arbitrary nested object into a file, even when every option is enabled.
export_scalars <- function(row, keys) {
  values <- row[intersect(keys,names(row))]
  Filter(function(x) is.null(x) || (is.atomic(x) && length(x)==1L),values)
}

export_linked_plans <- function(db, ids, fields) {
  if (!fields$plans || !length(ids)) return(list())
  items <- plan_records(query(db,paste(plan_select,"
    WHERE i.status='completed' AND i.kind!='task' AND i.event_id IN (SELECT value FROM json_each(?))"),
    json(as.list(ids))))
  if (!length(items)) return(list())

  # A planned vessel may differ from every recorded vessel in scope.
  vessel_ids <- unique(unlist(lapply(items,function(i)
    c(i$amounts$vessel_id,lapply(i$amounts$outputs,`[[`,"vessel_id"))),use.names=FALSE))
  refs <- query(db,"SELECT id,name AS vessel,unit AS quantity_unit FROM vessels
    WHERE id IN (SELECT value FROM json_each(?))",json(as.list(vessel_ids)))
  vessels <- stats::setNames(records(refs),refs$id)
  amounts <- function(a,keys) {
    if (is.null(a)) return(NULL)
    if (!fields$treatment) keys <- setdiff(keys,c("treatment","ongoing"))
    out <- export_scalars(a,keys)
    if (!is.null(out$vessel_id)) out <- c(out,export_scalars(vessels[[out$vessel_id]],
      c("vessel","quantity_unit")))
    out
  }
  items <- stats::setNames(items,vapply(items,`[[`,"","event_id"))
  lapply(items,function(i) {
    item <- export_scalars(i,c("id","plan_id","plan_name","event_id","group_id","kind",
      "day","time","status","completed_at"))
    if (fields$notes && (i$kind!="treat" || fields$treatment)) item$notes <- i$notes
    if (length(i$destinations)) item$destinations <- lapply(i$destinations,
      export_scalars,keys=c("planned_id","label"))
    item$amounts <- amounts(i$amounts,names(plan_amount_fields[[i$kind]]))
    if (i$kind=="passage" && length(i$amounts$outputs))
      item$amounts$outputs <- lapply(i$amounts$outputs,amounts,keys=names(plan_output_fields))
    item
  })
}

# Quantity edits from MCP refer to positions. The first subsequent
# destination edit preserves the IDs in that order, even after a row is removed.
export_destination_rows <- function(db,ids,fields) {
  if (!fields$corrections || !length(ids)) return(list())
  rows <- query(db,"SELECT q.correction_event_id AS id,(
      SELECT d.before_json FROM event_corrections d
      WHERE d.target_event_id=q.target_event_id AND d.field='destinations' AND d.seq>q.seq
      ORDER BY d.seq LIMIT 1) AS snapshot
    FROM event_corrections q WHERE q.field='destination_quantities'
    AND q.correction_event_id IN (SELECT value FROM json_each(?))",json(as.list(ids)))
  keep <- !is.na(rows$snapshot)
  stats::setNames(lapply(rows$snapshot[keep],decode),rows$id[keep])
}

export_passage_stock <- function(stock,fields) {
  if (is.null(stock)) return(NULL)
  keys <- names(stock_fields)
  if (!fields$storage) keys <- setdiff(keys,"storage_location")
  export_scalars(stock,keys)
}

export_correction <- function(ch, events, group_ids, fields, destination_rows=NULL) {
  if (!fields$corrections || !ch$field %in% c(names(edit_labels),"remaining")) return(NULL)
  field <- ch$field
  if ((field=="note" && !fields$notes) || (field=="performed_by" && !fields$operator) ||
      (field %in% c("treatment","initial_treatment","ongoing") && !fields$treatment) ||
      (field %in% c("location","storage_location") && !fields$storage)) return(NULL)
  target <- events[[ch$target_event_id]]
  if (is.null(target)) return(NULL)
  out <- export_scalars(ch,c("target_event_id","field","reason","previous_unit","replacement_unit"))
  if (field=="destinations") {
    keep <- c("group_id","label","vessel_id","quantity","mode","dose","medium",names(culture_fields),
              if (fields$storage) "location",if (fields$treatment) c("treatment","ongoing"))
    visible <- function(rows) lapply(Filter(function(x) x$group_id %in% group_ids,rows),function(x) {
      result <- export_scalars(x,keep)
      if (fields$treatment) result$end_treatment_ids <- x$end_treatment_ids
      result
    })
    out$previous <- visible(ch$previous)
    out$replacement <- visible(ch$replacement)
    if (identical(out$previous,out$replacement)) return(NULL)
  } else if (field=="freeze") {
    out["previous"] <- list(export_passage_stock(ch$previous,fields))
    out["replacement"] <- list(export_passage_stock(ch$replacement,fields))
    if (identical(out$previous,out$replacement)) return(NULL)
  } else if (field=="measurement") {
    out["previous"] <- list(export_measurement(list(input=ch$previous)))
    out["replacement"] <- list(export_measurement(list(input=ch$replacement)))
  } else if (field %in% c("source_quantities","destination_quantities")) {
    # Positions refer to the original transfer. Resolve IDs before filtering
    # either side, then suppress the entire edit if only a sibling changed.
    rows <- if (field=="source_quantities") target$details$changes$sources else
      destination_rows %||% target$details$children
    ids <- vapply(rows,`[[`,"","group_id")
    at <- which(ids %in% group_ids & seq_along(ids)<=min(length(ch$previous),length(ch$replacement)))
    quantities <- function(x) lapply(at,function(i)
      list(group_id=ids[[i]],quantity=x[[i]]$quantity))
    out$previous <- quantities(ch$previous)
    out$replacement <- quantities(ch$replacement)
    if (field=="source_quantities") {
      # A boundary passage can include the pool without the source groups.
      # Its harvested total still determines the selected destination's dose.
      total <- function(x) sum(vapply(x,`[[`,numeric(1),"quantity"))
      out$previous_harvested <- total(ch$previous)
      out$replacement_harvested <- total(ch$replacement)
    }
    if (identical(out$previous,out$replacement) &&
        identical(out$previous_harvested,out$replacement_harvested)) return(NULL)
  } else if (field=="vial_contents") {
    out["previous"] <- list(export_scalars(ch$previous,names(vial_fields)))
    out["replacement"] <- list(export_scalars(ch$replacement,names(vial_fields)))
  } else out <- c(out,export_scalars(ch,c("previous","replacement")))
  out
}

export_measurement <- function(m) {
  input <- export_scalars(m$input,names(counter_fields))
  if (!length(input)) return(NULL)
  out <- c(input,export_scalars(m,c("concentration_unit","formula_version")))
  out$volume_unit <- "mL"
  out$counts <- export_scalars(m$counts,c("live_cells_ml","total_cells_ml","dead_cells_ml",
    "live_cells","total_cells","dead_cells"))
  out
}

export_conditions <- function(group,fields) {
  out <- export_scalars(group,c("medium",names(culture_fields)))
  if (fields$treatment) out$treatment <- group$treatment
  if (fields$storage) out$location <- group$location
  out
}

export_transfer <- function(e, groups, group_ids, fields) {
  d <- e$details
  ch <- d$changes
  out <- list()
  passage <- e$kind=="passage"
  if (passage) {
    out$harvested <- ch$parents
    out$sources <- lapply(Filter(function(s) s$group_id %in% group_ids,ch$sources),
      export_scalars,keys=c("group_id","harvested","remaining"))
    out$measurement <- export_measurement(ch$measurement)
    out$suspension_id <- d$suspension_id
    out$stock_id <- d$stock_id
    out$freeze <- export_passage_stock(d$operation$freeze,fields)
  } else out$remaining <- ch$remaining
  # A boundary Passage can seed a selected group from an out-of-scope parent.
  if (!is.null(ch$rename) && e$group_id %in% group_ids)
    out$rename <- export_scalars(ch$rename,c("previous","replacement"))
  indices <- which(vapply(d$children,function(child) child$group_id %in% group_ids,TRUE))
  out$destinations <- lapply(indices,function(i) {
    child <- d$children[[i]]
    group <- groups[[child$group_id]]
    dest <- list(group_id=child$group_id,quantity=child$quantity,quantity_unit=group$quantity_unit)
    if (!passage) {
      if (fields$storage) dest$location <- group$location
      return(dest)
    }
    a <- ch$allocations[[i]]
    if (fields$treatment && isTRUE(a$ongoing)) dest$ongoing <- TRUE
    if (fields$treatment) dest$end_treatment_ids <- a$end_treatment_ids
    amounts <- export_scalars(a,c("mode","dose","fraction_per_unit","ml_per_unit","live_per_unit","live_per_cm2"))
    if (identical(a$culture_mode,"suspension")) amounts$live_per_ml <- allocation_density(a)
    if (!is.null(a$dose)) amounts$live_basis <- if (a$mode=="ratio") "from_count" else "target"
    c(dest,export_conditions(group,fields),amounts)
  })
  out
}

# Input follows History order, with effective observation and note values.
# Keep that order so date-only entries never need a synthetic performed time.
export_records <- function(db, events, group_ids, fields) {
  ids <- vapply(events,`[[`,"","id")
  by_id <- stats::setNames(events,ids)
  if (fields$treatment) {
    passages <- vapply(events,function(e) e$kind=="passage" && !isTRUE(e$rename_only),TRUE)
    inherited <- passage_inheritance(db,ids[passages])
  }
  plans <- export_linked_plans(db,ids,fields)
  destination_rows <- export_destination_rows(db,ids,fields)
  # A transfer at the boundary can have an owner outside the selected paths.
  owners <- vapply(events,`[[`,"","group_id")
  meta <- query(db,"SELECT g.id,g.medium,g.treatment,g.location,g.culture_mode,g.volume_per_vessel_ml,v.unit AS quantity_unit
    FROM culture_groups g JOIN vessels v ON v.id=g.vessel_id
    WHERE g.id IN (SELECT value FROM json_each(?))",json(as.list(unique(c(group_ids,owners)))))
  groups <- records(meta)
  names(groups) <- meta$id
  # A later label edit updates frozen stock, but not older draw descriptions.
  stocks <- query(db,"SELECT id,label FROM frozen_stocks WHERE id IN (
    SELECT stock_id FROM thaw_draws WHERE event_id IN (SELECT value FROM json_each(?)))",json(as.list(ids)))
  stocks <- stats::setNames(records(stocks),stocks$id)

  rows <- lapply(events,function(e) {
    kind <- e$kind
    d <- e$details
    op <- d$operation
    ch <- d$changes
    group <- groups[[e$group_id]]
    out <- export_scalars(e,c("id","kind","group_id","occurred_at","recorded_at"))
    out$applies_to <- e$applies_to
    if (fields$operator) out$performed_by <- e$performed_by
    if (isTRUE(e$rename_only))
      return(c(out,list(rename_only=TRUE,rename=ch$rename,remaining=ch$remaining,quantity_unit=group$quantity_unit)))
    if (kind=="correct") {
      edit <- export_correction(ch,by_id,group_ids,fields,destination_rows[[e$id]])
      if (is.null(edit)) return(NULL)
      return(c(out,edit))
    }
    if (fields$notes) out$note <- e$note
    out$linked_plan <- plans[[e$id]]
    out$target_quantity <- e$target_quantity
    out$quantity_unit <- group$quantity_unit
    if (kind %in% c("register_group","thaw")) out <- c(out,export_conditions(group,fields))
    if (kind=="register_group" && length(seed <- registration_seed(d,group$culture_mode))) {
      out <- c(out,seed)
      out$live_basis <- "recorded"
    }
    if (kind=="observe") out <- c(out,export_scalars(e,
      c("confluence_pct","live_cells_ml","viability_pct","volume_per_vessel_ml","total_live_cells")))
    if (!is.null(e$stock_culture_mode)) out$stock_culture_mode <- e$stock_culture_mode
    if (kind=="feed") {
      out["medium"] <- list(e$medium)
      out$washed <- isTRUE(op$washed)
    }
    if (kind=="treat" && fields$treatment) {
      out$treatment <- op$treatment
      out$ongoing <- isTRUE(op$ongoing)
    }
    if (kind=="end_treatment" && fields$treatment) {
      out$treatment <- ch$treatment
      out$treatment_ids <- op$treatment_ids
    }
    if (kind %in% branch_kinds) out <- c(out,export_transfer(e,groups,group_ids,fields))
    if (fields$treatment && kind=="passage" && length(out$destinations))
      out$inherited_treatments <- inherited[[e$id]]
    if (kind %in% c("freeze","thaw",harvest_kinds,"end")) {
      out$quantity <- op$quantity
      out$quantity_after <- ch$quantity_after
    }
    if (kind %in% c("freeze","thaw")) {
      out$stock_id <- d$stock_id
      out$vials <- op$vials
      out$measurement <- export_measurement(ch$measurement)
    }
    if (kind=="freeze") {
      out$stock_label <- op$label
      if (fields$storage) out$storage_location <- op$storage_location
      out <- c(out,export_scalars(op,names(c(freezing_fields,vial_fields))))
    }
    if (kind=="thaw") {
      out$source_type <- ch$source_type
      if (!is.null(d$stock_id)) out$stock_label <- stocks[[d$stock_id]]$label
      out$external_source <- op$external_source
      out <- c(out,export_scalars(op,"cells_per_vial"))
    }
    if (kind %in% harvest_kinds) {
      out$sample_id <- d$sample_id
      out$sample_label <- op$label
      out <- c(out,export_scalars(op,c("volume_ml","display_volume_unit")))
    }
    out
  })
  unname(Filter(Negate(is.null),rows))
}

export_field_definitions <- function() list(
  target_quantity="Vessels in the owning group at entry, before any removal.",
  quantity="Vessels affected or created, in quantity_unit. quantity_after and remaining count vessels left in the source.",
  medium="Initial medium at registration, thaw or seeding, or medium recorded at a feed. An unknown feed medium does not replace the last known one.",
  washed="Whether a wash was recorded with this feed.",
  treatment="Initial condition or dated treatment. For ongoing entries, treatment_ids on end_treatment references the Passage destination group ID or the Treat event ID. Repeated entries are distinct.",
  inherited_treatments="Source treatments continue except for each destination's end_treatment_ids. Each id and occurred_at refer to the original start, which may precede the selected history.",
  confluence_pct="Confluence as a percentage from 0 to 100. A freeze can record confluence with well equivalents.",
  culture_mode="Adherent or suspension at group setup. The stock_culture_mode field records the mode at Freeze.",
  live_cells_ml="Live cells per mL. An observation is independent of a transfer counter reading.",
  viability_pct="Optional viability percentage for a suspension observation. The recorded concentration already counts live cells.",
  volume_per_vessel_ml="Medium volume per vessel in mL. Group defaults and observation values are separate.",
  total_live_cells="Observation concentration times volume per vessel times target_quantity. Missing volume leaves the total unknown.",
  seed_live_per_cm2="Initial live cells per cm² entered at registration.",
  seed_live_per_ml="Initial live cells per mL entered at registration.",
  seed_live_per_unit="Live cells per vessel entered at registration, including an explicit zero.",
  sources="Source groups in scope. harvested counts vessels used. The passage total and correction totals previous_harvested and replacement_harvested cover the entire pool.",
  destinations="Groups created by the event within scope. A split continues the episode. Destinations of one passage share a suspension_id.",
  rename="The group identified by group_id changed its label from previous to replacement. For passage, see that group's remaining quantity in sources. For split_group, if remaining equals target_quantity, only the label changed.",
  rename_only="Only a source label change applies to the selected branch. The recorded kind and ID identify the original transfer. Its other destinations and notes are omitted.",
  measurement="Recorded counter inputs. concentration is live or total cells/mL per count_mode. viability_pct is percent. uncorrected_dilution is a multiplier. consumed_ml is the volume used for counting.",
  counts="Derived live, total and dead counts. Names ending in _cells_ml use cells/mL and _cells cover the full suspension. At Passage, 'Total source' is the measured live count for the whole harvest before allocation (measurement.counts.live_cells).",
  dose="In ratio mode, the denominator r in a 1 to r split. In live_cells mode, target live cells per vessel. In live_cells_cm2 mode, target live cells per cm². In live_cells_ml mode, target live cells per mL.",
  live_basis="recorded means entered at registration, target means intended dose, from_count means derived from a count when available.",
  live_per_unit="Live cells per destination vessel. live_per_cm2 is the adherent seeding density. live_per_ml is the suspension seeding density. fraction_per_unit and ml_per_unit are the derived pool fraction and mL per vessel.",
  volume_ml="Recorded suspension or collected volume in mL. Display units such as uL (microliters) do not rescale stored mL or correction values.",
  vials="Vials frozen or used at thaw. A freeze can record well equivalents (wells_per_vial) with confluence_pct.",
  cells_per_vial="Cells per vial recorded at freezing or read from the vial label at thaw. A measurement of the full suspension is recorded separately.",
  freezing_medium="Medium recorded for frozen vials, independent of the culture medium.",
  volume_per_vial_ml="Recorded volume of one frozen vial in mL, independent of the total suspension volume.",
  freeze="A frozen lot recorded during passage shares the passage's sources and measurement. Its label, vial count and contents describe the stock.",
  stock_id="Frozen lot identifier shared by its freeze or passage and registered thaws. External thaws have no managed stock ID. sample_id identifies a collected sample.",
  corrections="A correct record names the target_event_id and field, previous and replacement values and optional reason. A null replacement clears the field. The target already reflects the latest value.",
  linked_plan="Completed item linked directly by event_id. day and time are scheduled in the lab zone. amounts are planned values only. Planned volume uses volume_unit. Output positions match planned destinations, which may differ from recorded groups."
)
