# Keep the anchor and the affected rows in one read. A date-only anchor
# includes its entire day. A specific time leaves untimed rows that day alone.
plan_shift_preview <- function(db,a,zone) {
  days <- a$days
  if (!is.numeric(days) || length(days)!=1L || !is.finite(days) || days<1 || days!=floor(days))
    invalid("Days","Enter a positive whole number of days.")
  rows <- query(db,paste(plan_select,"
    JOIN plan_items anchor ON anchor.plan_id=i.plan_id
    WHERE anchor.id=? AND anchor.status='pending' AND i.status='pending'
      AND (i.day>anchor.day OR (i.day=anchor.day AND (anchor.time IS NULL OR i.time>=anchor.time)))
    ORDER BY i.day,i.time,i.rowid"),plan_id_value(a$id))
  if (!nrow(rows)) invalid("schedule","Choose a pending item with a date.")
  plan_validate_revision(list(revision=rows$revision[rows$id==a$id]),a$revision)

  # Add calendar days rather than elapsed hours across daylight-saving changes.
  dates <- as.Date(rows$day)
  if (days>as.numeric(as.Date("9999-12-31")-max(dates)))
    invalid("Days","The postponed schedule would extend beyond 9999-12-31.")
  rows$new_day <- format(dates+days,"%Y-%m-%d")
  entries <- lapply(plan_records(rows),function(i) {
    plan_schedule(i$new_day,i$time,zone)
    i$title <- i$title %||% plan_kinds[[i$kind]]
    i
  })
  list(entries=entries,plan_id=entries[[1]]$plan_id,plan_name=entries[[1]]$plan_name,days=as.integer(days))
}

# plan_write owns the transaction. Recompute the scope under the write lock
# so even a newly added item has to be reviewed before anything is rescheduled.
plan_shift_apply <- function(db,a,zone,reason=NULL) {
  shift <- plan_shift_preview(db,a,zone)
  ids <- vapply(shift$entries,`[[`,"","id")
  if (!is_object(a$versions) || !setequal(ids,names(a$versions)))
    invalid("schedule","The affected items changed. Preview the schedule again.")
  for (i in shift$entries) plan_validate_revision(i,a$versions[[i$id]])
  action <- paste("Postponed by",shift$days,if (shift$days==1L) "day" else "days")
  for (i in shift$entries)
    plan_change(db,i$id,i$revision,list(day=i$new_day),action,reason)
  list(count=length(ids))
}
