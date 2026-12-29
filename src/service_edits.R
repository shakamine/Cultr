# These edits need the same episode or branch replay as the History editor.
# Only the original record's owner and a field-specific replacement are public.
record_edit_fields <- list(
  register_group=c("culture_start","group_label","cell_line_id","vessel_id","initial_treatment",seed_keys,names(culture_fields)),
  thaw=c("occurred_at","group_label","vessel_id","initial_treatment","cells_per_vial","measurement","cell_line_id",names(culture_fields)),
  freeze="measurement",passage=c("measurement","destinations","freeze"),split_group="destinations")

record_edit_input <- function(db,f,op,draft_id) {
  kind <- f$kind
  field <- op$field
  if (field=="cell_line_id" && !is.null(f$target$detail$stock_id))
    invalid("field","A Thaw from registered stock keeps the stock's cell line.")
  replacement_fields(op)
  clear <- isTRUE(op$clear_value)
  if (clear && !field %in% c("culture_start","initial_treatment",seed_keys,"cells_per_vial","measurement","freeze","volume_per_vessel_ml"))
    input_error("field","This field cannot be cleared.",edit_labels[[field]])
  value <- op[[replacement_key(field)]]
  if (field=="destinations")
    return(destination_edit(db,f,value,draft_id))
  if (field=="measurement" && !clear && !length(value))
    invalid("replacement_measurement","Enter a measurement or use clear_value.")
  if (kind=="passage") {
    original <- f$target$detail$operation
    if (field=="freeze") original$freeze <- value
    else original <- c(original[setdiff(names(original),names(counter_fields))],value)
    f$destination_ids <- vapply(f$target$detail$children,`[[`,"","group_id")
    values <- list(branch=original,dest_ids=seq_along(f$destination_ids))
  } else if (field=="measurement") {
    values <- list(measurement=value)
  } else {
    if (field=="initial_treatment" && !clear) value <- validate_string(value,field,string_field())
    values <- list(birth=stats::setNames(list(value),field))
  }
  list(f=f,values=values)
}

plan_record_edit <- function(db,op,group,target,draft_id) {
  if (!is.null(op$replacement_at)) op$replacement_at <- performed_date(op$replacement_at,"replacement_at")
  f <- list(kind=target$kind,group=group,event_id=target$id,target=target,version=change_version(db))
  edit <- record_edit_input(db,f,op,draft_id)
  edit$values$editor <- op$performed_by
  edit$values$reason <- op$reason
  review <- review_edit(db,edit$f,edit$values)
  # Match simple corrections while exposing all effects of a structural edit.
  changes <- review$fields[[1]]
  changes$target_event_id <- target$id
  changes$target_kind <- target$kind
  changes$target_at <- target$occurred_at
  changes$reason <- op$reason
  changes$impact <- review$impact
  changes$added <- review$added
  changes$removed <- review$removed
  changes$pending_items <- review$links$affected
  changes$canceled_items <- review$canceled_items
  if (length(review$fields)>1L) changes$fields <- review$fields
  warnings <- review$warnings
  if (target$kind=="passage") {
    changes$allocations <- review$allocations
    warnings <- c(warnings,allocation_warnings(review))
  }
  if (op$field=="measurement") {
    changes$measurement <- review$measurement
    reading <- c(list(kind=target$kind),op$replacement_measurement)
    warnings <- c(warnings,missing_detail_warnings(list(operation=reading)))
  }
  if (op$field=="freeze") {
    if (isTRUE(op$clear_value)) warnings <- c(warnings,list("The combined frozen stock will be removed."))
    else if (is.null(op$replacement_freeze$label)) warnings <- c(warnings,list("Missing stock label"))
  }
  if (length(review$removed)) warnings <- c(warnings,list("The listed destinations will be removed."))
  list(operation=op,expected_revision=group$revision,changes=changes,warnings=unique(warnings),edit=edit)
}

canceled_item_warning <- "These items will stay canceled and become unassigned. They will need review if restored."

# A linked Freeze item may also appear among the pending items after replay.
review_edit_schedule <- function(changes) {
  items <- c(changes$pending_items,changes$canceled_items)
  linked <- unlist(lapply(changes$impact,`[[`,"plan_item_id"),use.names=FALSE)
  ids <- c(changes$linked$id,linked,vapply(items,`[[`,"","id"))
  check_plan_count(length(unique(ids)))
  c(if (length(changes$pending_items)) list("Pending items on ended groups will need review in Plans."),
    if (length(changes$canceled_items)) list(canceled_item_warning))
}

apply_planned_edit <- function(db,plan,ctx) {
  f <- plan$edit$f
  values <- plan$edit$values
  result <- apply_edit_fields(db,f,values)
  ids <- save_record_edit(db,f,result,values,ctx)
  receipt <- list(kind="correct",entity_id=f$group$id,event_id=ids[[1]],target_event_id=f$event_id)
  if (length(ids)>1L) receipt$correction_ids <- as.list(ids)
  receipt$added <- result$added
  receipt$removed <- result$removed
  if (plan$operation$field=="freeze") receipt$stock_id <- read_detail(db,f$event_id)$stock_id
  receipt
}
