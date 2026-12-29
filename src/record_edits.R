# A record edit can change several fields together. Keep one audit row per field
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
    invalid("record",sprintf('Records changed. Reopen the %s for "%s" in History to review the latest values.',
                            time_action(f$target$kind),f$group$label))
}

# An edit can touch the same Split child through several fields.
bump_edit_revisions <- function(db,groups,impact) {
  ids <- unique(c(groups,vapply(impact,`[[`,"","group_id")))
  execute(db,"UPDATE culture_groups SET revision=revision+1 WHERE id=?",ids)
}

# The caller advances change_state once per save, including a batch of groups.
save_edit_fields <- function(db,f,changes,editor,reason,ctx,batch=new_id(db)) {
  now <- utc_now()
  owner <- group_snapshot(db,f$group$id)
  ids <- character()
  for (ch in changes$fields) {
    op <- list(kind="correct",group_id=owner$id,event_id=f$event_id,field=ch$field,performed_by=editor,reason=reason)
    id <- insert_event(db,owner$id,op,owner$quantity,owner$revision,ctx,now)
    ids <- c(ids,id)
    ch$target_event_id <- f$event_id
    ch$target_kind <- f$target$kind
    ch$target_at <- f$target$occurred_at
    ch$reason <- reason
    execute(db,"INSERT INTO event_corrections(correction_event_id,target_event_id,field,before_json,after_json,reason)
      VALUES(?,?,?,?,?,?)",id,f$event_id,ch$field,json(ch$previous),json(ch$replacement),reason)
    execute(db,"INSERT INTO edit_batches VALUES (?,?)",id,batch)
    execute(db,"INSERT INTO event_details VALUES (?,?)",id,json(list(operation=op,changes=ch)))
    if (length(ch$impact))
      execute(db,"INSERT OR IGNORE INTO correction_groups VALUES (?,?)",
              rep(id,length(ch$impact)),vapply(ch$impact,`[[`,"","group_id"))
  }
  bump_edit_revisions(db,c(owner$id,changes$group_ids),changes$impact)
  invisible(ids)
}

# A registration and a Thaw each start an episode. All Split groups share
# that start, and one of their Passages can be logged by a different parent.
revise_episode_start <- function(db,g,target,ch) {
  value <- ch$replacement
  thaw <- target$kind=="thaw"
  if (thaw) check_stock_time(db,target$detail$stock_id,g$label,value,target$event_order)
  if (!is.null(value)) {
    later <- query(db,"WITH members AS (SELECT id FROM culture_groups WHERE episode_id=?)
      SELECT e.kind,e.occurred_at,g.label FROM events e JOIN culture_groups g ON g.id=e.group_id
      WHERE e.id!=? AND e.kind!='correct' AND (e.group_id IN members OR
        e.id IN (SELECT event_id FROM group_relations WHERE parent_id IN members AND relation='passage'))
      ORDER BY e.rowid",g$episode_id,target$id)
    check_not_after(g,if (thaw) "thaw" else "culture_start",value,later,ch$field)
  }
  precision <- if (is.null(value)) "unknown" else if (day_only(value)) "date" else "second"
  execute(db,"UPDATE episodes SET started_at=?,started_on=?,start_precision=? WHERE id=?",
          if (precision=="second") value,if (precision=="date") value,precision,g$episode_id)
  if (thaw) {
    revise_event_time(db,ch)
    if (!is.null(target$detail$stock_id))
      execute(db,"UPDATE frozen_stocks SET revision=revision+1 WHERE id=?",target$detail$stock_id)
  } else {
    refresh_day_order(db,target$event_order,c(ch$previous,value),ch$field,"culture_start")
  }
  related <- records(query(db,"SELECT id,label FROM culture_groups WHERE episode_id=? AND id!=? ORDER BY rowid",
                           g$episode_id,g$id))
  lapply(related,function(row) list(group_id=row$id,label=row$label,metric="Culture start",
                                   previous=ch$previous,replacement=value))
}

edit_birth <- function(db,f,after) {
  g <- f$group
  target <- f$target
  before <- list(group_label=g$label,vessel_id=g$vessel_id,cell_line_id=g$cell_line_id,
                 initial_treatment=g$treatment,
                 culture_mode=g$culture_mode,volume_per_vessel_ml=g$volume_per_vessel_ml,
                 culture_start=utc_minute(g$started_at %||% g$started_on))
  # Changing back to adherent also removes the default. Review and audit
  # both values, then write them together to keep the group consistent.
  settings <- names(culture_fields)
  if (any(settings %in% names(after))) {
    if (identical(after$culture_mode,"adherent") && is.null(after$volume_per_vessel_ml))
      after["volume_per_vessel_ml"] <- list(NULL)
    updated <- culture_settings(after,g$culture_mode)
    if (!"volume_per_vessel_ml" %in% names(after)) updated$volume_per_vessel_ml <- g$volume_per_vessel_ml
    if ("culture_mode" %in% names(after)) after$culture_mode <- updated$culture_mode
  }
  if (target$kind=="register_group") {
    seed <- registration_seed(target$detail,g$culture_mode)
    before <- c(before,seed)
    replacement <- intersect(names(after),seed_keys)
    if (length(replacement)) {
      if (any(!vapply(after[replacement],is.null,TRUE))) {
        for (key in setdiff(names(seed),replacement)) after[key] <- list(NULL)
      }
      for (key in intersect(names(after),seed_keys)) seed[[key]] <- after[[key]]
    }
    registration_seed(seed,after$culture_mode %||% g$culture_mode)
  }
  if (is.null(g$started_at %||% g$started_on)) before$culture_start <- NULL
  if (target$kind=="thaw") {
    before$cells_per_vial <- target$detail$operation$cells_per_vial
    before$occurred_at <- target$occurred_at
  }
  if ("occurred_at" %in% names(after)) {
    if (target$kind!="thaw" || !scalar_text(after$occurred_at) || !nzchar(after$occurred_at))
      invalid("occurred_at","Choose the Thaw date.")
    after$occurred_at <- performed_date(after$occurred_at,"occurred_at")
  }
  fields <- list()
  for (key in names(after)) {
    value <- after[[key]]
    if (key=="group_label") value <- validate_string(value,key,string_field())
    if (json(before[[key]])==json(value)) next
    fields[[length(fields)+1L]] <- list(field=key,previous=before[[key]],replacement=value)
  }
  if (!length(fields)) return(list())
  first_child <- query(db,"SELECT g.label,e.kind,e.occurred_at FROM group_relations r
    JOIN culture_groups g ON g.id=r.child_id JOIN ordered_events e ON e.id=r.event_id
    WHERE r.parent_id=? ORDER BY e.sort_at,e.rowid,r.rowid LIMIT 1",g$id)
  detail <- target$detail
  if (any(vapply(fields,function(ch) ch$field %in% settings,TRUE))) {
    execute(db,"UPDATE culture_groups SET culture_mode=?,volume_per_vessel_ml=? WHERE id=?",
      updated$culture_mode,updated$volume_per_vessel_ml,g$id)
    if (target$kind=="thaw") for (key in settings)
      detail$operation[[key]] <- detail$changes[[key]] <- updated[[key]]
  }
  impact <- list()
  for (i in seq_along(fields)) {
    ch <- fields[[i]]
    field <- ch$field
    value <- ch$replacement
    if (field %in% settings) next
    if (field=="group_label") {
      if (group_has_rename(db,g$id))
        invalid(field,"This group was renamed. Use Regroup to change its current label.")
      name <- value
      stored <- stored_group_labels(db)
      stored <- stored[stored$id!=g$id,,drop=FALSE]
      # Registration may intentionally match a planned group for later assignment.
      if (target$kind=="thaw") check_label_availability(db,name,stored=stored,
        reserved=planned_label_keys(db,thaw_event=target$id))
      else if (group_label_status(db,name,stored=stored)=="taken")
        invalid(field,sprintf('Group label "%s" is already in use. Choose another label.',name))
      execute(db,"UPDATE culture_groups SET label=? WHERE id=?",name,g$id)
      if (target$kind=="thaw") detail$changes$destination <- detail$children[[1]]$label <- detail$operation$label <- name
    } else if (field %in% c("culture_start","occurred_at")) {
      if (target$kind=="thaw") {
        ch$target_event_id <- target$id
        ch$target_kind <- "thaw"
        detail$operation$occurred_at <- value
      }
      ch$impact <- revise_episode_start(db,g,target,ch)
      fields[[i]] <- ch
    } else if (field=="cells_per_vial") {
      if (!is.null(value)) validate_fields(list(cells_per_vial=value),schema_object(list(cells_per_vial=nonnegative_field)))
      detail$operation$cells_per_vial <- detail$changes$cells_per_vial <- value
    } else if (field %in% seed_keys) {
      if (!is.null(value)) validate_fields(stats::setNames(list(value),field),schema_object(seed_properties))
      detail <- detail %||% object()
      detail[[field]] <- value
    } else if (field=="initial_treatment") {
      fields[[i]]$impact <- update_episode_condition(db,g$id,"treatment",value)
      if (target$kind=="thaw") detail$operation$treatment <- value
    } else {
      if (nrow(first_child))
        invalid(field,sprintf('Cannot change the %s for "%s". %s on %s already created group "%s".',
                              tolower(validation_label(field)),g$label,time_action(first_child$kind),
                              local_time(first_child$occurred_at,display_zone()),first_child$label))
      frozen <- query(db,"SELECT occurred_at FROM ordered_events WHERE group_id=? AND kind='freeze' ORDER BY sort_at LIMIT 1",g$id)
      if (nrow(frozen))
        invalid(field,sprintf('Cannot change the %s for "%s". Frozen stock was recorded on %s.',
                              tolower(validation_label(field)),g$label,local_time(frozen$occurred_at,display_zone())))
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
  list(fields=fields,required=nrow(first_child)>0 || any(vapply(fields,function(ch) ch$field=="occurred_at",TRUE)),impact=impact)
}

apply_edit_fields <- function(db,f,values) {
  result <- if (is.null(values$branch)) list() else
    apply_branch_edit(db,f,values$branch,values$dest_ids)
  if (!is.null(values$birth)) result <- edit_birth(db,f,values$birth)
  if ("measurement" %in% names(values) && f$target$kind %in% c("freeze","thaw")) {
    reading <- values$measurement
    if (!is.null(reading)) reading <- validate_fields(reading,schema_object(counter_fields))
    prior <- f$target$detail$changes$measurement$input
    if (json(prior)!=json(reading)) {
      # A label or vessel edit in this batch may already have updated the detail.
      detail <- read_detail(db,f$event_id)
      keep <- setdiff(names(detail$operation),names(counter_fields))
      detail$operation <- c(detail$operation[keep],reading)
      detail$changes$measurement <- measurement(detail$operation)
      result$measurement <- detail$changes$measurement
      write_detail(db,f$event_id,detail)
      change <- list(field="measurement",previous=prior,replacement=reading)
      result$fields <- c(result$fields,list(change))
    }
  }
  # A Feed's time and medium jointly determine what its split children inherit.
  # Propagate only the final result, independent of the order of the form fields.
  keys <- vapply(values$fields,`[[`,"","field")
  deferred <- head(which(keys %in% c("medium","occurred_at")),-1L)
  for (i in seq_along(values$fields)) {
    replacement <- values$fields[[i]]
    ch <- tryCatch({
      op <- validate_fields(c(list(kind="correct",event_id=f$event_id,group_id=f$group$id),replacement),
                            operation_schemas$correct)
      prepare_correction(db,op,group_snapshot(db,f$group$id))$changes
    },cultr_error=function(e) {
      # Several different controls send the same replacement key.
      if (identical(e$field,"field") || startsWith(e$field %||% "","replacement_"))
        e$correction <- replacement$field
      stop(e)
    })
    defer <- ch$target_kind=="feed" && i %in% deferred
    ch$impact <- apply_correction(db,ch,f$group$id,defer_medium=defer)
    result$fields <- c(result$fields,list(ch))
    result$impact <- c(result$impact,ch$impact)
  }
  if (!length(result$fields)) invalid("record","No changes to save. Edit a value or choose Cancel.")
  result
}

review_edit <- function(db,f,values) {
  edit_conflict(db,f)
  with_preview(db,{
    result <- apply_edit_fields(db,f,values)
    for (ch in result$fields)
      result$warnings <- c(result$warnings,correction_warnings(db,ch))
    result$required <- isTRUE(result$required) || !is.null(result$shortfall) ||
      length(result$removed)>0 || length(result$impact)>0
    result$links <- edit_plan_preview(db,edit_plan_scope(db,f$event_id,result$impact))
    result
  })
}

save_record_edit <- function(db,f,result,values,ctx,routes=NULL) {
  scope <- edit_plan_scope(db,f$event_id,result$impact)
  route_pending_items(db,scope$affected,scope$children,routes)
  save_edit_fields(db,f,result,values$editor,values$reason,ctx)
}

commit_edit <- function(db,f,values,ctx,routes=NULL) {
  write_transaction(db,{
    edit_conflict(db,f)
    result <- apply_edit_fields(db,f,values)
    if (!identical(result$canceled_items,values$canceled_items))
      cultr_error("CONFLICT","Canceled plan items changed. Preview the edit again.","record")
    save_record_edit(db,f,result,values,ctx,routes)
    execute(db,"UPDATE change_state SET version=version+1 WHERE singleton=1")
    result
  })
}
