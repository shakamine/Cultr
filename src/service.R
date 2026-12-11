list_cultures <- function(db, a) {
  sql <- "SELECT g.id, g.label, e.id AS episode_id, l.name AS cell_line, l.clone,
    e.passage, e.passage_source, e.started_at, e.started_on, e.start_precision,
    v.name AS vessel, v.unit AS quantity_unit, v.area_cm2, g.quantity, g.treatment, g.location,
    COALESCE((SELECT f.medium FROM events f WHERE f.group_id=g.id AND f.kind='feed'
              ORDER BY f.occurred_at DESC, f.rowid DESC LIMIT 1), g.medium) AS medium,
    g.status, g.revision, last.occurred_at AS last_observed_at, o.scope AS last_scope,
    o.sampled_quantity AS last_sampled_quantity, o.confluence_pct AS last_confluence_pct,
    o.value_basis AS last_value_basis
    FROM culture_groups g JOIN episodes e ON e.id=g.episode_id
    JOIN cell_lines l ON l.id=e.cell_line_id JOIN vessels v ON v.id=g.vessel_id
    LEFT JOIN events last ON last.id=(SELECT ev.id FROM events ev WHERE ev.group_id=g.id AND ev.kind='observe'
      ORDER BY ev.occurred_at DESC, ev.rowid DESC LIMIT 1)
    LEFT JOIN observations o ON o.event_id=last.id
    WHERE g.status='active' AND instr(lower(g.label || ' ' || l.name || ' ' || COALESCE(l.clone,'')
      || ' ' || COALESCE(g.location,'')), lower(?)) > 0
    ORDER BY g.label, g.id LIMIT ? OFFSET ?"
  list(cultures = records(query(db, sql, a$search %||% "", a$limit %||% 50L, a$offset %||% 0L)))
}

reference_data <- function(db, a) {
  limit <- a$limit %||% 50L
  offset <- a$offset %||% 0L
  list(cell_lines = records(query(db, "SELECT * FROM cell_lines ORDER BY name, clone, id LIMIT ? OFFSET ?", limit, offset)),
       vessels = records(query(db, "SELECT * FROM vessels ORDER BY name, id LIMIT ? OFFSET ?", limit, offset)),
       quantity_units = as.list(c("dish", "well", "flask")), operations = as.list(names(operation_schemas)))
}

require_group <- function(db, id) {
  rows <- records(query(db, "SELECT g.*, e.started_at FROM culture_groups g JOIN episodes e ON e.id=g.episode_id WHERE g.id=?", id))
  if (!length(rows)) cultr_error("NOT_FOUND", "Group does not exist.", "group_id")
  rows[[1L]]
}

culture_history <- function(db, a) {
  require_group(db, a$group_id)
  sql <- "SELECT e.*, o.confluence_pct, o.scope, o.sampled_quantity, o.method, o.value_basis
    FROM events e LEFT JOIN observations o ON o.event_id=e.id WHERE e.group_id=?
    ORDER BY e.occurred_at DESC, e.rowid DESC LIMIT ? OFFSET ?"
  list(events = records(query(db, sql, a$group_id, a$limit %||% 50L, a$offset %||% 0L)))
}

plan_operation <- function(db, op) {
  kind <- op$kind
  if (!is.null(op$occurred_at)) op$occurred_at <- utc_instant(op$occurred_at, "occurred_at")
  if (!is.null(op$started_at)) op$started_at <- utc_instant(op$started_at, "started_at")
  if (!is.null(op$started_on)) op$started_on <- calendar_date(op$started_on, "started_on")
  revision <- 0L
  changes <- list(kind = kind)
  if (kind == "register_cell_line") {
    if (nrow(query(db, "SELECT 1 FROM cell_lines WHERE name=? AND COALESCE(clone,'')=? COLLATE NOCASE",
                   op$name, op$clone %||% ""))) cultr_error("CONFLICT", "Cell line and clone already exist.", "name")
  } else if (kind == "register_vessel") {
    if (nrow(query(db, "SELECT 1 FROM vessels WHERE name=?", op$name)))
      cultr_error("CONFLICT", "Vessel name already exists.", "name")
    if (xor(is.null(op$area_cm2), is.null(op$area_source)))
      invalid("area_source", "Supply both culture area and its source, or omit both.")
  } else if (kind == "register_group") {
    if (nrow(query(db, "SELECT 1 FROM culture_groups WHERE label=?", op$label)))
      cultr_error("CONFLICT", "Group label already exists.", "label")
    if (!nrow(query(db, "SELECT 1 FROM cell_lines WHERE id=?", op$cell_line_id))) invalid("cell_line_id", "Unknown cell line.")
    if (!nrow(query(db, "SELECT 1 FROM vessels WHERE id=?", op$vessel_id))) invalid("vessel_id", "Unknown vessel.")
    if (!is.null(op$started_at) && !is.null(op$started_on)) invalid("started_at", "Choose one start precision.")
    if (is.null(op$passage) && !is.null(op$passage_source)) invalid("passage_source", "Supply a passage for this source.")
    changes <- list(label = op$label, quantity_before = 0L, quantity_after = op$quantity, tracking = "unidentified")
  } else {
    group <- require_group(db, op$group_id)
    if (group$status != "active") cultr_error("CONFLICT", "The group has ended.", "group_id")
    if (!is.null(group$started_at) && op$occurred_at < group$started_at)
      invalid("occurred_at", "Event precedes the known culture start.")
    revision <- group$revision
    if (kind == "observe") {
      if (op$scope == "representative" && is.null(op$sampled_quantity)) op$sampled_quantity <- 1L
      if (!is.null(op$sampled_quantity) && op$sampled_quantity > group$quantity)
        invalid("sampled_quantity", "Sample exceeds the number of vessels in the group.")
      op$value_basis <- op$value_basis %||% "estimate"
    }
    changes <- list(label = group$label, quantity_before = group$quantity, quantity_after = group$quantity,
                    events_added = 1L, observations_added = as.integer(kind == "observe"))
  }
  list(operation = op, expected_revision = revision, changes = changes)
}

preview_operation <- function(db, op) {
  write_transaction(db, {
    plan <- plan_operation(db, op)
    id <- new_id(db)
    now <- Sys.time()
    expires <- utc_now(now + 15 * 60)
    execute(db, "DELETE FROM operation_drafts WHERE expires_at <= ? AND NOT EXISTS
      (SELECT 1 FROM operation_results r WHERE r.draft_id=operation_drafts.id)", utc_now(now))
    hash <- digest::digest(json(list(operation = plan$operation, revision = plan$expected_revision)),
                           algo = "sha256", serialize = FALSE)
    execute(db, "INSERT INTO operation_drafts VALUES (?,?,?,?,?,?)", id, json(plan$operation),
            plan$expected_revision, hash, utc_now(now), expires)
    c(list(draft_id = id, expires_at = expires, warnings = list()), plan)
  })
}

apply_operation <- function(db, op, revision, ctx, now) {
  id <- new_id(db)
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
            op$started_at, op$started_on, precision, op$passage, op$passage_source)
    execute(db, "INSERT INTO culture_groups VALUES (?,?,?,?,?,?,?,?,'active',1)", id, episode, op$label,
            op$vessel_id, op$quantity, op$medium, op$treatment, op$location)
  } else {
    id <- op$group_id
    execute(db, "UPDATE culture_groups SET revision=revision+1 WHERE id=?", id)
  }
  event <- new_id(db)
  quantity <- require_group(db, id)$quantity
  execute(db, "INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)", event, id, kind, op$occurred_at %||% now,
          now, "local_operator", ctx$channel, ctx$client, op$performed_by, quantity, revision, op$note, op$medium)
  if (kind == "observe")
    execute(db, "INSERT INTO observations VALUES (?,?,?,?,?,?)", event, op$confluence_pct, op$scope,
            op$sampled_quantity, op$method, op$value_basis)
  list(kind = kind, entity_id = id, event_id = event, revision = revision + 1L)
}

commit_operation <- function(db, draft_id, key, ctx) {
  write_transaction(db, {
    drafts <- records(query(db, "SELECT * FROM operation_drafts WHERE id=?", draft_id))
    if (!length(drafts)) cultr_error("DRAFT_UNAVAILABLE", "Draft is unknown or expired. Preview again.", "draft_id")
    d <- drafts[[1]]
    previous <- records(query(db, "SELECT r.result_json, d.payload_hash FROM operation_results r
      JOIN operation_drafts d ON d.id=r.draft_id WHERE r.request_id=?", key))
    if (length(previous)) {
      if (previous[[1]]$payload_hash != d$payload_hash)
        cultr_error("CONFLICT", "Request ID was used for a different operation or revision.", "request_id")
      decode(previous[[1]]$result_json)
    } else {
      if (nrow(query(db, "SELECT 1 FROM operation_results WHERE draft_id=?", draft_id)))
        cultr_error("CONFLICT", "Draft was committed with a different request ID.", "draft_id")
      now <- utc_now()
      if (d$expires_at <= now) cultr_error("DRAFT_UNAVAILABLE", "Draft expired. Preview again.", "draft_id")
      op <- decode(d$operation_json)
      if (!is.null(op$group_id) && require_group(db, op$group_id)$revision != d$expected_revision)
        cultr_error("CONFLICT", "Group changed after preview. Preview again.", "group_id")
      plan_operation(db, op)
      result <- c(list(request_id = key), apply_operation(db, op, d$expected_revision, ctx, now))
      execute(db, "INSERT INTO operation_results VALUES (?,?,?,?,?,?,?)", key, draft_id, json(result),
              now, ctx$channel, ctx$client, "local_operator")
      execute(db, "UPDATE change_state SET version=version+1 WHERE singleton=1")
      result
    }
  })
}

dispatch_tool <- function(db, name, args, context) {
  if (!name %in% names(catalog)) invalid("tool", "Unknown tool.")
  a <- validate_fields(args, catalog[[name]]$inputSchema)
  result <- switch(name,
    list_cultures = list_cultures(db, a),
    get_culture_history = culture_history(db, a),
    get_reference_data = reference_data(db, a),
    preview_operation = preview_operation(db, a$operation),
    commit_operation = commit_operation(db, a$draft_id, a$request_id, context),
    get_operation_result = {
      r <- query(db, "SELECT result_json FROM operation_results WHERE request_id=?", a$request_id)
      list(status = if (nrow(r)) "committed" else "unknown", result = if (nrow(r)) decode(r$result_json[[1L]]))
    })
  c(list(schema_version = 1L), result)
}
