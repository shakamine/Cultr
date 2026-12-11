# Rehearse migrations against a disposable copy of the consistent pre-update backup.
source("scripts/library.R")
use_cultr_library()
source("src/load.R")
check_upgrade <- function(backup) {
  copy <- tempfile(fileext = ".sqlite")
  on.exit(unlink(c(copy, paste0(copy, c("-wal", "-shm")))), add = TRUE)
  if (!file.copy(backup, copy)) stop("Could not copy the pre-update backup.")
  counts <- function(db) vapply(c("culture_groups","episodes","events","observations","operation_results"),
                                function(table) query(db, paste("SELECT COUNT(*) AS n FROM",table))$n, numeric(1))
  before <- DBI::dbConnect(RSQLite::SQLite(), copy)
  previous <- tryCatch(counts(before), finally = DBI::dbDisconnect(before))
  db <- open_database(copy)
  tryCatch({
    stopifnot(identical(previous,counts(db)), nrow(query(db,"PRAGMA foreign_key_check"))==0L,
              identical(query(db,"PRAGMA integrity_check")[[1]],"ok"))
  }, finally = DBI::dbDisconnect(db))
  message("Migration rehearsal passed on a copy of the pre-update backup.")
}
check_upgrade(commandArgs(trailingOnly = TRUE)[[1L]])
