# Only a recorded archive of the current label hides a group. A hand-written
# bracketed name is ordinary text. Reopened groups keep their labels.
archive_original_sql <- "(SELECT json_extract(c.before_json,'$')
  FROM events a JOIN event_corrections c ON c.correction_event_id=a.id
  JOIN event_details d ON d.event_id=a.id
  WHERE a.group_id=g.id AND c.field='group_label'
    AND json_extract(c.after_json,'$')=g.label COLLATE BINARY
    AND json_extract(d.detail_json,'$.changes.archived')=1
  ORDER BY c.seq DESC LIMIT 1)"

archive_base <- function(db,label) {
  row <- query(db,paste0("SELECT ",archive_original_sql," AS original
    FROM culture_groups g WHERE g.label=? COLLATE BINARY LIMIT 1"),label)
  if (nrow(row) && !is.na(row$original)) row$original else label
}

archive_labels <- function(labels,ids,taken) {
  proposed <- character(length(labels))
  for (i in seq_along(labels)) {
    n <- 1L
    repeat {
      suffix <- paste0(" [",substr(ids[i],1,8),if (n>1L) paste0("-",n),"]")
      room <- 120L-nchar(suffix)
      base <- labels[i]
      if (nchar(base)>room) base <- paste0(substr(base,1,room-1L),"…")
      candidate <- paste0(base,suffix)
      key <- label_keys(candidate)
      if (!key %in% taken) break
      n <- n+1L
    }
    taken <- c(taken,key)
    proposed[i] <- candidate
  }
  proposed
}

archive_candidates <- function(db,zone=display_zone()) {
  rows <- query(db,paste0("SELECT g.id,g.label,l.name AS cell_line,l.clone,z.occurred_at AS ended
    FROM culture_groups g JOIN group_episodes ep ON ep.group_id=g.id
    JOIN cell_lines l ON l.id=ep.cell_line_id ",group_exit_sql,"
    WHERE g.status='ended' AND ",archive_original_sql," IS NULL
    ORDER BY z.sort_at,g.label,g.id"))
  rows$ended <- substr(local_time(rows$ended,zone),1,10)
  taken <- c(stored_group_labels(db)$label,planned_label_keys(db))
  rows$proposed <- archive_labels(rows$label,rows$id,taken)
  # A label becomes available only when every group using it is selected
  # and no pending plan still reserves it.
  rows$key <- label_keys(rows$label)
  rows$needed <- as.integer(table(taken)[rows$key])
  rows
}

commit_archive <- function(db,preview,ids,operator=NULL,zone=display_zone()) {
  if (!is.character(ids) || !length(ids) || anyDuplicated(ids) || !all(ids %in% preview$id))
    invalid("group_id","Select one or more ended cultures from the preview.")
  if (!is.null(operator)) operator <- checked_text(operator,"performed_by",120L)
  if (identical(operator,"")) operator <- NULL
  selected <- function(rows) {
    result <- rows[match(ids,rows$id),,drop=FALSE]
    rownames(result) <- NULL
    result
  }
  write_transaction(db,{
    rows <- selected(preview)
    if (!identical(rows,selected(archive_candidates(db,zone))))
      invalid("group_id","Cultures or reservations changed. Reopen Archive to review the new labels.")
    batch <- new_id(db)
    for (i in seq_len(nrow(rows)))
      archive_rename(db,rows$id[i],rows$proposed[i],operator,batch)
    execute(db,"UPDATE change_state SET version=version+1 WHERE singleton=1")
    nrow(rows)
  })
}
