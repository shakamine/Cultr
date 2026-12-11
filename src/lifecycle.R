lifecycle_kinds <- c("freeze", "thaw", "harvest_cells", "harvest_supernatant", "end", "correct")

stock_select <- "SELECT s.*, e.group_id AS source_group_id, g.label AS source_label,
  e.occurred_at AS frozen_at, p.cell_line_id, p.passage, l.name AS cell_line,
  u.id AS source_unit_id FROM frozen_stocks s JOIN events e ON e.id=s.freeze_event_id
  JOIN culture_groups g ON g.id=e.group_id JOIN episodes p ON p.id=g.episode_id
  JOIN cell_lines l ON l.id=p.cell_line_id LEFT JOIN identified_units u ON u.group_id=g.id"

plan_thaw <- function(db, op) {
  if (is.null(op$stock_id) == is.null(op$external_source))
    invalid("stock_id", "Select a frozen stock or supply an external vial source.")
  if (is.null(op$stock_id)) {
    if (is.null(op$cell_line_id) || !nrow(query(db, "SELECT 1 FROM cell_lines WHERE id=?", op$cell_line_id)))
      invalid("cell_line_id", "Choose a registered cell line for the external vials.")
    origin <- list(source_type="external", source=op$external_source, cell_line_id=op$cell_line_id,
                   passage=op$passage, passage_source=if (!is.null(op$passage)) "Reported at external thaw")
    revision <- 0L
  } else {
    if (!is.null(op$cell_line_id) || !is.null(op$passage))
      invalid("stock_id", "Cell line and passage for a registered stock come from its freeze record.")
    rows <- records(query(db, paste(stock_select, "WHERE s.id=?"), op$stock_id))
    if (!length(rows)) cultr_error("NOT_FOUND", "Unknown frozen stock.", "stock_id")
    stock <- rows[[1]]
    if (op$vials > stock$remaining_vials)
      cultr_error("INSUFFICIENT_QUANTITY", "Too few vials remain in this stock.", "vials")
    latest <- query(db, "SELECT max(e.occurred_at) AS at FROM thaw_draws t JOIN events e ON e.id=t.event_id
                         WHERE t.stock_id=?", stock$id)$at
    if (any(op$occurred_at < c(stock$frozen_at, latest), na.rm=TRUE))
      invalid("occurred_at", "Thaw precedes freezing or a recorded draw from this stock.")
    origin <- list(source_type="registered", source=stock$source_label, source_group_id=stock$source_group_id,
                   cell_line_id=stock$cell_line_id, stock_label=stock$label, passage=stock$passage,
                   passage_source=if (!is.null(stock$passage)) "Passage at freezing",
                   vials_before=stock$remaining_vials, vials_after=stock$remaining_vials - op$vials)
    revision <- stock$revision
  }
  check_labels(db, list(op))
  vessel <- records(query(db, "SELECT unit FROM vessels WHERE id=?", op$vessel_id))
  if (!length(vessel)) invalid("vessel_id", "Unknown vessel.")
  changes <- c(origin, list(vials_used=op$vials, destination=op$label, occupied_units=op$quantity,
                            quantity_unit=vessel[[1]]$unit))
  list(operation=op, expected_revision=revision, changes=changes)
}

plan_correction <- function(db, op, group) {
  rows <- records(query(db, "SELECT e.kind, e.effective_note, o.effective_pct FROM effective_events e
    LEFT JOIN effective_observations o ON o.event_id=e.id WHERE e.id=? AND e.group_id=?", op$event_id, group$id))
  if (!length(rows)) invalid("event_id", "Choose a record belonging to this group.")
  event <- rows[[1]]
  if (event$kind == "correct") invalid("event_id", "Apply a further correction to the original event.")
  if (op$field == "confluence_pct") {
    if (event$kind != "observe" || is.null(op$replacement_pct) || !is.null(op$replacement_note))
      invalid("replacement_pct", "Supply one replacement percentage for an observation.")
    before <- event$effective_pct
    after <- op$replacement_pct
  } else {
    if (is.null(op$replacement_note) || !is.null(op$replacement_pct)) invalid("replacement_note", "Supply one replacement note.")
    before <- event$effective_note
    after <- op$replacement_note
  }
  if (isTRUE(before == after)) invalid("field", "Replacement matches the current value.")
  changes <- list(target_event_id = op$event_id, target_kind = event$kind, field = op$field,
                  previous = before, replacement = after, reason = op$reason)
  list(operation = op, expected_revision = group$revision, changes = changes)
}

plan_lifecycle <- function(db, op) {
  if (op$kind == "thaw") return(plan_thaw(db, op))
  group <- group_snapshot(db, op$group_id)
  if (op$kind == "correct") return(plan_correction(db, op, group))
  if (group$status != "active") cultr_error("CONFLICT", "Group has ended.", "group_id")
  check_time(db, group, op$occurred_at)
  if (op$quantity > group$quantity) cultr_error("INSUFFICIENT_QUANTITY", "Too few source vessels remain.", "quantity")
  remaining <- if (op$kind == "harvest_supernatant") group$quantity else group$quantity - op$quantity
  changes <- list(source = group$label, source_unit_id = group$unit_id, quantity_before = group$quantity,
                  affected_units = op$quantity, quantity_after = remaining, status_after = if (remaining) "active" else "ended")
  if (op$kind == "freeze") {
    op$tracking <- op$tracking %||% "group"
    if (op$tracking == "individual" && op$vials != 1L) invalid("vials", "An individually labeled stock contains one vial.")
    if (nrow(query(db, "SELECT 1 FROM frozen_stocks WHERE label=?", op$label))) invalid("label", "Frozen stock label already exists.")
    changes <- c(changes, list(stock_label = op$label, vials_frozen = op$vials, storage_location = op$storage_location))
  }
  if (op$kind %in% c("harvest_cells", "harvest_supernatant")) {
    if (nrow(query(db, "SELECT 1 FROM harvest_samples WHERE label=?", op$label))) invalid("label", "Sample label already exists.")
    changes <- c(changes, list(sample = op$label, volume_ml = op$volume_ml))
  }
  list(operation = op, expected_revision = group$revision, changes = changes)
}

apply_lifecycle <- function(db, plan, ctx, now) {
  op <- plan$operation
  changes <- plan$changes
  kind <- op$kind
  group_id <- op$group_id
  event <- new_id(db)
  stock_id <- op$stock_id
  sample_id <- NULL
  children <- list()
  if (kind == "thaw") {
    group_id <- new_id(db)
    episode <- new_id(db)
    execute(db, "INSERT INTO episodes VALUES (?,?,?,NULL,'second',?,?)", episode, changes$cell_line_id,
            op$occurred_at, changes$passage, changes$passage_source)
    execute(db, "INSERT INTO culture_groups VALUES (?,?,?,?,?,?,?,?,'active',1)", group_id, episode, op$label,
            op$vessel_id, op$quantity, op$medium, op$treatment, op$location)
    children <- list(list(group_id = group_id, label = op$label, quantity = op$quantity))
  }
  quantity_before <- require_group(db, group_id)$quantity
  execute(db, "INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)", event, group_id, kind, op$occurred_at %||% now,
          now, "local_operator", ctx$channel, ctx$client, op$performed_by, quantity_before,
          if (kind == "thaw") 0L else plan$expected_revision, op$note, NULL)
  if (kind == "thaw") {
    if (!is.null(stock_id)) {
      execute(db, "UPDATE frozen_stocks SET remaining_vials=?, revision=revision+1 WHERE id=?", changes$vials_after, stock_id)
      execute(db, "INSERT INTO thaw_draws VALUES (?,?,?,?,?)", event, stock_id, op$vials, changes$vials_before, group_id)
      execute(db, "INSERT INTO group_relations VALUES (?,?,?,'thaw')", event, changes$source_group_id, group_id)
    }
  } else if (kind %in% c("correct", "harvest_supernatant")) {
    execute(db, "UPDATE culture_groups SET revision=revision+1 WHERE id=?", group_id)
  } else consume_parent(db, group_id, op$quantity)

  if (kind == "freeze") {
    stock_id <- new_id(db)
    execute(db, "INSERT INTO frozen_stocks VALUES (?,?,?,?,?,?,?,1)", stock_id, event, op$label, op$storage_location,
            op$vials, op$vials, as.integer(op$tracking == "individual"))
  }
  if (kind %in% c("harvest_cells", "harvest_supernatant")) {
    sample_id <- new_id(db)
    execute(db, "INSERT INTO harvest_samples VALUES (?,?,?,?,?,?)", sample_id, event, op$label,
            if (kind == "harvest_cells") "cells" else "supernatant", op$quantity, op$volume_ml)
  }
  if (kind == "correct")
    execute(db, "INSERT INTO event_corrections(correction_event_id,target_event_id,field,before_json,after_json,reason)
                 VALUES (?,?,?,?,?,?)", event, op$event_id, op$field, json(changes$previous), json(changes$replacement), op$reason)
  details <- list(operation = op, changes = changes, stock_id = stock_id, sample_id = sample_id, children = children)
  execute(db, "INSERT INTO event_details VALUES (?,?)", event, json(details))
  list(kind = kind, entity_id = group_id, event_id = event, stock_id = stock_id, sample_id = sample_id, children = children)
}
