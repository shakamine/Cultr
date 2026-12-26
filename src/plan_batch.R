# Consider only starts that can cover all the affected follow-ups of a group.
required_starts <- function(db,issues,restoring) {
  starts <- query(db,"SELECT d.planned_id,i.id,i.day,i.time
    FROM plan_destinations d JOIN plan_items i ON i.id=d.item_id
    WHERE i.status='canceled' AND d.planned_id IN (SELECT value FROM json_each(?))",
    json(as.list(unique(issues$planned_id))))
  starts <- starts[!starts$id %in% restoring,]
  unique(vapply(split(issues,issues$planned_id),function(group) {
    candidates <- starts[starts$planned_id==group$planned_id[1],]
    # An undated start cannot override a later dated start that is still active.
    if (!is.na(group$producer[1])) candidates <- candidates[!is.na(candidates$day),]
    for (k in seq_len(nrow(group))) {
      late <- before_plan_start(group$day[k],group$time[k],candidates$day,candidates$time)
      candidates <- candidates[!late,]
    }
    if (!nrow(candidates)) invalid_plan_dependency(group[1,])
    if (nrow(candidates)>1L)
      invalid("schedule","Several canceled starts match. Select the intended start together with its follow-ups.")
    candidates$id
  },""))
}

check_plan_versions <- function(items,versions) {
  ids <- vapply(items,`[[`,"","id")
  if (!is_object(versions) || !setequal(ids,names(versions)))
    invalid("schedule","The affected items changed. Preview the schedule again.")
  for (i in items) plan_validate_revision(i,versions[[i$id]])
}

# Undo may only restore this cancellation. Check the reverse change against
# the same dependency rules as Restore, including previously broken links.
plan_undo_warning <- function(db,items,before,after) {
  ids <- unique(unlist(lapply(items,plan_group_ids)))
  if (!length(ids)) return(NULL)
  if (nrow(plan_dependency_issues(after,before)))
    return("A follow-up would lack a valid start. Review the start and follow-up together under Canceled.")
  # Check labels after the cancellation. A pending sibling may still hold one.
  groups <- plan_reservations(db)
  tryCatch({
    for (id in ids) reserve_saved_group(db,groups,id)
    NULL
  },cultr_error=function(e) e$message)
}

# Preview runs the same changes and rolls them back. Confirm recomputes
# related items under the write lock and requires the exact reviewed revisions.
plan_batch <- function(db,a,preview=FALSE) {
  action <- a$action
  if (!scalar_text(action) || !action %in% c("cancel","restore","transfer") ||
      !is_object(a$versions) || !length(a$versions))
    invalid("schedule","Select the items to change.")
  reason <- plan_text(a$reason,"Reason",2000)
  read <- function(ids) plan_records(query(db,paste(plan_select,
    "WHERE i.id IN (SELECT value FROM json_each(?)) ORDER BY i.day IS NULL,i.day,i.time,i.rowid"),
    json(as.list(ids))))
  items <- if (is.null(a$plan_id)) read(names(a$versions)) else {
    if (action!="cancel") invalid("schedule","Select the canceled items to restore.")
    plan_records(query(db,paste(plan_select,
      "WHERE i.plan_id=? AND i.status='pending' ORDER BY i.day IS NULL,i.day,i.time,i.rowid"),
      plan_id_value(a$plan_id)))
  }
  check_plan_versions(items,a$versions)
  if (action=="transfer") {
    if (any(vapply(items,function(i) i$status!="pending",TRUE)))
      invalid("schedule","Only pending items can move to another plan.")
    target <- if (is.null(a$target)) new_plan(db,plan_text(a$name,"Plan name"),items) else pending_plan(db,a$target)
    moving <- Filter(function(i) i$plan_id!=target,items)
    if (!length(moving)) invalid("Plan","Choose a different plan.")
    for (i in moving) plan_change(db,i$id,i$revision,list(plan_id=target),"Moved to plan",reason,before=i)
    return(list(count=length(moving)))
  }
  before <- plan_dependencies(db)
  cancel <- action=="cancel"
  reservations <- if (!cancel && length(unlist(lapply(items,plan_group_ids)))) plan_reservations(db)
  expected <- if (cancel) "pending" else "canceled"
  status <- if (cancel) "canceled" else "pending"
  for (i in items) {
    if (i$status!=expected) invalid("schedule",paste(plan_item_summary(i),"is no longer",expected))
  }
  related <- list()
  affected <- names(a$versions)
  repeat {
    # A follow-up may also define the next group, even in a different plan.
    after <- plan_dependencies(db,affected,status)
    issues <- plan_dependency_issues(before,after)
    if (!nrow(issues)) break
    ids <- if (cancel) issues$id else required_starts(db,issues,affected)
    affected <- c(affected,ids)
    related <- c(related,read(ids))
  }
  if (!preview && (length(related) || length(a$related))) check_plan_versions(related,a$related)
  all <- c(items,related)
  for (i in all) plan_update(db,i,i$revision,list(status=status),reservations)
  warning <- if (cancel) plan_undo_warning(db,all,before,after)
  if (preview) return(list(related=related,undo_warning=warning))
  if (!identical(warning,a$undo_warning))
    invalid("schedule","Undo availability changed. Preview the cancellation again.")
  for (i in all) plan_audit(db,i$id,if (cancel) "Canceled" else "Restored",i,reason)
  list(versions=stats::setNames(lapply(all,function(i) i$revision+1L),vapply(all,`[[`,"","id")))
}
