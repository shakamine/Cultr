destination_change_schema <- function() {
  fields <- destination$properties
  # Edits distinguish an omitted field from an explicit clear.
  for (key in inherited_destination_fields) fields[[key]] <- string_field()
  flag <- list(type="boolean",enum=list(TRUE))
  fields <- c(list(group_id=c(id_field,list(description="Existing child group ID. Omit to add a destination.")),
                   remove=c(flag,list(description="Supply only group_id and remove to delete a destination."))),
              fields,list(clear_dose=flag,clear_medium=flag,clear_location=flag,clear_treatment=flag))
  # A replacement can remove 50 existing rows and add 50 new rows.
  schema <- array_field(schema_object(fields),max=100L)
  schema$description <- paste(
    "Change each child at most once. Unmentioned destinations stay unchanged.",
    "New rows require label and quantity. Split accepts only those two values.",
    "New Passage rows also require vessel_id and mode. They inherit the primary source's recorded culture mode, medium and location, and its default volume for the same suspension vessel type.",
    "Switching to adherent clears the volume. When changing vessel type, supply a volume to retain it or use clear_volume_per_vessel_ml to leave it blank.",
    "To clear an optional value, set its clear_* flag to true and omit the corresponding value.")
  schema
}

# Keep the original positions for apply_branch_edit, even when an earlier row
# is removed. New IDs must be identical in the rolled-back preview and commit.
destination_edit <- function(db,f,changes,draft_id) {
  if (!f$kind %in% branch_kinds || is_rename_only(f$target$detail))
    invalid("event_id","Choose a Passage or Split record to edit destinations.")
  detail <- f$target$detail
  op <- detail$operation
  original <- vapply(detail$children,`[[`,"","group_id")
  f$destination_ids <- original
  positions <- seq_along(original)
  requested <- vapply(changes,function(row) row$group_id %||% NA_character_,"")
  if (anyDuplicated(requested[!is.na(requested)]))
    invalid("group_id","Supply only one change per destination.")
  template <- NULL
  for (i in seq_along(changes)) {
    change <- changes[[i]]
    new <- is.na(requested[i])
    pos <- match(requested[i],original)
    if (!new && is.na(pos)) invalid("group_id","Choose a child group from this record.")
    flags <- grep("^(remove$|clear_)",names(change),value=TRUE)
    for (flag in flags) if (!isTRUE(change[[flag]]))
      invalid(flag,"Set the flag to true or omit it.")
    if (isTRUE(change$remove)) {
      if (new || length(change)!=2L) invalid("remove","Supply only the child group ID and remove.")
      positions <- positions[positions!=pos]
      next
    }
    change$group_id <- NULL
    if (f$kind=="split_group" && length(setdiff(names(change),names(split_destination$properties))))
      invalid("destination_changes","Only label and quantity can be edited on a Split destination.")
    clear <- sub("^clear_","",flags)
    change[flags] <- NULL
    if (length(intersect(clear,names(change))))
      invalid("destination_changes","Choose either a replacement value or its clear flag.")
    if (new) {
      if (!scalar_text(draft_id) || !nzchar(draft_id))
        invalid("draft_id","Preview again before adding a destination.")
      if (length(setdiff(clear,c(inherited_destination_fields,"volume_per_vessel_ml"))))
        invalid("destination_changes","Only inherited values can be cleared on a new destination.")
      row <- change
      if (f$kind=="passage") {
        if (is.null(template)) template <- branch_edit_template(db,detail)
        row <- passage_outputs(list(row),template)[[1]]
      }
      id <- substr(digest::digest(paste(draft_id,i),algo="sha256",serialize=FALSE),1L,32L)
      f$destination_ids <- c(f$destination_ids,id)
      pos <- length(f$destination_ids)
      positions <- c(positions,pos)
    } else {
      row <- op$outputs[[pos]]
      if (!is.null(change$mode) && change$mode!=row$mode && !is.null(row$dose) &&
          is.null(change$dose) && !"dose" %in% clear)
        invalid("dose","Changing the method changes the units. Supply a new dose or set clear_dose.")
      # Mirror the vessel picker for a saved suspension destination. Keep
      # a distinct operator-entered volume unless the patch overrides it.
      if (identical(row$culture_mode,"suspension") && !is.null(change$vessel_id) &&
          change$vessel_id!=row$vessel_id && is.null(change$volume_per_vessel_ml)) {
        if (is.null(template)) template <- branch_edit_template(db,detail)
        if (identical(change$vessel_id,template$vessel_id))
          row$volume_per_vessel_ml <- row$volume_per_vessel_ml %||% template$volume_per_vessel_ml
        else if (isTRUE(row$volume_per_vessel_ml==template$volume_per_vessel_ml))
          row$volume_per_vessel_ml <- NULL
      }
      row[names(change)] <- change
      if (identical(change$culture_mode,"adherent") && is.null(change$volume_per_vessel_ml))
        row$volume_per_vessel_ml <- NULL
    }
    row[clear] <- NULL
    if ("treatment" %in% clear && is.null(change$ongoing)) row$ongoing <- NULL
    if (!new && json(row)==json(op$outputs[[pos]]))
      invalid("destination_changes",sprintf('No changes to destination "%s".',row$label))
    op$outputs[[pos]] <- row
  }
  op$outputs <- op$outputs[positions]
  list(f=f,values=list(branch=op,dest_ids=positions))
}
