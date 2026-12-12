source("src/load.R")

test_m3 <- function() {
  tmp <- tempfile()
  dir.create(tmp)
  on.exit(unlink(tmp, recursive = TRUE))
  path <- file.path(tmp, "source.sqlite")
  older <- file.path(tmp, "migrations")
  dir.create(older)
  stopifnot(all(file.copy(list.files("migrations", "^00[12]_", full.names=TRUE), older)))
  db <- open_database(path, older)
  on.exit(DBI::dbDisconnect(db), add = TRUE, after = FALSE)
  ctx <- list(channel = "mcp", client = "Lifecycle test")
  api <- function(tool, ...) dispatch_tool(db, tool, object(...), ctx)
  draft <- function(kind, ...) api("preview_operation", operation = list(kind = kind, ...))
  commit <- function(d, key = new_id(db)) api("commit_operation", draft_id = d$draft_id, request_id = key)
  save <- function(kind, ...) commit(draft(kind, ...))
  expect_code <- function(code, expr) {
    err <- tryCatch({force(expr); NULL}, cultr_error = identity)
    stopifnot(inherits(err, "cultr_error"), identical(err$code, code))
  }
  at <- "2026-12-10T16:00:00Z"
  line <- save("register_cell_line", name = "Fixture line")$entity_id
  vessel <- save("register_vessel", name = "Fixture dish", unit = "dish")$entity_id
  group <- save("register_group", label = "Source", cell_line_id = line, vessel_id = vessel,
                quantity = 5L, passage = 3L)$entity_id
  observe <- save("observe", group_id = group, occurred_at = at, scope = "representative",
                  confluence_pct = 60, method = "Visual", note = "First reading")
  earlier <- save("register_group", label="Earlier parent", cell_line_id=line, vessel_id=vessel, quantity=2L)
  save("passage", group_id=earlier$entity_id, occurred_at=at, harvested=1L,
       outputs=list(list(label="Earlier child", vessel_id=vessel, quantity=1L, mode="ratio", dose=2)))
  tables <- DBI::dbListTables(db)
  snapshot <- stats::setNames(lapply(tables, function(t) DBI::dbReadTable(db, t)), tables)
  DBI::dbDisconnect(db)
  db <- open_database(path)
  for (t in tables) {
    after <- DBI::dbReadTable(db, t)
    if (t == "schema_migrations") after <- after[after$version <= 2, ]
    stopifnot(identical(snapshot[[t]], after))
  }
  stopifnot(query(db, "PRAGMA foreign_keys")[[1]] == 1L, !nrow(query(db, "PRAGMA foreign_key_check")))
  freeze <- save("freeze", group_id = group, occurred_at = at, quantity = 1L, vials = 4L,
                 label = "Stock A", storage_location = "Box A")
  lot <- freeze$stock_id
  thaw <- function(label, n) draft("thaw", stock_id = lot, occurred_at = at, vials = n,
                                  label = label, vessel_id = vessel, quantity = 2L)
  first <- thaw("Recovered", 1L)
  stale <- thaw("Other", 1L)
  version_before <- change_version(db)
  execute(db, "CREATE TEMP TRIGGER fail_draw BEFORE INSERT ON thaw_draws BEGIN SELECT RAISE(ABORT,'fixture failure'); END")
  stopifnot(inherits(try(commit(first, "first-thaw"), silent=TRUE), "try-error"),
            change_version(db) == version_before, !nrow(query(db, "SELECT 1 FROM culture_groups WHERE label='Recovered'")),
            query(db, "SELECT remaining_vials FROM frozen_stocks")$remaining_vials == 4L)
  execute(db, "DROP TRIGGER fail_draw")
  child <- commit(first, "first-thaw")
  stopifnot(identical(child, commit(first, "first-thaw")))
  expect_code("CONFLICT", commit(stale))
  expect_code("INSUFFICIENT_QUANTITY", thaw("Too many", 4L))
  stock <- api("get_reference_data")$frozen_stocks[[1]]
  dest <- group_snapshot(db, child$entity_id)
  origins <- api("get_culture_history", group_id = dest$id)$parents
  stopifnot(stock$remaining_vials == 3, stock$initial_vials == 4, stock$source_group_id == group,
            group_snapshot(db, group)$quantity == 4, dest$quantity == 2, dest$passage == 3,
            dest$episode_id != group_snapshot(db, group)$episode_id,
            origins[[1]]$relation == "thaw", origins[[1]]$id == group)
  save("harvest_supernatant", group_id = dest$id, occurred_at = at, quantity = 2L,
       label = "Medium sample", volume_ml = 1)
  stopifnot(group_snapshot(db, dest$id)$quantity == 2)
  save("harvest_cells", group_id = dest$id, occurred_at = at, quantity = 1L, label = "First sample")
  stopifnot(group_snapshot(db, dest$id)$quantity == 1, group_snapshot(db, dest$id)$status == "active")
  save("harvest_cells", group_id = dest$id, occurred_at = at, quantity = 1L, label = "Last sample")
  stopifnot(group_snapshot(db, dest$id)$status == "ended", nrow(query(db,"SELECT * FROM harvest_samples")) == 3)
  splits <- save("split_group", group_id = group, occurred_at = at,
                 outputs = list(list(label="Left",quantity=2L),list(label="Right",quantity=2L)))
  left <- splits$children[[1]]$group_id
  ended <- save("end", group_id = left, occurred_at = at, quantity = 2L, reason = "Completed", disposition = "disposed")
  save("correct", group_id = left, event_id = ended$event_id, field = "note",
       replacement_note = "Disposal recorded", reason = "Add final note")
  fix <- function(value) save("correct", group_id = group, event_id = observe$event_id,
                              field = "confluence_pct", replacement_pct = value, reason = "Transcription error")
  old_edit <- draft("correct", group_id=group, event_id=observe$event_id, field="note",
                    replacement_note="Different note", reason="From another tab")
  fix(63)
  expect_code("CONFLICT", commit(old_edit))
  fix(65)
  inherited <- api("get_culture_history",group_id=left)$events
  inherited_obs <- Filter(function(e) e$id==observe$event_id,inherited)
  stopifnot(length(inherited_obs)==1L,inherited_obs[[1]]$confluence_pct==65,
    inherited_obs[[1]]$history_group_id==group,
    length(Filter(function(e) e$kind=="correct" && e$details$changes$target_event_id==observe$event_id,inherited))==2L)
  expect_code("VALIDATION_ERROR", draft("correct", group_id = group, event_id = freeze$event_id,
    field = "confluence_pct", replacement_pct = 10, reason = "Invalid target"))
  expect_code("VALIDATION_ERROR", draft("correct", group_id = left, event_id = observe$event_id,
    field = "note", replacement_note = "Wrong group", reason = "Invalid target"))
  expect_code("VALIDATION_ERROR", draft("delete", group_id = group))
  events <- api("get_culture_history", group_id = group)$events
  original <- Filter(function(e) e$id == observe$event_id, events)[[1]]
  stopifnot(original$confluence_pct == 65, original$original_confluence_pct == 60, original$scope == "representative",
            length(Filter(function(e) e$kind == "correct", events)) == 2,
            length(api("list_cultures", status = "ended")$cultures) == 3,
            query(db, "SELECT count(*) AS n FROM observations")$n == 1)
  backup <- file.path(tmp, "backup.sqlite")
  restored <- file.path(tmp, "restored.sqlite")
  copy_db <- function(mode, src, dst) system2("python3", c("scripts/copy-db.py", mode, shQuote(src), shQuote(dst)))
  stopifnot(copy_db("backup", path, backup) == 0)
  rehearsal <- system2(file.path(R.home("bin"), "Rscript"),
                       c("--vanilla", "scripts/check-upgrade.R", shQuote(backup)))
  stopifnot(rehearsal == 0, copy_db("restore", backup, restored) == 0,
            copy_db("restore", backup, restored) != 0)
  copy <- open_database(restored)
  on.exit(DBI::dbDisconnect(copy), add = TRUE, after = FALSE)
  for (table in DBI::dbListTables(db))
    stopifnot(identical(DBI::dbReadTable(db, table), DBI::dbReadTable(copy, table)))
  stopifnot(query(copy,"PRAGMA integrity_check")[[1]] == "ok", nrow(query(copy,"PRAGMA foreign_key_check")) == 0,
            identical(culture_history(db,list(group_id=group)),culture_history(copy,list(group_id=group))))
  commit(thaw("Final draw", 3L))
  stopifnot(query(copy,"SELECT remaining_vials FROM frozen_stocks")$remaining_vials == 3,
            query(db,"SELECT remaining_vials FROM frozen_stocks")$remaining_vials == 0)
  cat("PASS: partial thaw, provenance, both harvest types, end, corrections and independent restore.\n")
}
test_m3()
