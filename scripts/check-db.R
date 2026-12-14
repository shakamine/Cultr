# Check a snapshot against this release without changing the file.
source("scripts/library.R")
use_cultr_library()
source("src/load.R")

check_db <- function(path) {
  db <- DBI::dbConnect(RSQLite::SQLite(),path,flags=RSQLite::SQLITE_RO,
                       loadable.extensions=FALSE,synchronous=NULL)
  on.exit(DBI::dbDisconnect(db))
  execute(db,"PRAGMA trusted_schema=OFF")
  check_database_format(db)
  reference <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(reference),add=TRUE)
  if (!identical(restore_schema(db),restore_schema(reference))) stop("Unexpected database schema.")
  backup_check(db)
  change_version(db)
  message("Cultr schema and integrity checks passed.")
}
check_db(commandArgs(trailingOnly=TRUE)[[1L]])
