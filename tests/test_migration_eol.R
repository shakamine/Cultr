source("src/load.R")

test_migration_eol <- function() {
  directory <- tempfile()
  dir.create(directory)
  on.exit(unlink(directory, recursive = TRUE))
  path <- file.path(directory, "001_test.sql")
  lf <- "CREATE TABLE items (id INTEGER);\nINSERT INTO items VALUES (1);\n"
  crlf <- gsub("\n", "\r\n", lf, fixed = TRUE)
  write_sql <- function(sql) writeBin(charToRaw(sql), path)
  db <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(db), add = TRUE)
  stored_hash <- function() query(db, "SELECT sha256 FROM schema_migrations")$sha256

  write_sql(crlf)
  migrate(db, directory)
  write_sql(lf)
  migrate(db, directory)
  stopifnot(stored_hash() == digest::digest(charToRaw(lf), algo = "sha256", serialize = FALSE))

  # A legacy CRLF digest remains valid and unchanged on an LF checkout.
  legacy <- digest::digest(charToRaw(crlf), algo = "sha256", serialize = FALSE)
  execute(db, "UPDATE schema_migrations SET sha256 = ?", legacy)
  migrate(db, directory)
  stopifnot(stored_hash() == legacy, identical(query(db, "SELECT id FROM items")$id, 1L))
  for (edit in c(sub("1", "2", lf), sub("\n$", "", lf))) {
    write_sql(edit)
    err <- tryCatch(migrate(db, directory), error = identity)
    stopifnot(inherits(err, "error"), conditionMessage(err) == "Previously applied migration has changed.")
  }
  writeBin(c(charToRaw(lf), as.raw(0)), path)
  stopifnot(inherits(try(migrate(db, directory), silent = TRUE), "try-error"))
}
test_migration_eol()
cat("PASS: migration checksums accept LF and CRLF and detect other changes.\n")
