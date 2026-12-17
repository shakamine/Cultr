reference_edits <- c("edit_cell_line","edit_vessel")
duplicate_reference <- function(op) {
  if (op$kind %in% c("register_vessel","edit_vessel"))
    return(sprintf('Vessel "%s" already exists. Choose a different vessel name.',op$name))
  name <- paste(c(op$name,op$clone),collapse=" / ")
  sprintf('Cell line "%s" already exists. Choose a different name or clone.',name)
}

destination_vessel <- function(db,id) {
  rows <- records(query(db,"SELECT name,unit,area_cm2 FROM vessels WHERE id=?",id))
  if (!length(rows)) invalid("vessel_id","Select an existing vessel type or add it under Reference data.")
  rows[[1]]
}

reference_row <- function(db,kind,id) {
  sql <- if (kind=="edit_cell_line") "SELECT name,clone,source,note FROM cell_lines WHERE id=?" else
    "SELECT name,unit,area_cm2,area_source FROM vessels WHERE id=?"
  rows <- records(query(db,sql,id))
  if (!length(rows)) invalid("reference_id","This entry is unavailable. Reopen Reference data and select another entry.")
  rows[[1]]
}

plan_reference <- function(db,op) {
  old <- reference_row(db,op$kind,op$reference_id)
  new <- lapply(names(old),function(key) op[[key]])
  names(new) <- names(old)
  if (json(old)==json(new)) invalid("name",sprintf('No changes to "%s". Edit a value before saving.',old$name))
  if (op$kind=="edit_cell_line") {
    if (nrow(query(db,"SELECT 1 FROM cell_lines WHERE name=? AND COALESCE(clone,'')=? COLLATE NOCASE AND id!=?",
                   op$name,op$clone %||% "",op$reference_id))) invalid("name",duplicate_reference(op))
    sql <- "SELECT count(*) AS n FROM culture_groups g JOIN episodes e ON e.id=g.episode_id WHERE e.cell_line_id=?"
  } else {
    if (nrow(query(db,"SELECT 1 FROM vessels WHERE name=? AND id!=?",op$name,op$reference_id)))
      invalid("name",duplicate_reference(op))
    if (is.null(op$area_cm2) && !is.null(op$area_source)) invalid("area_source","Enter the culture area in cm² or clear the area source.")
    sql <- "SELECT count(*) AS n FROM culture_groups WHERE vessel_id=?"
  }
  list(operation=op,expected_revision=change_version(db),
       changes=list(previous=old,replacement=new,groups=query(db,sql,op$reference_id)$n))
}

refresh_vessel_history <- function(db,op,old) {
  id <- op$reference_id
  name_changed <- old$name!=op$name
  unit_changed <- old$unit!=op$unit
  # SQLite stores a real number even when JSON supplied an integer.
  area_changed <- !identical(as.numeric(old$area_cm2),as.numeric(op$area_cm2))
  if (!name_changed && !unit_changed && !area_changed) return()

  for (event in query(db,"SELECT DISTINCT a.event_id FROM allocations a JOIN culture_groups g ON g.id=a.child_id
      WHERE g.vessel_id=?",id)$event_id) {
    d <- read_detail(db,event)
    for (i in seq_along(d$changes$allocations)) {
      a <- d$changes$allocations[[i]]
      if (a$vessel_id!=id) next
      if (name_changed) a$vessel <- op$name
      if (unit_changed) a$unit <- op$unit
      if (area_changed && !identical(a$culture_mode,"suspension")) {
        density <- if (!is.null(op$area_cm2) && !is.null(a$live_per_unit)) a$live_per_unit/op$area_cm2
        if (isTRUE(is.infinite(density))) invalid("area_cm2","Density exceeds the numeric range.")
        a["live_per_cm2"] <- list(density)
        execute(db,"UPDATE allocations SET live_per_cm2=? WHERE child_id=?",density,d$children[[i]]$group_id)
      }
      d$changes$allocations[[i]] <- a
    }
    write_detail(db,event,d)
  }
  if (unit_changed) {
    for (event in query(db,"SELECT e.id FROM events e JOIN culture_groups g ON g.id=e.group_id
        WHERE e.kind='thaw' AND g.vessel_id=?",id)$id) {
      d <- read_detail(db,event)
      d$changes$quantity_unit <- op$unit
      write_detail(db,event,d)
    }
  }
}

apply_reference <- function(db,plan,ctx,now) {
  op <- plan$operation
  id <- op$reference_id
  if (op$kind=="edit_cell_line") {
    execute(db,"UPDATE cell_lines SET name=?,clone=?,source=?,note=? WHERE id=?",op$name,op$clone,op$source,op$note,id)
    execute(db,"UPDATE culture_groups SET revision=revision+1 WHERE episode_id IN (SELECT id FROM episodes WHERE cell_line_id=?)",id)
  } else {
    execute(db,"UPDATE vessels SET name=?,unit=?,area_cm2=?,area_source=? WHERE id=?",op$name,op$unit,op$area_cm2,op$area_source,id)
    execute(db,"UPDATE culture_groups SET revision=revision+1 WHERE vessel_id=?",id)
    refresh_vessel_history(db,op,plan$changes$previous)
  }
  execute(db,"INSERT INTO reference_edits(kind,reference_id,before_json,after_json,reason,recorded_at,channel,client)
    VALUES (?,?,?,?,?,?,?,?)",op$kind,id,json(plan$changes$previous),json(plan$changes$replacement),op$reason,now,ctx$channel,ctx$client)
  list(kind=op$kind,entity_id=id)
}

check_dependencies <- function(db,op,draft_id) {
  state <- query(db,"SELECT data_version,reference_version,(SELECT COALESCE(max(seq),0) FROM reference_edits) AS latest
    FROM draft_dependencies WHERE draft_id=?",draft_id)
  if (!nrow(state) || (state$reference_version!=state$latest &&
      op$kind %in% c("register_group","passage","thaw",reference_edits)))
    cultr_error("CONFLICT","Reference data changed. Preview again.","draft_id")
  if ((op$kind %in% c(reference_edits,"void") ||
       (op$kind=="correct" && op$field %in% c(inventory_fields,unlist(record_edit_fields)))) &&
      state$data_version!=change_version(db))
    cultr_error("CONFLICT","Data changed after preview. Review the updated impact before saving.","draft_id")
}
