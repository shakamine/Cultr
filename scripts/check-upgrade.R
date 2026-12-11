# Migrate a private copy of the pre-update online backup and compare original records.
source("scripts/library.R")
use_cultr_library()
source("src/load.R")

check_upgrade <- function(backup) {
  copy <- tempfile(fileext = ".sqlite")
  on.exit(unlink(c(copy, paste0(copy, c("-wal", "-shm")))))
  if (!file.copy(backup, copy)) stop("Could not copy the pre-update backup.")
  db <- open_database(copy)
  on.exit(DBI::dbDisconnect(db), add = TRUE, after = FALSE)
  execute(db, "ATTACH DATABASE ? AS previous", backup)
  tables <- query(db, "SELECT name FROM previous.sqlite_schema WHERE type='table' AND name NOT LIKE 'sqlite_%'")$name
  quote_id <- function(x) as.character(DBI::dbQuoteIdentifier(db, x))
  for (table in tables) {
    name <- quote_id(table)
    cols <- query(db, paste0("PRAGMA previous.table_info(", name, ")"))$name
    select <- paste("SELECT", paste(quote_id(cols), collapse = ", "), "FROM")
    old <- paste0(select, " previous.", name)
    new <- paste0(select, " main.", name)
    if (table == "schema_migrations") new <- paste(new, "WHERE version IN (SELECT version FROM previous.schema_migrations)")
    count <- function(select) query(db, paste0("SELECT count(*) AS n FROM (", select, ")"))$n
    if (count(old) != count(new) || nrow(query(db, paste(old, "EXCEPT", new, "LIMIT 1"))) ||
        nrow(query(db, paste(new, "EXCEPT", old, "LIMIT 1"))))
      stop("Existing records changed during migration in ", table, ".")
  }
  stopifnot(nrow(query(db,"PRAGMA main.foreign_key_check")) == 0L, identical(query(db,"PRAGMA main.integrity_check")[[1]], "ok"))
  message("Migration rehearsal passed; original records matched in ", length(tables), " tables.")
}
check_upgrade(commandArgs(trailingOnly = TRUE)[[1L]])
