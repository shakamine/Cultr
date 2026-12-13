# Hash the effective selection before paging. Changes to excluded fields or
# unrelated groups can leave a read in progress, including a late plan link.
review_id <- function(snapshot) {
  snapshot$exported_at <- NULL
  digest::digest(enc2utf8(json(snapshot)),algo="sha256",serialize=FALSE)
}

review_snapshot <- function(db,a) {
  scope <- a$scope %||% "current"
  if (scope!="previous" && !is.null(a$passages))
    invalid("passages","Use passages only with the previous scope.")
  summary_only <- isTRUE(a$summary_only)
  offset <- a$offset %||% 0L
  if (summary_only && (offset>0L || !is.null(a$limit)))
    invalid("summary_only","Omit pagination when requesting a summary.")
  if (offset>0L && is.null(a$snapshot_id))
    invalid("snapshot_id","Supply the snapshot ID from the first page.")

  flags <- export_defaults()
  if (length(a$fields)) flags[names(a$fields)] <- a$fields
  # Use the same read transaction, scope and field exclusions as file export.
  # Rebuild on each request so the server keeps no per-client copies or locks.
  snapshot <- export_snapshot(db, vapply(a$group_ids,identity,""), scope,
                              a$passages, flags, display_zone())
  id <- review_id(snapshot)
  if (!is.null(a$snapshot_id) && !identical(a$snapshot_id,id))
    cultr_error("CONFLICT",paste("The selected data or options changed. Discard earlier pages",
                                 "and restart without offset or snapshot_id."),"snapshot_id")
  if (summary_only) {
    summary <- export_summary(snapshot)
    summary$group_count <- length(summary$groups)
    return(c(list(snapshot_id=id,summary=summary),
             snapshot[c("format_version","exported_at","time_zone","selection")]))
  }

  total <- length(snapshot$records)
  if (offset>total) invalid("offset","The offset exceeds the record count.")
  end <- min(total,offset+(a$limit %||% 25L))
  page <- list(snapshot_id=id,total_records=total,offset=offset,
               has_more=end<total,next_offset=if (end<total) end)
  # Send the field guide, groups and lineage links once. Later pages append
  # records to the first page, including corrections to earlier records.
  rows <- snapshot$records[offset+seq_len(end-offset)]
  if (offset>0L) return(c(page,list(records=rows)))
  snapshot$records <- rows
  c(page,snapshot)
}
