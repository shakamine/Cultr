source("src/load.R")

test_backup_restore <- function() {
  root <- tempfile()
  dir.create(root)
  on.exit(unlink(root, recursive=TRUE))
  path <- file.path(root, "live.sqlite")
  db <- open_database(path)
  on.exit(DBI::dbDisconnect(db), add=TRUE, after=FALSE)
  store <- backup_store(db)
  reject <- function(expr, code="VALIDATION_ERROR") {
    err <- tryCatch(force(expr), cultr_error=identity)
    stopifnot(inherits(err, "cultr_error"), identical(err$code, code))
    invisible(err$message)
  }
  call <- function(name, ...) dispatch_tool(db, name, object(...), list(channel="mcp", client="Restore test"))
  draft <- function(kind, ...) call("preview_operation", operation=list(kind=kind, ...))
  save <- function(d, key=new_id(db)) call("commit_operation", draft_id=d$draft_id, request_id=key)
  hash <- function(file) digest::digest(file=file, algo="sha256")
  edit <- function(file, ...) {
    con <- DBI::dbConnect(RSQLite::SQLite(), file)
    on.exit(DBI::dbDisconnect(con))
    for (sql in list(...)) execute(con, sql)
  }

  # Simulate a transferred file with a committed receipt and a pending draft.
  original <- draft("register_cell_line", name="Example")
  receipt <- save(original, "original")
  vessel <- save(draft("register_vessel", name="Fixture", unit="dish"))$entity_id
  group <- save(draft("register_group", label="A", cell_line_id=receipt$entity_id,
                      vessel_id=vessel, quantity=1L))$entity_id
  at <- utc_now()
  lot <- save(draft("freeze", group_id=group, occurred_at=at, quantity=1L, vials=4L))
  save(draft("thaw", stock_id=lot$stock_id, occurred_at=at, vials=1L, label="B",
             vessel_id=vessel, quantity=1L))
  execute(db, "UPDATE events SET rowid=20 WHERE rowid=3")
  schedule <- function(title) call("preview_plan_changes",changes=list(list(action="create",kind="task",title=title)))
  plan <- schedule("Review")
  saved_plan <- save(plan,"saved-plan")
  open_plan <- schedule("Unconfirmed")
  order <- query(db, "SELECT rowid, id FROM events ORDER BY rowid")
  pending <- draft("register_cell_line", name="Unsaved")
  latest <- query(db, "SELECT recorded_at FROM events ORDER BY recorded_at DESC LIMIT 1")$recorded_at
  # A main file copied after a new commit still opens cleanly but is stale.
  query(db, "PRAGMA wal_checkpoint(TRUNCATE)")
  # Version 1 backups can still include presets saved by earlier releases.
  execute(db, "INSERT INTO counter_presets VALUES ('Recent',2,1,NULL)")
  partial <- file.path(root, "main-only.sqlite")
  stopifnot(file.copy(path, partial))
  old <- DBI::dbConnect(RSQLite::SQLite(), partial)
  stopifnot(backup_check(old), query(old, "PRAGMA journal_mode")[[1]] == "wal",
            !nrow(query(old, "SELECT * FROM counter_presets")))
  DBI::dbDisconnect(old)
  stopifnot(grepl("Download in Backup history", reject(backup_preview(store, partial))),
            !length(backup_history(store)))

  manual <- backup_create(store)
  file <- backup_path(store, manual$id)
  upload <- file.path(root, "upload.sqlite")
  stopifnot(file.copy(file, upload))
  fingerprint <- hash(file)
  saved <- backup_revision(db)
  history <- backup_history(store)
  stages <- function() list.files(tempdir(), "^cultr-restore-")
  initial <- stages()

  # Verify both the SQLite header and the actual objects and data.
  bad <- file.path(root, "bad.sqlite")
  writeLines("plain text", bad)
  reject(backup_preview(store, bad))
  writeBin(readBin(file, "raw", 4096), bad)
  reject(backup_preview(store, bad))
  other <- file.path(root, "other.sqlite")
  edit(other, "CREATE TABLE other (id INTEGER)")
  reject(backup_preview(store, other))
  unknown <- backup_file(store, new_id(db))
  stopifnot(file.copy(file, unknown))
  reject(backup_preview(store, unknown))
  reject(backup_preview(store, path))
  for (sql in c("PRAGMA application_id=0", "PRAGMA user_version=999",
                "DELETE FROM change_state",
                "UPDATE operation_results SET draft_id='missing' WHERE request_id='original'",
                "UPDATE event_details SET detail_json='{'",
                "UPDATE operation_drafts SET operation_json='{'",
                "UPDATE operation_results SET result_json='{'",
                "UPDATE plan_history SET before_json='{'",
                "UPDATE plan_history SET after_json='{'",
                "INSERT INTO event_corrections(correction_event_id,target_event_id,field,before_json,after_json)
                   SELECT id,id,'note','null','{' FROM events LIMIT 1",
                "INSERT INTO reference_edits(kind,reference_id,before_json,after_json,recorded_at,channel,client)
                   SELECT 'edit_cell_line',id,'{','{}',created_at,'mcp','Test' FROM cell_lines",
                "UPDATE culture_groups SET quantity=-1",
                "DROP INDEX expiring_drafts",
                "CREATE TRIGGER unexpected AFTER DELETE ON operation_drafts BEGIN DELETE FROM vessels; END")) {
    stopifnot(file.copy(file, bad, overwrite=TRUE))
    edit(bad, "PRAGMA foreign_keys=OFF", "PRAGMA ignore_check_constraints=ON", sql)
    reject(backup_preview(store, bad))
  }
  stopifnot(identical(backup_revision(db), saved), identical(stages(), initial),
            identical(backup_history(store), history))

  # Both forms of stale comparison are rejected even if all five metrics match.
  stale <- backup_preview(store, upload)
  edit(upload, "UPDATE cell_lines SET name='Replaced'")
  reject(backup_restore(store, stale), "CONFLICT")
  stopifnot(file.remove(upload))
  reject(backup_restore(store, stale), "CONFLICT")
  stopifnot(file.copy(file, upload))
  stale <- backup_preview(store, file)
  stopifnot(identical(stale$source, c(manual, list(path=file))))
  plan_write(db, list(op="save", mode="new", rows=list(list(kind="task", title="Later"))), "UTC")
  reject(backup_restore(store, stale), "CONFLICT")
  live_pending <- draft("register_cell_line", name="Another draft")
  save(draft("register_group", label="C", cell_line_id=receipt$entity_id, vessel_id=vessel, quantity=1L))
  current <- backup_revision(db)
  comparison <- backup_preview(store, upload)
  stopifnot(identical(comparison$target, list(active=1L, groups=2L, records=3L, vials=3L, latest=latest)),
            comparison$current$groups == 3L, comparison$current$active == 2L,
            identical(backup_history(store), history), identical(backup_revision(db), current),
            identical(hash(upload), fingerprint), identical(hash(file), fingerprint))

  # An unavailable recovery directory cancels replacement before any write.
  dir <- store$dir
  store$dir <- other
  suppressMessages(reject(backup_restore(store, comparison)))
  store$dir <- dir

  # A competing writer cannot permit a partial replacement or leave a lock
  # that blocks the next attempt.
  write_transaction(db, reject(backup_restore(store, comparison)))
  stopifnot(backup_check(db), identical(backup_history(store), history),
            identical(backup_revision(db), current))
  before <- backup_restore(store, comparison)
  recovery <- backup_path(store, before$id)
  stopifnot(before$kind == "before_restore", length(backup_history(store)) == 2L,
            identical(query(db, "SELECT name FROM counter_presets")$name, "Recent"),
            identical(backup_revision(db), saved), identical(hash(upload), fingerprint),
            identical(query(db, "SELECT rowid, id FROM events ORDER BY rowid"), order),
            query(db, "PRAGMA journal_mode")[[1]] == "wal", query(db, "PRAGMA foreign_keys")[[1]] == 1L,
            backup_check(db), identical(save(original, "original"), receipt))
  reject(save(pending), "DRAFT_UNAVAILABLE")
  reject(save(open_plan), "DRAFT_UNAVAILABLE")
  stopifnot(identical(save(plan,"saved-plan"),saved_plan))
  reject(save(live_pending), "DRAFT_UNAVAILABLE")
  save(draft("register_cell_line", name="After restore"))

  # Roll back through the same API. Neither recovery draft may become valid.
  backup_restore(store, backup_preview(store, recovery))
  reject(save(pending), "DRAFT_UNAVAILABLE")
  reject(save(live_pending), "DRAFT_UNAVAILABLE")
  DBI::dbDisconnect(db)
  db <- open_database(path)
  store <- backup_store(db)
  stopifnot(identical(backup_revision(db), current), identical(save(original, "original"), receipt),
            identical(backup_path(store, before$id), recovery), length(backup_history(store)) == 3L)

  # Malformed live JSON must not prevent recovery from a valid backup.
  execute(db, "UPDATE event_details SET detail_json='{'")
  damaged <- backup_restore(store, backup_preview(store, upload))
  stopifnot(identical(backup_revision(db), saved), damaged$kind=="before_restore")
  reject(backup_preview(store, backup_path(store, damaged$id)))

  # A stale selection cannot authorize a file no longer in the catalog.
  stale <- backup_preview(store, file)
  backup_delete(store, manual$id)
  stopifnot(file.copy(upload, file))
  reject(backup_restore(store, stale), "CONFLICT")
  stopifnot(identical(backup_revision(db), saved))
}

test_backup_restore()
cat("PASS: verified restore, stale and invalid files, recovery, draft invalidation, receipt replay and format rejection.\n")
