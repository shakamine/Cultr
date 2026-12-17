restore_summary <- function(db) records(query(db, "
  SELECT (SELECT count(*) FROM culture_groups WHERE status='active') AS active,
         (SELECT count(*) FROM culture_groups) AS groups,
         (SELECT count(*) FROM events) AS records,
         (SELECT coalesce(sum(remaining_vials),0) FROM frozen_stocks) AS vials,
         (SELECT max(recorded_at) FROM events) AS latest"))[[1]]

# Require the current schema, including its indexes, views and triggers.
restore_schema <- function(db) query(db, "
  SELECT type,name,tbl_name,sql FROM main.sqlite_schema ORDER BY type,name")

restore_validate <- function(db, live, size) {
  execute(db, "PRAGMA trusted_schema=OFF")
  execute(db, "PRAGMA foreign_keys=ON")
  check_database_format(db)
  if (!identical(query(db,"PRAGMA encoding"),query(live,"PRAGMA encoding")) ||
      !identical(restore_schema(db),restore_schema(live)))
    stop("Incompatible Cultr database.")
  prepare_backup_rows(db,size)
}

# Restore and offline upgrade each verify the expected schema before
# preparing the rows in a private working copy.
prepare_backup_rows <- function(db,size) {
  if (size != as.double(query(db,"PRAGMA page_count")[[1]]) * query(db,"PRAGMA page_size")[[1]])
    stop("Incompatible Cultr database.")
  backup_check(db)
  change_version(db)

  # integrity_check covers columns with JSON CHECK constraints. Check the
  # remaining fields here so a damaged live DB can still be backed up first.
  if (nrow(query(db, "
    SELECT 1 FROM event_details WHERE NOT json_valid(detail_json)
    UNION ALL SELECT 1 FROM event_corrections WHERE NOT json_valid(before_json) OR NOT json_valid(after_json)
    UNION ALL SELECT 1 FROM reference_edits WHERE NOT json_valid(before_json) OR NOT json_valid(after_json)
    UNION ALL SELECT 1 FROM plan_history WHERE (before_json IS NOT NULL AND NOT json_valid(before_json))
                                           OR NOT json_valid(after_json)
    UNION ALL SELECT 1 FROM operation_drafts WHERE NOT json_valid(operation_json)
    UNION ALL SELECT 1 FROM operation_results WHERE NOT json_valid(result_json)
    LIMIT 1")))
    stop("Invalid JSON in backup.")

  # A committed request needs its original draft for idempotent replay.
  # Foreign keys cascade to draft_dependencies and draft_versions.
  execute(db, "DELETE FROM operation_drafts WHERE NOT EXISTS
    (SELECT 1 FROM operation_results r WHERE r.draft_id=operation_drafts.id)")
  backup_check(db)
}

restore_stale <- function() cultr_error("CONFLICT",
  "Your data or the backup changed since the preview. Start again and review the new comparison.")

restore_source <- function(store, path) {
  if (!scalar_text(path) || !backup_exists(path) ||
      any(file.exists(paste0(path, c("-wal", "-journal"))))) return(NULL)
  file <- normalizePath(path, winslash="/", mustWork=TRUE)
  if (identical(file, store$source)) return(NULL)
  if (identical(dirname(file), store$dir)) {
    id <- sub("[.]sqlite$", "", basename(file))
    row <- tryCatch(backup_selection(store, id), error=function(e) NULL)
    if (identical(file, row$path)) return(row)
    return(NULL)
  }
  # Shiny puts uploaded files below the worker's private temporary directory.
  if (startsWith(file, paste0(normalizePath(tempdir(), winslash="/"), "/"))) list(path=file)
}

# Only an isolated copy is opened with SQLite. Retain no temporary databases
# between showing the comparison and receiving explicit confirmation.
with_restore_copy <- function(store, preview, fn) {
  path <- preview$path
  if (is.null(preview$reset)) {
    preview$source <- restore_source(store, path)
    if (is.null(preview$source)) {
      if (!is.null(preview$sha256)) restore_stale()
      invalid("backup", "This file is unavailable or incomplete. Choose another Cultr .sqlite backup.")
    }
  }
  directory <- tempfile("cultr-restore-")
  if (!dir.create(directory, mode="0700", showWarnings=FALSE))
    invalid("backup", "Could not create a temporary folder. Check free space and folder permissions.")
  on.exit(unlink(directory, recursive=TRUE, expand=FALSE))
  copy <- file.path(directory, "target.sqlite")
  if (identical(preview$reset, "demo")) {
    # Dates, IDs and timestamps belong to this preview. Keep the small image
    # in the server session only, so both confirmations use the exact same DB.
    if (is.null(preview$sha256)) {
      day <- create_demo(copy)
      preview$demo_day <- date_with_weekday(day)
      preview$demo_image <- readBin(copy, "raw", file.size(copy))
    } else {
      if (!is.raw(preview$demo_image)) restore_stale()
      writeBin(preview$demo_image, copy)
    }
  } else if (identical(preview$reset, "empty")) {
    # Rebuild the private candidate from the schema used at first launch.
    empty <- DBI::dbConnect(RSQLite::SQLite(), copy, loadable.extensions=FALSE)
    tryCatch(initialize_database(empty), finally=DBI::dbDisconnect(empty))
  } else if (!file.copy(path, copy, copy.mode=FALSE))
    invalid("backup", "Could not copy the backup for verification. Check file access and free space.")
  hash <- tools::sha256sum(copy)[[1]]
  if (!is.null(preview$sha256) && !identical(hash, preview$sha256)) restore_stale()
  preview$sha256 <- hash
  tryCatch({
    db <- DBI::dbConnect(RSQLite::SQLite(), copy, flags=RSQLite::SQLITE_RW,
                         loadable.extensions=FALSE, synchronous=NULL)
    on.exit(DBI::dbDisconnect(db), add=TRUE, after=FALSE)
    # A copied WAL database can pass every integrity check while missing
    # recent commits. Cultr's standalone backups use DELETE journaling.
    if (is.null(preview$reset) && identical(query(db, "PRAGMA journal_mode")[[1]], "wal"))
      invalid("backup", "This WAL database may be missing recent changes. In the original Cultr app, choose Download in Backup history and upload that file.")
    restore_validate(db, store$db, file.size(copy))
  }, error=function(e) {
    if (inherits(e, "cultr_error") && identical(e$code, "VALIDATION_ERROR")) stop(e)
    if (!is.null(preview$reset))
      invalid("backup", "Could not verify the reset data. Your data is unchanged. Try again.")
    invalid("backup", "This file is damaged or incompatible. Choose another Cultr .sqlite backup.")
  })
  fn(db, preview)
}

backup_preview <- function(store, path=NULL, reset=NULL) {
  if (!is.null(reset)) {
    if (!scalar_text(reset) || !reset %in% c("demo","empty"))
      invalid("backup", "Choose demo data or an empty database.")
    path <- NULL
  }
  with_restore_copy(store, list(path=path,reset=reset), function(db, preview) {
    DBI::dbWithTransaction(store$db, {
      c(preview, list(current=restore_summary(store$db), target=restore_summary(db),
                      revision=backup_revision(store$db)))
    })
  })
}

restore_rows <- function(db) {
  # Use only the live database's trusted definitions. Existing records must
  # not reapply insertion triggers when their dependent rows already exist.
  triggers <- query(db, "SELECT name,sql FROM main.sqlite_schema WHERE type='trigger' ORDER BY rowid")
  tables <- query(db, "SELECT name FROM main.sqlite_schema WHERE type='table'
                       AND name NOT GLOB 'sqlite_*' ORDER BY rowid")$name
  quote_id <- function(x) as.character(DBI::dbQuoteIdentifier(db, x))
  for (name in triggers$name) execute(db, paste0("DROP TRIGGER main.", quote_id(name)))
  for (table in tables) {
    name <- quote_id(table)
    # Preserve chronological ties. New columns take their schema defaults
    # when importing a verified backup from an earlier format.
    fields <- DBI::dbListFields(db, DBI::Id(schema="staged", table=table))
    columns <- paste(quote_id(c("rowid", fields)), collapse=",")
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
        (!is.null(preview$path) && !identical(preview$sha256, tools::sha256sum(preview$path)[[1]])))
      restore_stale()
    safety <- if (is.null(preview$reset)) "before_restore" else "before_reset"
    before <- tryCatch(backup_create(store, safety), error=function(e)
      invalid("backup", "Could not save a verified safety backup. Your data is unchanged. Check the backup warning."))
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
  with_restore_copy(store, preview, function(db, preview) {
    tryCatch(restore_install(store, db, preview), error=function(e) {
      if (inherits(e, "cultr_error")) stop(e)
      action <- if (is.null(preview$reset)) "Restore" else "Reset"
      invalid("backup", paste(action, "failed. Your data is unchanged. Try again."))
    })
  })
}
