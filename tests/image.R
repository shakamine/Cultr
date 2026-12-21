# Run via image.sh in a disposable container with the default Shiny worker.
source("scripts/library.R")
use_cultr_library()
source("src/load.R")
phase <- commandArgs(trailingOnly = TRUE)
stopifnot(length(phase) == 1L, phase %in% c("seed", "verify", "recover"),
          database_path() == "/data/cultr.sqlite",
          system("id -u", intern = TRUE) != "0", file.access("app.R", 2) != 0)
pins <- renv::lockfile_read("renv.lock")$Packages
for (pkg in names(pins)) {
  stopifnot(packageVersion(pkg) == package_version(pins[[pkg]]$Version))
  loadNamespace(pkg)
}

port <- if (phase == "recover") Sys.getenv("CULTR_PORT") else "4317"
url <- paste0("http://127.0.0.1:", port, "/")
for (attempt in seq_len(60)) {
  page <- tryCatch(curl::curl_fetch_memory(url), error = function(e) NULL)
  if (!is.null(page)) break
  Sys.sleep(0.25)
}
stopifnot(!is.null(page), page$status_code == 200L)
html <- rawToChar(page$content)
stopifnot(grepl("Cultr", html), !grepl('id="ask_open"', html, fixed=TRUE))
if (phase == "recover") {
  # localhost is accepted by default but excluded from this instance's origins.
  excluded <- curl::new_handle()
  host <- paste0("localhost:", port)
  curl::handle_setheaders(excluded, Host=host, Origin=paste0("http://", host))
  stopifnot(grepl("Time zone: JST", html, fixed=TRUE),
            curl::curl_fetch_memory(url, handle=excluded)$status_code == 403L)
}
mcp <- function(method, params=object()) {
  body <- json(list(jsonrpc="2.0", id=1, method=method, params=params))
  request <- curl::new_handle(postfields=body, timeout=10)
  curl::handle_setheaders(request, "Content-Type" = "application/json",
                          Accept = "application/json, text/event-stream")
  reply <- curl::curl_fetch_memory(paste0(url, "mcp"), handle=request)
  result <- decode(rawToChar(reply$content))$result
  stopifnot(reply$status_code == 200L, !is.null(result), !isTRUE(result$isError))
  result
}
tools <- mcp("tools/list")$tools
stopifnot(setequal(vapply(tools, `[[`, "", "name"), names(catalog)), file.exists(database_path()))

# Use the application stores, including the same restore checks as the UI.
db <- open_database()
check_inventory <- function() {
  live <- mcp("tools/call", list(name="list_cultures", arguments=object()))
  ids <- vapply(live$structuredContent$cultures, `[[`, "", "id")
  stopifnot(setequal(ids, query(db, "SELECT id FROM culture_groups WHERE status='active'")$id))
}
store <- backup_store(db)
config <- tempfile()
writeLines('{"connections":[{"id":"test","label":"Test","base_url":"http://127.0.0.1:1234/v1","external":false}]}', config)
ai <- ai_runtime(config)
stopifnot(!is.null(ai))
snapshot <- "/tmp/standalone.sqlite"
manifest <- "/data/test-state.rds"

state <- function() {
  history <- backup_history(store)
  hashes <- vapply(history, function(row) tools::sha256sum(backup_path(store, row$id))[[1]], "")
  list(revision = backup_revision(db), policy = backup_status(store), history = history,
       hashes = hashes, settings = ai_settings(ai))
}
add_task <- function(title) {
  plan_write(db, list(op="save", mode="new", rows=list(list(kind="task", title=title))), "UTC")
}

if (phase != "verify") {
  stopifnot(!file.exists(manifest), !file.exists(ai$path), !dir.exists(store$dir),
            identical(backup_revision(db), ""))
}

if (phase == "seed") {
  prefs <- ai_settings(ai)
  prefs$models <- list(list(id="demo", label="Demo", connection="test", model="example"))
  prefs$profiles[[1]]$primary <- "demo"
  prefs$default <- prefs$profiles[[1]]$id
  saved <- ai_settings(ai, prefs)
  backup_configure(store, TRUE, 2, "weeks", 3)
  backup_restore(store, backup_preview(store, reset="demo"))
  automatic <- backup_create(store, "automatic")
  add_task("In the standalone snapshot")
  manual <- backup_create(store, note="Transfer")
  add_task("After the snapshot")
  expected <- state()
  stopifnot(restore_summary(db)$active > 0,
            identical(expected$history[[1]], manual), identical(expected$history[[2]], automatic),
            expected$history[[3]]$kind == "before_reset", length(expected$history) == 3L,
            expected$policy$keep == 3L, identical(expected$settings, saved),
            expected$revision != expected$policy$revision)
  saveRDS(expected, manifest)
} else if (phase == "verify") {
  expected <- readRDS(manifest)
  stopifnot(identical(state(), expected))
  manual <- expected$history[[1]]
  stopifnot(manual$kind == "manual",
            file.copy(backup_path(store, manual$id), snapshot, overwrite=TRUE),
            tools::sha256sum(snapshot)[[1]] == expected$hashes[[1]])
} else {
  # A transferred backup must not bring the source catalog or AI preferences.
  prefs <- ai_settings(ai)
  stopifnot(identical(prefs, ai_defaults()), !length(backup_history(store)))
  prefs$minutes <- 23L
  local_settings <- ai_settings(ai, prefs)
  backup_configure(store, FALSE, 1, "days", 2)
  policy <- backup_settings(store)
  add_task("Only on the recovery volume")
  prior <- backup_revision(db)
  # Shiny stages an upload under the receiving R process's tempdir().
  path <- tempfile(fileext=".sqlite")
  stopifnot(file.copy(snapshot, path))
  upload <- backup_preview(store, path)
  before <- backup_restore(store, upload)
  check_inventory()
  tasks <- query(db, "SELECT title FROM plan_items")$title
  stopifnot(before$kind == "before_restore", length(backup_history(store)) == 1L,
            upload$target$active > 0, identical(restore_summary(db), upload$target),
            "In the standalone snapshot" %in% tasks, !"After the snapshot" %in% tasks,
            !"Only on the recovery volume" %in% tasks,
            identical(backup_settings(store), policy), identical(ai_settings(ai), local_settings),
            tools::sha256sum(path)[[1]] == upload$sha256)
  backup_restore(store, backup_preview(store, backup_path(store, before$id)))
  stopifnot(identical(backup_revision(db), prior))
}
check_inventory()
stopifnot(backup_check(db))
DBI::dbDisconnect(db)
cat("PASS:", cultr_version, phase, "-", length(pins), "packages, UI,", length(tools), "MCP tools, SQLite.\n")
