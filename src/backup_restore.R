restore_summary <- function(db) records(query(db, "
  SELECT (SELECT count(*) FROM culture_groups WHERE status='active') AS active,
         (SELECT count(*) FROM culture_groups) AS groups,
         (SELECT count(*) FROM events) AS records,
         (SELECT coalesce(sum(remaining_vials),0) FROM frozen_stocks) AS vials,
         (SELECT max(recorded_at) FROM events) AS latest"))[[1]]

# Compare actual definitions, including indexes, views and triggers. Legacy
# Windows installations can have CRLF in the stored SQL as well as the hashes.
restore_schema <- function(db) query(db, "
  SELECT type,name,tbl_name,hex(replace(sql,char(13)||char(10),char(10))) AS definition
  FROM main.sqlite_schema ORDER BY type,name")

restore_validate <- function(db, live, directory, size) {
  execute(db, "PRAGMA trusted_schema=OFF")
  for (pragma in c("encoding", "application_id", "user_version")) {
    sql <- paste("PRAGMA", pragma)
    if (!identical(query(db, sql), query(live, sql))) stop("Incompatible database header.")
  }
  if (size != as.double(query(db, "PRAGMA page_count")[[1]]) * query(db, "PRAGMA page_size")[[1]] ||
      !nrow(query(db, "SELECT 1 FROM main.sqlite_schema
                       WHERE type='table' AND name='schema_migrations' AND rootpage>0")))
    stop("Missing or invalid Cultr schema.")

  expected <- restore_schema(live)
  actual <- restore_schema(db)
  if (!identical(actual, expected)) {
    # Check an older schema against the matching trusted migration prefix
    # before allowing even a single migration write to the uploaded copy.
    n <- query(db, "SELECT count(*) AS n FROM schema_migrations")$n
    files <- sort(list.files("migrations", "^[0-9]{3}_[A-Za-z0-9_]+[.]sql$", full.names=TRUE))
    if (n < 1 || n >= length(files) || !all(file.copy(files[seq_len(n)], directory)))
      stop("Incompatible schema.")
    reference <- DBI::dbConnect(RSQLite::SQLite(), ":memory:", loadable.extensions=FALSE)
    on.exit(DBI::dbDisconnect(reference))
    migrate(reference, directory)
    if (!identical(actual, restore_schema(reference))) stop("Unexpected schema objects.")
  }
  backup_check(db)
  migrate(db, "migrations") # Also verifies every previously applied checksum.
  if (!identical(restore_schema(db), expected)) stop("Incompatible schema after migration.")
  change_version(db)

  # A committed request needs its original draft for idempotent replay.
  # Foreign keys cascade to draft_dependencies and draft_versions.
  execute(db, "DELETE FROM operation_drafts WHERE NOT EXISTS
    (SELECT 1 FROM operation_results r WHERE r.draft_id=operation_drafts.id)")
  backup_check(db)
}

restore_stale <- function() cultr_error("CONFLICT",
  "The current data or selected backup changed. Review a new comparison and confirm again.")

restore_available <- function(store, path) {
  if (!scalar_text(path) || !backup_exists(path) ||
      any(file.exists(paste0(path, c("-wal", "-journal"))))) return(FALSE)
  file <- normalizePath(path, winslash="/", mustWork=TRUE)
  if (identical(file, store$source)) return(FALSE)
  if (identical(dirname(file), store$dir)) {
    id <- sub("[.]sqlite$", "", basename(file))
    return(tryCatch(identical(file, backup_path(store, id)), error=function(e) FALSE))
  }
  # Shiny puts uploaded files below the worker's private temporary directory.
  startsWith(file, paste0(normalizePath(tempdir(), winslash="/"), "/"))
}

# Only an isolated copy is opened with SQLite. Retain no temporary databases
# between showing the comparison and receiving explicit confirmation.
with_restore_copy <- function(store, path, fn, expected=NULL) {
  if (!restore_available(store, path)) {
    if (!is.null(expected)) restore_stale()
    invalid("backup", "Select an available, standalone Cultr backup file.")
  }
  directory <- tempfile("cultr-restore-")
  if (!dir.create(directory, mode="0700", showWarnings=FALSE))
    invalid("backup", "Could not create a private folder to check the backup.")
  on.exit(unlink(directory, recursive=TRUE, expand=FALSE))
  copy <- file.path(directory, "target.sqlite")
  if (!file.copy(path, copy, copy.mode=FALSE))
    invalid("backup", "Could not copy the selected file for verification.")
  hash <- digest::digest(file=copy, algo="sha256")
  if (!is.null(expected) && !identical(hash, expected)) restore_stale()
  tryCatch({
    db <- DBI::dbConnect(RSQLite::SQLite(), copy, flags=RSQLite::SQLITE_RW,
                         loadable.extensions=FALSE, synchronous=NULL)
    on.exit(DBI::dbDisconnect(db), add=TRUE, after=FALSE)
    restore_validate(db, store$db, directory, file.size(copy))
  }, error=function(e) invalid("backup",
    "This file is damaged or incompatible. Select a valid Cultr SQLite backup."))
  fn(db, hash)
}

backup_preview <- function(store, path) with_restore_copy(store, path, function(db, hash) {
  DBI::dbWithTransaction(store$db, {
    list(path=path, sha256=hash, current=restore_summary(store$db), target=restore_summary(db),
         revision=backup_revision(store$db))
  })
})

restore_rows <- function(db) {
  # Use only the live database's trusted definitions. Existing records must
  # not fire insertion triggers (including those for legacy vessel units).
  triggers <- query(db, "SELECT name,sql FROM main.sqlite_schema WHERE type='trigger' ORDER BY rowid")
  tables <- query(db, "SELECT name FROM main.sqlite_schema WHERE type='table'
                       AND name NOT GLOB 'sqlite_*' ORDER BY rowid")$name
  quote_id <- function(x) as.character(DBI::dbQuoteIdentifier(db, x))
  for (name in triggers$name) execute(db, paste0("DROP TRIGGER main.", quote_id(name)))
  for (table in tables) {
    name <- quote_id(table)
    # Rowids order records that have the same performed time.
    columns <- paste(quote_id(c("rowid", DBI::dbListFields(db, table))), collapse=",")
    execute(db, paste0("DELETE FROM main.", name))
    execute(db, paste0("INSERT INTO main.", name, " (", columns,
                       ") SELECT rowid,* FROM staged.", name))
  }
  for (sql in triggers$sql) execute(db, sql)
}

restore_install <- function(store, candidate, preview) {
  # A private connection keeps the worker's FK and durability settings intact.
  # Attach only the validated temporary file, never the selected upload path.
  db <- DBI::dbConnect(RSQLite::SQLite(), store$source, flags=RSQLite::SQLITE_RW,
                       loadable.extensions=FALSE, synchronous="full")
  on.exit(DBI::dbDisconnect(db))
  execute(db, "PRAGMA trusted_schema=OFF")
  execute(db, "PRAGMA foreign_keys=OFF")
  execute(db, "ATTACH DATABASE ? AS staged", DBI::dbGetInfo(candidate)$dbname)
  # Keep a single WAL writer lock through the final comparison, verified
  # recovery snapshot and replacement. Roll back even a failed final check.
  write_transaction(db, {
    if (!identical(restore_schema(db), restore_schema(candidate)) ||
        !identical(preview$revision, backup_revision(db)) ||
        !identical(preview$current, restore_summary(db)) ||
        !identical(preview$target, restore_summary(candidate)) ||
        !identical(preview$sha256, digest::digest(file=preview$path, algo="sha256"))) restore_stale()
    before <- tryCatch(backup_create(store, "before_restore"), error=function(e)
      invalid("backup", "Could not create and verify the Before restore backup. Restore canceled."))
    restore_rows(db)
    backup_check(db)
    if (!identical(restore_schema(db), restore_schema(candidate)) ||
        !identical(backup_revision(db), backup_revision(candidate)))
      stop("Restored content differs from the verified backup.")
    invisible(before)
  })
}

backup_restore <- function(store, preview) {
  if (!scalar_text(store$source)) invalid("backup", "Restore requires a database file on disk.")
  if (!scalar_text(preview$sha256)) restore_stale()
  with_restore_copy(store, preview$path, expected=preview$sha256, fn=function(db, hash) {
    tryCatch(restore_install(store, db, preview), error=function(e) {
      if (inherits(e, "cultr_error")) stop(e)
      invalid("backup", "Restore failed. The current database is unchanged.")
    })
  })
}
