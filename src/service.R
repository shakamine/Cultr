# Share the same membership boundary for inventory and history. Row order
# separates events committed in the same second. Never follow a reused label.
membership_path <- function(root) paste0("WITH RECURSIVE roots(id) AS (SELECT ",root,"),
  path(gid,cutoff,depth,root_id) AS (
    SELECT id,NULL,0,id FROM roots
    UNION ALL
    SELECT r.parent_id,b.rowid,p.depth+1,p.root_id FROM path p
      JOIN group_relations r ON r.child_id=p.gid AND r.relation IN ('split','identify')
      JOIN events b ON b.id=r.event_id
  )")

# One bounded read for the inventory page. Keep repetitions separate by event ID.
# Older writers cached the last Treat on the group. Their first event preserves
# the initial text. JSON null means there was no initial text, unlike a missing key.
# For a passage or additional seeding, the original destination input takes
# precedence over any value the old writer copied from the source.
inventory_conditions <- function(db,rows) {
  if (!length(rows)) return(rows)
  sql <- paste0(membership_path("value FROM json_each(?)"),", seeded AS (
    SELECT p.root_id,coalesce(d.detail_json -> ('$.operation.outputs[' || c.key || '].treatment'),'null') AS initial
    FROM path p JOIN allocations a ON a.child_id=p.gid
    JOIN event_details d ON d.event_id=a.event_id
    JOIN json_each(d.detail_json,'$.children') c ON c.value ->> '$.group_id'=p.gid
  ), ranked AS (
    SELECT p.root_id,e.id,e.kind,e.occurred_at,
      CASE e.kind WHEN 'feed' THEN e.medium
        ELSE json_extract(d.detail_json,'$.operation.treatment') END AS value,
      first_value(d.detail_json -> '$.changes.previous_treatment') OVER
        (PARTITION BY p.root_id,e.kind ORDER BY e.rowid) AS legacy_initial,
      count(*) OVER (PARTITION BY p.root_id,e.kind) AS total,
      row_number() OVER (PARTITION BY p.root_id,e.kind
        ORDER BY e.sort_at DESC,e.rowid DESC) AS position
    FROM path p JOIN ordered_events e ON e.group_id=p.gid
    LEFT JOIN event_details d ON d.event_id=e.id AND e.kind='treat'
    WHERE (e.kind='treat' OR (e.kind='feed' AND e.medium IS NOT NULL))
      AND (p.cutoff IS NULL OR e.rowid<p.cutoff)
  ) SELECT r.id AS root_id,t.id,t.kind,t.occurred_at,t.value,t.total,t.position,
      coalesce(s.initial,t.legacy_initial) AS initial
    FROM roots r LEFT JOIN seeded s ON s.root_id=r.id
    LEFT JOIN ranked t ON t.root_id=r.id AND (t.position=1 OR (t.kind='treat' AND t.position=2))
    ORDER BY r.id,t.kind,t.position")
  ids <- vapply(rows,`[[`,"","id")
  rows <- lapply(rows,function(r) {
    r["initial_treatment"] <- list(r$treatment)
    r$recent_treatments <- list()
    r$treatment_count <- 0L
    r
  })
  for (event in records(query(db,sql,json(as.list(ids))))) {
    i <- match(event$root_id,ids)
    if (rows[[i]]$treatment_count==0L && !is.null(event$initial)) {
      rows[[i]]["initial_treatment"] <- list(decode(event$initial))
      rows[[i]]["treatment"] <- rows[[i]]["initial_treatment"]
    }
    if (is.null(event$kind)) next
    if (event$kind=="feed") {
      if (identical(rows[[i]]$medium,event$value)) rows[[i]]$medium_at <- event$occurred_at
      next
    }
    if (event$position==1L) {
      # Preserve the single-value field for existing inventory clients.
      rows[[i]]$treatment <- event$value
      rows[[i]]$treatment_at <- event$occurred_at
      rows[[i]]$treatment_count <- event$total
    }
    rows[[i]]$recent_treatments[[event$position]] <- list(
      event_id=event$id,treatment=event$value,occurred_at=event$occurred_at)
  }
  rows
}

inventory_filters <- function(a) {
  for (field in intersect(c("started_from","started_to"),names(a))) calendar_date(a[[field]],field)
  if (isTRUE(a$started_from > a$started_to)) invalid("started_to","started_to must be on or after started_from.")
  if (isTRUE(a$passage_min > a$passage_max)) invalid("passage_max","passage_max must be at least passage_min.")

  clauses <- character()
  params <- list()
  add <- function(clause,...) {
    clauses <<- c(clauses,clause)
    params <<- c(params,list(...))
  }
  if (!identical(a$status,"all")) add("g.status=?",a$status %||% "active")
  if (!is.null(a$search)) add("instr(lower(g.label || ' ' || l.name || ' ' || COALESCE(l.clone,'')
    || ' ' || COALESCE(g.location,'')), lower(?)) > 0",a$search)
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

list_cultures <- function(db, a) {
  # Compare calendar days and precise durations in the same units as the UI.
  # Order the entire result before applying the page boundary.
  filters <- inventory_filters(a)
  sort <- a$sort %||% "last_observation_desc"
  elapsed <- startsWith(sort,"time_since_start")
  metric <- if (elapsed) "CASE WHEN e.started_at IS NOT NULL THEN julianday('now') - julianday(e.started_at)
    ELSE julianday(?) - julianday(e.started_on) END" else "last.sort_at"
  direction <- if (endsWith(sort,"_asc")) "ASC" else "DESC"
  sql <- paste0("SELECT g.id, g.label, e.id AS episode_id, l.name AS cell_line, l.clone,
    e.passage, e.passage_source, e.started_at, e.started_on, e.start_precision,
    v.name AS vessel, v.unit AS quantity_unit, v.area_cm2, g.quantity, g.treatment, g.location,
    COALESCE((SELECT f.medium FROM ordered_events f WHERE f.group_id=g.id AND f.kind='feed' AND f.medium IS NOT NULL
              ORDER BY f.sort_at DESC, f.rowid DESC LIMIT 1), g.medium) AS medium,
    g.status, g.revision, u.id AS unit_id,u.unit_label,u.identified_at, last.occurred_at AS last_observed_at, o.scope AS last_scope,
    o.sampled_quantity AS last_sampled_quantity, o.effective_pct AS last_confluence_pct,
    o.value_basis AS last_value_basis, last.group_id AS last_observation_group_id,
    observed.label AS last_observation_group_label
    FROM culture_groups g JOIN group_episodes e ON e.group_id=g.id
    JOIN cell_lines l ON l.id=e.cell_line_id JOIN vessels v ON v.id=g.vessel_id
    LEFT JOIN identified_units u ON u.group_id=g.id
    LEFT JOIN ordered_events last ON last.id=(",membership_path("g.id"),"
      SELECT ev.id FROM path p JOIN ordered_events ev ON ev.group_id=p.gid
      WHERE ev.kind='observe' AND (p.cutoff IS NULL OR ev.rowid<p.cutoff)
      ORDER BY ev.sort_at DESC, ev.rowid DESC LIMIT 1)
    LEFT JOIN culture_groups observed ON observed.id=last.group_id
    LEFT JOIN effective_observations o ON o.event_id=last.id")
  sql <- paste(sql,filters$sql,"ORDER BY",metric,direction,"NULLS LAST, g.label, g.id LIMIT ? OFFSET ?")
  args <- c(list(db,sql),filters$params,
            if (elapsed) list(format(Sys.time(),"%Y-%m-%d",tz=Sys.getenv("CULTR_TZ","America/New_York"))),
            list(a$limit %||% 50L,a$offset %||% 0L))
  list(cultures = inventory_conditions(db,records(do.call(query,args))))
}

save_counter_preset <- function(db, name, consumed_ul, dilution, instrument) {
  fields <- list(name=string_field(), consumed_ul=nonnegative_field,
                 uncorrected_dilution=operation_schemas$passage$properties$uncorrected_dilution,
                 instrument=string_field())
  values <- list(name=name, uncorrected_dilution=dilution)
  if (!is.null(consumed_ul) && !is.na(consumed_ul)) values$consumed_ul <- consumed_ul
  if (!is.null(instrument) && nzchar(normalize_text(instrument))) values$instrument <- instrument
  preset <- validate_fields(values, schema_object(fields,c("name","uncorrected_dilution")))
  write_transaction(db, {
    if (nrow(query(db,"SELECT 1 FROM counter_presets WHERE name=?",preset$name)))
      invalid("name","Preset name already exists. Choose a different name.")
    execute(db,"INSERT INTO counter_presets (name,consumed_ul,uncorrected_dilution,instrument) VALUES (?,?,?,?)",
            preset$name,preset$consumed_ul,preset$uncorrected_dilution,preset$instrument)
  })
  preset$name
}

reference_data <- function(db, a) {
  limit <- a$limit %||% 50L
  offset <- a$offset %||% 0L
  list(cell_lines = records(query(db, "SELECT * FROM cell_lines ORDER BY name, clone, id LIMIT ? OFFSET ?", limit, offset)),
       vessels = records(query(db, "SELECT * FROM vessels WHERE unit!='well' ORDER BY name, id LIMIT ? OFFSET ?", limit, offset)),
       suspensions = records(query(db,"SELECT s.id,g.label AS source,s.collected_at,s.reference_ml,s.available_fraction,s.revision FROM suspensions s JOIN events e ON e.id=s.event_id JOIN culture_groups g ON g.id=e.group_id WHERE s.available_fraction>0 OR s.available_fraction IS NULL ORDER BY s.collected_at DESC,s.id LIMIT ? OFFSET ?",limit,offset)),
       frozen_stocks = records(query(db, paste(stock_select, "ORDER BY s.label, s.id LIMIT ? OFFSET ?"), limit, offset)),
       quantity_units = as.list(vessel_units), operations = as.list(names(operation_schemas)))
}

require_group <- function(db, id) {
  rows <- records(query(db, "SELECT g.*, e.started_at FROM culture_groups g JOIN episodes e ON e.id=g.episode_id WHERE g.id=?", id))
  if (!length(rows)) cultr_error("NOT_FOUND", "Group does not exist.", "group_id")
  rows[[1L]]
}

culture_history <- function(db, a) {
  require_group(db, a$group_id)
  # Inherited records include an ancestor's own arrival, but skip transfers
  # to other branches. Evaluate edits against the original event boundary.
  direction <- if (identical(a$order,"desc")) "DESC" else "ASC"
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
        WHERE c.field!='passage'
    ) GROUP BY id
  )
  SELECT e.*, d.detail_json, o.confluence_pct AS original_confluence_pct, o.effective_pct AS confluence_pct,
    o.scope, o.sampled_quantity, o.method, o.value_basis, owner.label AS owner_label,
    p.gid AS history_group_id, g.label AS history_group_label
    FROM visible v JOIN path p ON p.depth=v.depth JOIN culture_groups g ON g.id=p.gid
    JOIN effective_events e ON e.id=v.id JOIN culture_groups owner ON owner.id=e.group_id
    LEFT JOIN effective_observations o ON o.event_id=e.id LEFT JOIN event_details d ON d.event_id=e.id
    JOIN ordered_events ordered ON ordered.id=e.id
    ORDER BY ordered.sort_at ",direction,", e.event_order ",direction," LIMIT ? OFFSET ?")
  events <- records(query(db,sql,a$group_id,a$group_id,a$limit %||% 50L,a$offset %||% 0L))
  parents <- records(query(db,"SELECT g.id,g.label,r.relation FROM group_relations r JOIN culture_groups g ON g.id=r.parent_id
    WHERE r.child_id=? ORDER BY g.label LIMIT 51",a$group_id))
  list(parents=parents,events=lapply(events,function(e) {
    e$event_order <- NULL
    e["original_note"] <- list(e$note)
    e["note"] <- list(e$effective_note)
    e$effective_note <- NULL
    if (!is.null(e$detail_json)) {e$details <- decode(e$detail_json); e$detail_json <- NULL}
    if (e$kind=="treat") e$details$changes$previous_treatment <- NULL
    e
  }))
}

plan_operation <- function(db, op) {
  kind <- op$kind
  if (!is.null(op$occurred_at)) op$occurred_at <- performed_date(op$occurred_at, "occurred_at")
  if (!is.null(op$started_at)) op$started_at <- utc_instant(op$started_at, "started_at")
  if (!is.null(op$started_on)) op$started_on <- calendar_date(op$started_on, "started_on")
  if (kind %in% lifecycle_kinds) return(plan_lifecycle(db, op))
  if (kind %in% reference_edits) return(plan_reference(db,op))
  if (kind %in% branch_kinds) return(plan_branch(db,op))
  revision <- 0L
  changes <- list(kind = kind)
  if (kind == "register_cell_line") {
    if (nrow(query(db, "SELECT 1 FROM cell_lines WHERE name=? AND COALESCE(clone,'')=? COLLATE NOCASE",
                   op$name, op$clone %||% ""))) cultr_error("CONFLICT", "Cell line and clone already exist.", "name")
  } else if (kind == "register_vessel") {
    if (nrow(query(db, "SELECT 1 FROM vessels WHERE name=?", op$name)))
      cultr_error("CONFLICT", "Vessel name already exists.", "name")
    if (is.null(op$area_cm2) && !is.null(op$area_source))
      invalid("area_source", "Enter the area described by this source.")
  } else if (kind == "register_group") {
    if (group_label_status(db, op$label) == "taken")
      cultr_error("CONFLICT", "Group label already exists.", "label")
    if (!nrow(query(db, "SELECT 1 FROM cell_lines WHERE id=?", op$cell_line_id))) invalid("cell_line_id", "Unknown cell line.")
    destination_vessel(db, op$vessel_id)
    if (!is.null(op$started_at) && !is.null(op$started_on)) invalid("started_at", "Choose one start precision.")
    if (is.null(op[["passage"]]) && !is.null(op$passage_source)) invalid("passage_source", "Supply a passage for this source.")
    if (!is.null(op$unit_label) && (op$quantity!=1L || nrow(query(db,"SELECT 1 FROM identified_units WHERE unit_label=?",op$unit_label))))
      invalid("unit_label","A new individual label requires one vessel and a unique label.")
    changes <- list(label = op$label, quantity_before = 0L, quantity_after = op$quantity, tracking = if(is.null(op$unit_label)) "unidentified" else "identified")
  } else {
    group <- require_group(db, op$group_id)
    if (group$status != "active") cultr_error("CONFLICT", "The group has ended.", "group_id")
    revision <- group$revision
    check_time(db,group_snapshot(db,op$group_id),op$occurred_at,FALSE)
    if (kind == "observe") {
      if (op$scope=="individual") {
        if (is.null(group_snapshot(db,op$group_id)$unit_id)) invalid("scope","Identify the vessel first.")
        op$sampled_quantity <- op$sampled_quantity %||% 1L
      }
      if (op$scope == "representative" && is.null(op$sampled_quantity)) op$sampled_quantity <- 1L
      if (!is.null(op$sampled_quantity) && op$sampled_quantity > group$quantity)
        invalid("sampled_quantity", "Sample exceeds the number of vessels in the group.")
      op$value_basis <- op$value_basis %||% "estimate"
    }
    changes <- list(label = group$label, quantity_before = group$quantity, quantity_after = group$quantity,
                    events_added = 1L, observations_added = as.integer(kind == "observe"))
    if (kind=="treat") changes$treatment <- op$treatment
  }
  list(operation = op, expected_revision = revision, changes = changes)
}

# Optional context never changes a balance or creates a placeholder value.
# Keep the warnings in the shared preview for Shiny and MCP.
missing_detail_warnings <- function(plan) {
  op <- plan$operation
  kind <- op$kind
  missing <- c(
    if (kind=="register_group" && is.null(op$started_at) && is.null(op$started_on)) "culture start",
    if (kind=="register_group" && is.null(op[["passage"]])) "passage number",
    if (kind %in% c("passage","seed_more") && is.null(plan$changes$destination_passage)) "destination passage number",
    if (kind=="passage" && !is.null(op$count_mode) && is.null(op$concentration)) "counter reading",
    if (kind=="end" && is.null(op$reason)) "reason for ending",
    if (kind %in% c("correct",reference_edits) && is.null(op$reason)) "reason for edit",
    if (kind=="observe" && is.null(op$method)) "observation method",
    if (kind=="feed" && is.null(op$medium)) "medium used",
    if (kind %in% c("register_vessel","edit_vessel") && !is.null(op$area_cm2) && is.null(op$area_source)) "area source",
    if (kind=="thaw" && is.null(op$stock_id) && is.null(op$external_source)) "external vial source",
    if (kind=="thaw" && is.null(plan$changes$passage)) "passage number",
    if (kind=="freeze" && is.null(op$storage_location)) "storage location",
    if (kind=="freeze" && is.null(op$cells_per_vial) && is.null(op$wells_per_vial)) "contents per vial",
    if (kind %in% harvest_kinds && is.null(op$label)) "sample label",
    if (kind=="harvest_supernatant" && is.null(op$volume_ml)) "collected volume",
    if (kind=="correct" && isTRUE(op$clear_value) &&
        op$field %in% c("end_reason","method","medium","external_source","volume_ml","sample_label",
                         "passage","storage_location","vial_contents")) unname(edit_labels[op$field])
  )
  if (length(missing)) list(paste0("Saving without ",paste(missing,collapse=", "),"."))
}

preview_operation <- function(db, op) {
  write_transaction(db, {
    plan <- plan_operation(db, op)
    id <- new_id(db)
    now <- Sys.time()
    expires <- utc_now(now + 15 * 60)
    execute(db, "DELETE FROM operation_drafts WHERE expires_at <= ? AND NOT EXISTS
      (SELECT 1 FROM operation_results r WHERE r.draft_id=operation_drafts.id)", utc_now(now))
    payload <- list(operation=plan$operation, revision=plan$expected_revision)
    payload$versions <- plan$versions
    hash <- digest::digest(json(payload),
                           algo = "sha256", serialize = FALSE)
    execute(db, "INSERT INTO operation_drafts VALUES (?,?,?,?,?,?)", id, json(plan$operation),
            plan$expected_revision, hash, utc_now(now), expires)
    for (target in names(plan$versions)) execute(db,"INSERT INTO draft_versions VALUES (?,?,?)",id,target,plan$versions[[target]])
    plan$versions <- NULL
    plan$warnings <- c(plan$warnings,missing_detail_warnings(plan)) %||% list()
    c(list(draft_id = id, expires_at = expires), plan)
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
            op$started_at, op$started_on, precision, op[["passage"]], op$passage_source)
    execute(db, "INSERT INTO culture_groups VALUES (?,?,?,?,?,?,?,?,'active',1)", id, episode, op$label,
            op$vessel_id, op$quantity, op$medium, op$treatment, op$location)
  } else {
    id <- op$group_id
    execute(db, "UPDATE culture_groups SET revision=revision+1 WHERE id=?", id)
  }
  event <- new_id(db)
  quantity <- require_group(db, id)$quantity
  execute(db, "INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)", event, id, kind, op$occurred_at %||% utc_minute(now),
          now, "local_operator", ctx$channel, ctx$client, op$performed_by, quantity, revision, op$note, op$medium)
  if (kind=="register_group" && !is.null(op$unit_label))
    execute(db,"INSERT INTO identified_units VALUES (?,?,?,?)",new_id(db),id,op$unit_label,utc_minute(now))
  if (kind=="register_group" && !is.null(op$seed_live_per_unit))
    execute(db,"INSERT INTO event_details VALUES (?,?)",event,json(list(seed_live_per_unit=op$seed_live_per_unit)))
  if (kind=="treat") {
    detail <- list(operation=op,changes=list(treatment=op$treatment))
    execute(db,"INSERT INTO event_details VALUES (?,?)",event,json(detail))
  }
  if (kind == "observe")
    execute(db, "INSERT INTO observations VALUES (?,?,?,?,?,?)", event, op$confluence_pct, op$scope,
            op$sampled_quantity, op$method, op$value_basis)
  list(kind = kind, entity_id = id, event_id = event, revision = revision + 1L)
}

commit_operation <- function(db, draft_id, key, ctx) {
  write_transaction(db, {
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
      check_dependencies(db,op,draft_id)
      if (!is.null(op$group_id) && require_group(db, op$group_id)$revision != d$expected_revision)
        cultr_error("CONFLICT", "Group changed after preview. Preview again.", "group_id")
      if (op$kind=="passage" && nrow(query(db,"SELECT 1 FROM draft_versions v JOIN culture_groups g ON g.id=v.group_id
          WHERE v.draft_id=? AND v.revision!=g.revision",draft_id))) cultr_error("CONFLICT","A pooled parent changed.","group_id")
      if (op$kind=="seed_more" && query(db,"SELECT revision FROM suspensions WHERE id=?",op$suspension_id)$revision != d$expected_revision)
        cultr_error("CONFLICT","Suspension balance changed. Preview again.","suspension_id")
      if (op$kind == "thaw" && !is.null(op$stock_id) && query(db, "SELECT revision FROM frozen_stocks WHERE id=?", op$stock_id)$revision != d$expected_revision)
        cultr_error("CONFLICT", "Vial balance changed. Preview again.", "stock_id")
      plan <- plan_operation(db, op)
      if (!identical(op,plan$operation))
        cultr_error("DRAFT_UNAVAILABLE","The operation changed since preview. Preview again.","draft_id")
      change <- if (op$kind %in% lifecycle_kinds) apply_lifecycle(db, plan, ctx, now) else
        if (op$kind %in% reference_edits) apply_reference(db,plan,ctx,now) else
        if (op$kind %in% branch_kinds) apply_branch(db,plan,ctx,now) else apply_operation(db,op,d$expected_revision,ctx,now)
      if (day_only(op$occurred_at)) save_day_order(db,change$event_id,op$occurred_at)
      result <- c(list(request_id = key), change)
      apply_plan_links(db,plan,change,ctx$plan_links)
      result$plan_choice_hash <- link_hash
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
    get_review_snapshot = review_snapshot(db, a),
    preview_operation = preview_operation(db, a$operation),
    commit_operation = commit_operation(db, a$draft_id, a$request_id, context),
    get_operation_result = {
      r <- query(db, "SELECT result_json FROM operation_results WHERE request_id=?", a$request_id)
      list(status = if (nrow(r)) "committed" else "unknown", result = if (nrow(r)) decode(r$result_json[[1L]]))
    })
  c(list(schema_version = 1L), result)
}
