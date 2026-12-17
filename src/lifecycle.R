lifecycle_kinds <- c("freeze", "thaw", "harvest_cells", "harvest_supernatant", "end", "correct")

stock_select <- "SELECT s.*, e.group_id AS source_group_id, g.label AS source_label,
  e.occurred_at AS frozen_at, p.cell_line_id, l.name AS cell_line,
  coalesce(json_extract(d.detail_json,'$.operation.freezing_medium'),
           json_extract(d.detail_json,'$.operation.freeze.freezing_medium')) AS freezing_medium,
  coalesce(json_extract(d.detail_json,'$.operation.volume_per_vial_ml'),
           json_extract(d.detail_json,'$.operation.freeze.volume_per_vial_ml')) AS volume_per_vial_ml,
  CASE WHEN sus.id IS NULL THEN p.passage ELSE json_extract(sus.template_json,'$.passage') END AS passage
  FROM frozen_stocks s JOIN events e ON e.id=s.freeze_event_id
  LEFT JOIN event_details d ON d.event_id=e.id
  LEFT JOIN suspensions sus ON sus.event_id=e.id
  JOIN culture_groups g ON g.id=e.group_id JOIN group_episodes p ON p.group_id=g.id
  JOIN cell_lines l ON l.id=p.cell_line_id"

validate_vial_contents <- function(op) {
  if (xor(is.null(op$wells_per_vial),is.null(op$confluence_pct)))
    invalid("wells_per_vial","Enter both well equivalents and confluence.")
  if (!is.null(op$cells_per_vial) && !is.null(op$wells_per_vial))
    invalid("cells_per_vial","Choose either a cell count or well equivalents with confluence.")
}

check_stock_label <- function(db,label,event=NULL,field="label") {
  if (!is.null(label) && nrow(query(db,
      "SELECT 1 FROM frozen_stocks WHERE label=? AND freeze_event_id IS NOT ?",label,event)))
    invalid(field,sprintf('Frozen stock "%s" already exists. Choose a different label.',label))
}

validate_stock <- function(db,stock,event=NULL) {
  validate_vial_contents(stock)
  check_stock_label(db,stock$label,event)
}

stock_description <- function(stock) {
  if (!is.null(stock$label)) return(sprintf('stock "%s"',stock$label))
  sprintf('stock from "%s" (%s)',stock$source_label,local_time(stock$frozen_at,display_zone(),disambiguate=TRUE))
}

insert_stock <- function(db,event,stock,culture_mode) {
  id <- new_id(db)
  execute(db,"INSERT INTO frozen_stocks (id,freeze_event_id,label,storage_location,initial_vials,remaining_vials,
    revision,cells_per_vial,wells_per_vial,confluence_pct,culture_mode) VALUES (?,?,?,?,?,?,1,?,?,?,?)",
    id,event,stock$label,stock$storage_location,stock$vials,stock$vials,
    stock$cells_per_vial,stock$wells_per_vial,stock$confluence_pct,culture_mode)
  id
}

plan_thaw <- function(db, op) {
  if (is.null(op$stock_id)) {
    if (is.null(op$cell_line_id) || !nrow(query(db, "SELECT 1 FROM cell_lines WHERE id=?", op$cell_line_id)))
      invalid("cell_line_id", "Choose a registered cell line for the external vials.")
    origin <- list(source_type="external", source=op$external_source, cell_line_id=op$cell_line_id,
                   passage=op$passage, passage_source=if (!is.null(op$passage)) "Reported at external thaw")
    revision <- 0L
  } else {
    if (!is.null(op$external_source) || !is.null(op$cell_line_id) || !is.null(op$passage))
      invalid("stock_id", "Cell line and passage for a registered stock come from its freeze record.")
    rows <- records(query(db, paste(stock_select, "WHERE s.id=?"), op$stock_id))
    if (!length(rows)) cultr_error("NOT_FOUND", "Frozen stock not found. Refresh the list and choose a stock.", "stock_id")
    stock <- rows[[1]]
    if (op$vials > stock$remaining_vials)
      cultr_error("INSUFFICIENT_QUANTITY",sprintf("%s has %s available from %s. You entered %d.",
        inventory_action("thaw",op$label,op$occurred_at),vial_count(stock$remaining_vials),stock_description(stock),op$vials),"vials")
    check_stock_time(db,stock$id,op$label,op$occurred_at)
    origin <- list(source_type="registered", source=stock$source_label, source_group_id=stock$source_group_id,
                   cell_line_id=stock$cell_line_id, stock_label=stock$label, passage=stock$passage,
                   passage_source=if (!is.null(stock$passage)) "Passage at freezing",
                   vials_before=stock$remaining_vials, vials_after=stock$remaining_vials - op$vials)
    revision <- stock$revision
  }
  check_labels(db, list(op))
  vessel <- destination_vessel(db,op$vessel_id)
  # Frozen stocks retain the mode at Freeze. The vial and counting volumes
  # never describe the new culture's medium volume.
  settings <- culture_settings(op,if (is.null(op$stock_id)) "adherent" else stock$culture_mode)
  op$culture_mode <- settings$culture_mode
  changes <- c(origin, list(vials_used=op$vials, destination=op$label, occupied_units=op$quantity,
                            quantity_unit=vessel$unit),settings)
  changes$cells_per_vial <- op$cells_per_vial
  changes$measurement <- measurement(op)
  list(operation=op, expected_revision=revision, changes=changes)
}

plan_lifecycle <- function(db, op, draft_id=NULL) {
  if (op$kind == "thaw") return(plan_thaw(db, op))
  group <- group_snapshot(db, op$group_id)
  if (op$kind == "correct") return(plan_correction(db, op, group, draft_id))
  if (group$status != "active")
    cultr_error("CONFLICT",sprintf('Group "%s" has ended. Choose an active group.',group$label),"group_id")
  check_time(db,group,op,structural=op$kind!="harvest_supernatant")
  if (op$quantity > group$quantity)
    cultr_error("INSUFFICIENT_QUANTITY",inventory_limit(op$kind,group$label,op$occurred_at,group$quantity,op$quantity),"quantity")
  remaining <- if (op$kind == "harvest_supernatant") group$quantity else group$quantity - op$quantity
  changes <- list(source = group$label, quantity_before = group$quantity,
                  affected_units = op$quantity, quantity_after = remaining, status_after = if (remaining) "active" else "ended")
  if (op$kind == "freeze") {
    validate_stock(db,op)
    changes$stock_culture_mode <- group$culture_mode
    changes$measurement <- measurement(op)
    changes <- c(changes, list(stock_label = op$label, vials_frozen = op$vials, storage_location = op$storage_location),
                 op[intersect(names(c(freezing_fields,vial_fields)), names(op))])
  }
  if (op$kind %in% harvest_kinds) {
    if (is.null(op$volume_ml)) op$display_volume_unit <- NULL
    changes <- c(changes, list(sample=op$label,volume_ml=op$volume_ml,display_volume_unit=op$display_volume_unit))
  }
  warnings <- if (op$kind == "freeze" && is.null(op$label)) list("Missing stock label")
  list(operation = op, expected_revision = group$revision, changes = changes, warnings=warnings)
}

apply_lifecycle <- function(db, plan, ctx, now) {
  op <- plan$operation
  changes <- plan$changes
  kind <- op$kind
  group_id <- op$group_id
  stock_id <- op$stock_id
  sample_id <- NULL
  children <- list()
  if (kind == "thaw") {
    group_id <- new_id(db)
    episode <- new_id(db)
    insert_episode(db, episode, changes$cell_line_id,
            op$occurred_at, changes$passage, changes$passage_source)
    execute(db, "INSERT INTO culture_groups VALUES (?,?,?,?,?,?,?,?,'active',1,?,?)", group_id, episode, op$label,
            op$vessel_id, op$quantity, op$medium, op$treatment, op$location,
            op$culture_mode,op$volume_per_vessel_ml)
    children <- list(list(group_id = group_id, label = op$label, quantity = op$quantity))
  }
  quantity_before <- require_group(db, group_id)$quantity
  revision <- if (kind=="thaw") 0L else plan$expected_revision
  event <- insert_event(db,group_id,op,quantity_before,revision,ctx,now)
  if (kind == "thaw") {
    if (!is.null(stock_id)) {
      execute(db, "UPDATE frozen_stocks SET remaining_vials=?, revision=revision+1 WHERE id=?", changes$vials_after, stock_id)
      execute(db, "INSERT INTO thaw_draws VALUES (?,?,?,?,?)", event, stock_id, op$vials, changes$vials_before, group_id)
      # A stock taken during a pooled Passage shares every source of that event.
      execute(db,"INSERT INTO group_relations
        SELECT ?,coalesce(ss.group_id,?),?,'thaw' FROM frozen_stocks f
        LEFT JOIN suspensions s ON s.event_id=f.freeze_event_id
        LEFT JOIN suspension_sources ss ON ss.suspension_id=s.id WHERE f.id=?",
        event,changes$source_group_id,group_id,stock_id)
    }
  } else if (kind=="correct") {
    bump_edit_revisions(db,group_id,changes$impact)
  } else if (kind=="harvest_supernatant") {
    execute(db, "UPDATE culture_groups SET revision=revision+1 WHERE id=?", group_id)
  } else consume_parent(db, group_id, op$quantity)

  if (kind == "freeze") stock_id <- insert_stock(db,event,op,changes$stock_culture_mode)
  if (kind %in% c("harvest_cells", "harvest_supernatant")) {
    sample_id <- new_id(db)
    execute(db, "INSERT INTO harvest_samples VALUES (?,?,?,?,?,?)", sample_id, event, op$label,
            if (kind == "harvest_cells") "cells" else "supernatant", op$quantity, op$volume_ml)
  }
  if (kind == "correct") {
    apply_correction(db, changes, group_id)
    for (impact in changes$impact)
      execute(db,"INSERT OR IGNORE INTO correction_groups VALUES (?,?)",event,impact$group_id)
    execute(db, "INSERT INTO event_corrections(correction_event_id,target_event_id,field,before_json,after_json,reason)
                 VALUES (?,?,?,?,?,?)", event, op$event_id, op$field, json(changes$previous), json(changes$replacement), op$reason)
  }
  details <- list(operation = op, changes = changes, stock_id = stock_id, sample_id = sample_id, children = children)
  execute(db, "INSERT INTO event_details VALUES (?,?)", event, json(details))
  list(kind = kind, entity_id = group_id, event_id = event, stock_id = stock_id, sample_id = sample_id, children = children)
}
