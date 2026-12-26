# Keep the anchor and the affected rows in one read. A date-only anchor
# includes its entire day. A specific time leaves untimed rows that day alone.
plan_shift_scope <- function(db,a,zone) {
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
  items <- plan_records(rows)
  new_days <- format(dates+days,"%Y-%m-%d")
  for (k in seq_along(items)) plan_schedule(new_days[k],items[[k]]$time,zone)
  list(ids=rows$id,items=items,new_days=new_days,days=as.integer(days))
}

# Keep preview fields out of the original records used for the audit.
plan_shift_preview <- function(db,a,zone) with_preview(db,{
  shift <- plan_shift_scope(db,a,zone)
  # Run the proposed dates through the same dependency check as Save. Show
  # conflicts across plans, but never extend the shift to a different plan.
  before <- plan_dependencies(db)
  linked <- !is.na(before$producer)
  conflicts <- if (any(shift$ids %in% c(before$id[linked],before$producer[linked]))) {
    shift_plan_items(db,shift)
    issues <- plan_dependency_issues(before,plan_dependencies(db))
    lapply(seq_len(nrow(issues)),function(k) {
      i <- plan_item(db,issues$id[k])
      i$start <- issues$start_day[k]
      i$start_time <- issues$start_time[k]
      i
    })
  } else list()
  entries <- lapply(seq_along(shift$items),function(k) {
    i <- shift$items[[k]]
    i$new_day <- shift$new_days[k]
    i$title <- i$title %||% plan_kinds[[i$kind]]
    i
  })
  list(entries=entries,plan_id=entries[[1]]$plan_id,plan_name=entries[[1]]$plan_name,
       days=shift$days,conflicts=conflicts)
})

# plan_write owns the transaction. Recompute the scope under the write lock
# so even a newly added item has to be reviewed before anything is rescheduled.
plan_shift_apply <- function(db,a,zone,reason=NULL) {
  shift <- plan_shift_scope(db,a,zone)
  check_plan_versions(shift$items,a$versions)
  shift_plan_items(db,shift,reason)
}

shift_plan_items <- function(db,shift,reason=NULL) {
  action <- paste("Postponed by",shift$days,if (shift$days==1L) "day" else "days")
  for (k in seq_along(shift$items)) {
    i <- shift$items[[k]]
    plan_change(db,i$id,i$revision,list(day=shift$new_days[k]),action,reason,before=i)
  }
  list(count=length(shift$items))
}
