archive_reason <- "Archived group label"

# The caller has checked the proposed labels inside the batch transaction.
# Source labels resolve by ID at read time. Update only the destination used
# by History and by subsequent edits to the group's creation record.
archive_rename <- function(db,id,label,operator,batch_id) {
  group <- require_group(db,id)
  if (group$status!="ended") invalid("group_id","Only ended cultures can be archived.")
  birth <- group_creation_event(db,id)
  # A later Regroup has its own name change in History. Keep the original
  # destination intact so the creation record still leads into that change.
  if (birth$kind!="register_group" && !group_has_rename(db,id)) {
    detail <- read_detail(db,birth$id)
    i <- match(id,vapply(detail$children,`[[`,"","group_id"))
    if (is.na(i)) invalid("record","The original destination could not be found.")
    detail$children[[i]]$label <- label
    if (birth$kind=="thaw") {
      detail$changes$destination <- detail$operation$label <- label
    } else {
      detail$operation$outputs[[i]]$label <- label
      if (birth$kind=="passage") detail$changes$allocations[[i]]$label <- label
      else detail$changes$successors[[i]]$label <- label
    }
    write_detail(db,birth$id,detail)
  }
  execute(db,"UPDATE culture_groups SET label=? WHERE id=?",label,id)
  # The correction belongs to the renamed group even when its creation
  # event is a shared transfer recorded on a parent.
  form <- list(group=group,event_id=birth$id,target=birth)
  change <- list(field="group_label",previous=group$label,replacement=label,archived=TRUE)
  ctx <- list(channel="shiny",client="Cultr archive")
  save_edit_fields(db,form,list(fields=list(change)),operator,archive_reason,ctx,batch_id)
}
