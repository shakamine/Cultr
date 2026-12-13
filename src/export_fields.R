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
    if (i$kind %in% c("passage","seed_more") && length(i$amounts$outputs))
      item$amounts$outputs <- lapply(i$amounts$outputs,amounts,keys=c("quantity","vessel_id","mode","dose"))
    item
  })
}

export_correction <- function(ch, events, group_ids, fields) {
  if (!fields$corrections || !ch$field %in% names(edit_labels)) return(NULL)
  field <- ch$field
  if ((field=="note" && !fields$notes) || (field=="performed_by" && !fields$operator) ||
      (field=="treatment" && !fields$treatment) ||
      (field %in% c("location","storage_location") && !fields$storage)) return(NULL)
  target <- events[[ch$target_event_id]]
  if (is.null(target)) return(NULL)
  out <- export_scalars(ch,c("target_event_id","field","reason","previous_unit","replacement_unit"))
  if (field %in% c("source_quantities","destination_quantities")) {
    # Positions refer to the original transfer. Resolve IDs before filtering
    # either side, then suppress the entire edit if only a sibling changed.
    rows <- if (field=="source_quantities") target$details$changes$sources else target$details$children
    ids <- vapply(rows,`[[`,"","group_id")
    at <- which(ids %in% group_ids)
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
  input <- export_scalars(m$input,c("count_mode","concentration","volume_ml","viability_pct",
    "uncorrected_dilution","instrument","counted_at","consumed_ml"))
  if (!length(input)) return(NULL)
  out <- c(input,export_scalars(m,c("concentration_unit","formula_version")))
  out$volume_unit <- "mL"
  out$counts <- export_scalars(m$counts,c("live_cells_ml","total_cells_ml","dead_cells_ml",
    "live_cells","total_cells","dead_cells"))
  out
}

export_conditions <- function(group,fields) {
  out <- list(medium=group$medium)
  if (fields$treatment) out$treatment <- group$initial_treatment
  if (fields$storage) out$location <- group$location
  out
}

export_transfer <- function(e, groups, group_ids, fields) {
  d <- e$details
  ch <- d$changes
  out <- list()
  if (e$kind=="passage") {
    out$harvested <- ch$parents
    out$sources <- lapply(Filter(function(s) s$group_id %in% group_ids,ch$sources),
      export_scalars,keys=c("group_id","harvested","remaining","unit_id"))
    out$measurement <- export_measurement(ch$measurement)
  }
  seeded <- e$kind %in% c("passage","seed_more")
  if (seeded) out$suspension_id <- d$suspension_id else out$remaining <- ch$remaining
  indices <- which(vapply(d$children,function(child) child$group_id %in% group_ids,TRUE))
  out$destinations <- lapply(indices,function(i) {
    child <- d$children[[i]]
    group <- groups[[child$group_id]]
    dest <- list(group_id=child$group_id,quantity=child$quantity,quantity_unit=group$quantity_unit)
    if (!seeded) {
      if (fields$storage) dest$location <- group$location
      return(dest)
    }
    a <- ch$allocations[[i]]
    amounts <- export_scalars(a,c("mode","dose","fraction_per_unit","ml_per_unit","live_per_unit","live_per_cm2"))
    amounts$live_basis <- if (a$mode=="live_cells") "target" else "from_count"
    c(dest,export_conditions(group,fields),amounts)
  })
  out
}

# Input follows History order, with effective observation and note values.
# Keep that order so date-only entries never need a synthetic performed time.
export_records <- function(db, events, group_ids, fields) {
  ids <- vapply(events,`[[`,"","id")
  by_id <- stats::setNames(events,ids)
  plans <- export_linked_plans(db,ids,fields)
  # A transfer at the boundary can have an owner outside the selected paths.
  owners <- vapply(events,`[[`,"","group_id")
  meta <- query(db,"SELECT g.id,g.medium,g.treatment,g.location,v.unit AS quantity_unit
    FROM culture_groups g JOIN vessels v ON v.id=g.vessel_id
    WHERE g.id IN (SELECT value FROM json_each(?))",json(as.list(unique(c(group_ids,owners)))))
  groups <- records(meta)
  if (fields$treatment) groups <- inventory_conditions(db,groups)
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
    if (kind=="correct") {
      edit <- export_correction(ch,by_id,group_ids,fields)
      if (is.null(edit)) return(NULL)
      return(c(out,edit))
    }
    if (fields$notes) out$note <- e$note
    out$linked_plan <- plans[[e$id]]
    out$target_quantity <- e$target_quantity
    out$quantity_unit <- group$quantity_unit
    if (kind %in% c("register_group","thaw")) out <- c(out,export_conditions(group,fields))
    if (kind=="register_group" && !is.null(d$seed_live_per_unit)) {
      out$seed_live_per_unit <- d$seed_live_per_unit
      out$live_basis <- "recorded"
    }
    if (kind=="observe") out <- c(out,export_scalars(e,
      c("confluence_pct","value_basis","scope","sampled_quantity","method")))
    if (kind=="feed") out["medium"] <- list(e$medium)
    if (kind=="treat" && fields$treatment) out$treatment <- op$treatment
    if (kind %in% branch_kinds) out <- c(out,export_transfer(e,groups,group_ids,fields))
    if (kind %in% c("freeze","thaw",harvest_kinds,"end")) {
      out$quantity <- op$quantity
      out$quantity_after <- ch$quantity_after
    }
    if (kind %in% c("freeze","thaw")) {
      out$stock_id <- d$stock_id
      out$vials <- op$vials
    }
    if (kind=="freeze") {
      out$stock_label <- op$label
      if (fields$storage) out$storage_location <- op$storage_location
      out <- c(out,export_scalars(op,c("tracking",names(vial_fields))))
    }
    if (kind=="thaw") {
      out$source_type <- ch$source_type %||% "registered"
      if (!is.null(d$stock_id)) out$stock_label <- stocks[[d$stock_id]]$label
      out$external_source <- op$external_source
    }
    if (kind %in% harvest_kinds) {
      out$sample_id <- d$sample_id
      out$sample_label <- op$label
      out <- c(out,export_scalars(op,c("volume_ml","display_volume_unit")))
    }
    if (kind=="end") {
      out$disposition <- op$disposition
      out$end_reason <- op$reason
    }
    out
  })
  unname(Filter(Negate(is.null),rows))
}

export_field_definitions <- function() list(
  target_quantity="Vessels in the owning group at entry, before any removal. Additional seeding takes zero new source vessels.",
  quantity="Vessels affected or created, in quantity_unit. quantity_after and remaining count vessels left in the source.",
  medium="Initial medium at registration, thaw or seeding, or medium recorded at a feed. An unknown feed medium does not replace the last known one.",
  treatment="Initial condition at entry or a single dated Treat record. Repeated entries are distinct.",
  confluence_pct="Confluence as a percentage from 0 to 100. A freeze can record confluence with well equivalents.",
  scope="Observation of an individual vessel, a representative sample or a group estimate. sampled_quantity counts vessels observed when known.",
  value_basis="Measured observations use measured. Estimates use estimate. An estimate is still a source record.",
  seed_live_per_unit="Live cells per vessel entered at registration, including an explicit zero.",
  sources="Source groups in scope. harvested counts vessels used. The passage total and correction totals previous_harvested and replacement_harvested cover the entire pool.",
  destinations="Groups created by the event within scope. Split and Identify continue the episode. Passage and additional seeding share a suspension_id for the same pool.",
  measurement="Recorded counter inputs. concentration is live or total cells/mL per count_mode. viability_pct is percent. uncorrected_dilution is a multiplier. consumed_ml is the volume used for counting.",
  counts="Derived live, total and dead counts from the measurement. Names ending in _cells_ml use cells/mL and _cells use cells in the full suspension.",
  dose="In ratio mode, the denominator r in a 1 to r split. In live_cells mode, the target live cells per vessel.",
  live_basis="recorded means entered at registration, target means intended dose, from_count means derived from a count when available.",
  live_per_unit="Live cells per destination vessel. live_per_cm2 is derived cells per square centimeter. fraction_per_unit and ml_per_unit are the derived pool fraction and mL per vessel.",
  volume_ml="Recorded suspension or collected volume in mL. Display units such as uL (microliters) do not rescale stored mL or correction values.",
  vials="Vials frozen or used at thaw. Contents per vial are cells_per_vial or well equivalents (wells_per_vial) with confluence_pct.",
  stock_id="Frozen lot identifier shared by its freeze and registered thaws. External thaws have no managed stock ID. sample_id identifies a collected sample.",
  corrections="A correct record names the target_event_id and field, previous and replacement values and optional reason. A null replacement clears the field. The target already reflects the latest value.",
  linked_plan="Completed item linked directly by event_id. day and time are scheduled in the lab zone. amounts are planned values only. Planned volume uses volume_unit. Output positions match planned destinations, which may differ from recorded groups."
)
