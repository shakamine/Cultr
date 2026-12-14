# A Shiny edit can change several fields together. Keep one audit row per field
# so exports can omit excluded fields, and group rows by save in History.
record_changes <- function(db,id,visible=NULL) {
  rows <- records(query(db,"SELECT c.*, e.recorded_at,e.performed_by AS editor,d.detail_json,
    COALESCE(b.batch_id,e.id) AS batch FROM event_corrections c
    JOIN events e ON e.id=c.correction_event_id
    LEFT JOIN edit_batches b ON b.correction_event_id=e.id
    LEFT JOIN event_details d ON d.event_id=e.id AND c.field IN ('volume_ml','vessel_id')
    WHERE c.target_event_id=? ORDER BY c.seq",id))
  result <- list()
  for (row in rows) {
    if (!is.null(visible) && !row$correction_event_id %in% visible) next
    batch <- row$batch
    if (is.null(result[[batch]])) result[[batch]] <- row[c("recorded_at","editor","reason")]
    fields <- result[[batch]]$fields
    field <- list(field=row$field,previous=decode(row$before_json),replacement=decode(row$after_json))
    if (!is.null(row$detail_json)) {
      # Preserve the units and vessel names as they appeared at the time of the edit.
      ch <- decode(row$detail_json)$changes
      keys <- c("previous_unit","replacement_unit","previous_name","replacement_name")
      field <- c(field,ch[intersect(keys,names(ch))])
    }
    fields[[length(fields)+1L]] <- field
    result[[batch]]$fields <- fields
  }
  unname(result)
}

edit_text <- function(x,field,limit=120L) {
  if (!blank(x)) checked_text(x,field,limit)
}

edit_conflict <- function(db,f) {
  if (change_version(db)!=f$version)
    invalid("record",paste("Records changed. Reopen",f$group$label,"·",substr(f$event_id,1,8),"to review the latest values."))
}

save_edit_fields <- function(db,f,changes,editor,reason,ctx) {
  batch <- new_id(db)
  now <- utc_now()
  owner <- group_snapshot(db,f$group$id)
  for (ch in changes$fields) {
    id <- new_id(db)
    ch$target_event_id <- f$event_id
    ch$target_kind <- f$target$kind
    ch$target_at <- f$target$occurred_at
    ch$reason <- reason
    execute(db,"INSERT INTO events VALUES (?,?,'correct',?,?,'local_operator',?,?,?,?,?,NULL,NULL)",
            id,owner$id,utc_minute(now),now,ctx$channel,ctx$client,editor,owner$quantity,owner$revision)
    execute(db,"INSERT INTO event_corrections(correction_event_id,target_event_id,field,before_json,after_json,reason)
      VALUES(?,?,?,?,?,?)",id,f$event_id,ch$field,json(ch$previous),json(ch$replacement),reason)
    execute(db,"INSERT INTO edit_batches VALUES (?,?)",id,batch)
    op <- list(kind="correct",group_id=owner$id,event_id=f$event_id,field=ch$field,performed_by=editor,reason=reason)
    execute(db,"INSERT INTO event_details VALUES (?,?)",id,json(list(operation=op,changes=ch)))
    if (length(ch$impact))
      execute(db,"INSERT OR IGNORE INTO correction_groups VALUES (?,?)",
              rep(id,length(ch$impact)),vapply(ch$impact,`[[`,"","group_id"))
  }
  execute(db,"UPDATE culture_groups SET revision=revision+1 WHERE id=?",unique(c(owner$id,changes$group_ids)))
  execute(db,"UPDATE change_state SET version=version+1 WHERE singleton=1")
}

edit_birth <- function(db,f,after) {
  g <- f$group
  target <- f$target
  before <- list(group_label=g$label,vessel_id=g$vessel_id,cell_line_id=g$cell_line_id,
                 initial_treatment=target$initial_treatment,seed_live_per_unit=target$detail$seed_live_per_unit,
                 culture_start=utc_minute(g$started_at %||% g$started_on))
  if (is.null(g$started_at %||% g$started_on)) before$culture_start <- NULL
  fields <- list()
  for (key in names(after)) {
    value <- after[[key]]
    if (key=="group_label") value <- validate_string(value,key,string_field())
    if (json(before[[key]])==json(value)) next
    fields[[length(fields)+1L]] <- list(field=key,previous=before[[key]],replacement=value)
  }
  if (!length(fields)) return(list())
  children <- query(db,"SELECT child_id FROM group_relations WHERE parent_id=?",g$id)
  detail <- target$detail
  impact <- list()
  for (i in seq_along(fields)) {
    ch <- fields[[i]]
    field <- ch$field
    value <- ch$replacement
    if (field=="group_label") {
      name <- value
      stored <- stored_group_labels(db)
      if (group_label_status(db,name,stored=stored[stored$id!=g$id,,drop=FALSE])=="taken")
        invalid(field,"This group label is already in use.")
      execute(db,"UPDATE culture_groups SET label=? WHERE id=?",name,g$id)
      if (target$kind=="thaw") detail$changes$destination <- detail$children[[1]]$label <- detail$operation$label <- name
    } else if (field=="culture_start") {
      # Check split descendants and pooled records owned by another source.
      if (!is.null(value)) {
        prior <- query(db,"WITH members AS (SELECT id FROM culture_groups WHERE episode_id=?)
          SELECT occurred_at FROM events WHERE group_id IN members AND kind NOT IN ('correct','register_group')
          UNION SELECT e.occurred_at FROM group_relations r JOIN events e ON e.id=r.event_id
          WHERE r.parent_id IN members AND r.relation='passage'",g$episode_id)
        if (any(vapply(prior$occurred_at,latest_at,"")<earliest_at(value)))
          invalid(field,"Choose a start before the first recorded operation.")
      }
      precision <- if (is.null(value)) "unknown" else if (day_only(value)) "date" else "second"
      execute(db,"UPDATE episodes SET started_at=?,started_on=?,start_precision=? WHERE id=?",
              if (precision=="second") value,if (precision=="date") value,precision,g$episode_id)
      refresh_day_order(db,target$event_order,c(ch$previous,value),field)
    } else if (field=="seed_live_per_unit") {
      if (!is.null(value)) validate_fields(list(amount=value),schema_object(list(amount=nonnegative_field)))
      detail <- detail %||% object()
      detail$seed_live_per_unit <- value
    } else if (field=="initial_treatment") {
      fields[[i]]$impact <- update_initial_treatment(db,g$id,value)
      if (target$kind=="thaw") detail$operation$treatment <- value
    } else {
      if (nrow(children) || nrow(query(db,"SELECT 1 FROM events WHERE group_id=? AND kind='freeze'",g$id)))
        invalid(field,"Later groups or frozen stock depend on this cell line and vessel type.")
      if (field=="vessel_id") {
        old <- destination_vessel(db,g$vessel_id)
        vessel <- destination_vessel(db,value)
        fields[[i]]$previous_name <- old$name
        fields[[i]]$previous_unit <- old$unit
        fields[[i]]$replacement_name <- vessel$name
        fields[[i]]$replacement_unit <- vessel$unit
        if (old$unit!=vessel$unit) {
          later <- later_inventory_records(db,g$id,target$event_order)
          fields[[i]]$impact <- lapply(later,function(e)
            list(group_id=g$id,label=after$group_label %||% g$label,
                 metric=paste("Unit",inventory_record_label(e),sep=" · "),
                 previous=old$unit,replacement=vessel$unit))
        }
        execute(db,"UPDATE culture_groups SET vessel_id=? WHERE id=?",value,g$id)
        if (target$kind=="thaw") {
          detail$operation$vessel_id <- value
          detail$changes$quantity_unit <- vessel$unit
        }
      } else if (field=="cell_line_id") {
        if (!nrow(query(db,"SELECT 1 FROM cell_lines WHERE id=?",value))) invalid(field,"Choose a cell line.")
        execute(db,"UPDATE episodes SET cell_line_id=? WHERE id=?",value,g$episode_id)
        if (target$kind=="thaw") detail$operation$cell_line_id <- detail$changes$cell_line_id <- value
      }
    }
    impact <- c(impact,fields[[i]]$impact)
  }
  if (!is.null(detail)) execute(db,"INSERT INTO event_details VALUES (?,?)
    ON CONFLICT(event_id) DO UPDATE SET detail_json=excluded.detail_json",f$event_id,json(detail))
  list(fields=fields,required=nrow(children)>0,impact=impact,
       group_ids=vapply(impact,`[[`,"","group_id"))
}

apply_edit_fields <- function(db,f,values) {
  result <- if (is.null(values$branch)) list() else
    apply_branch_edit(db,f,values$branch,values$dest_ids)
  if (!is.null(values$birth)) result <- edit_birth(db,f,values$birth)
  # A Feed's time and medium jointly determine what its split children inherit.
  # Propagate only the final result, independent of the order of the form fields.
  keys <- vapply(values$fields,`[[`,"","field")
  deferred <- head(which(keys %in% c("medium","occurred_at")),-1L)
  for (i in seq_along(values$fields)) {
    replacement <- values$fields[[i]]
    op <- validate_fields(c(list(kind="correct",event_id=f$event_id,group_id=f$group$id),replacement),
                          operation_schemas$correct)
    ch <- prepare_correction(db,op,group_snapshot(db,f$group$id))$changes
    defer <- ch$target_kind=="feed" && i %in% deferred
    ch$impact <- apply_correction(db,ch,f$group$id,defer_medium=defer)
    result$fields <- c(result$fields,list(ch))
    result$impact <- c(result$impact,ch$impact)
  }
  if (!length(result$fields)) invalid("record","No changes to save.")
  result
}

review_edit <- function(db,f,values) {
  edit_conflict(db,f)
  execute(db,"SAVEPOINT record_review")
  on.exit({
    execute(db,"ROLLBACK TO record_review")
    execute(db,"RELEASE record_review")
  })
  result <- apply_edit_fields(db,f,values)
  result$required <- isTRUE(result$required) || length(result$removed)>0 || length(result$impact)>0
  result$links <- edit_plan_preview(db,edit_plan_scope(db,f$event_id,result$impact))
  result
}

commit_edit <- function(db,f,values,ctx,routes=NULL) {
  write_transaction(db,{
    edit_conflict(db,f)
    result <- apply_edit_fields(db,f,values)
    scope <- edit_plan_scope(db,f$event_id,result$impact)
    route_pending_items(db,scope$affected,scope$children,routes)
    save_edit_fields(db,f,result,values$editor,values$reason,ctx)
    result
  })
}
