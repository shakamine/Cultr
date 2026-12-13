utc_now <- function(time = Sys.time()) format(time, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
new_id <- function(db) DBI::dbGetQuery(db, "SELECT lower(hex(randomblob(16))) AS id")$id[[1]]

# DBI expects a length-one NA for each SQL NULL bound to a placeholder.
bind_params <- function(values) unname(lapply(values, function(x) x %||% NA_character_))
query <- function(db, sql, ...) {
  p <- list(...)
  DBI::dbGetQuery(db, sql, params = if (length(p)) bind_params(p))
}
execute <- function(db, sql, ...) {
  p <- list(...)
  DBI::dbExecute(db, sql, params = if (length(p)) bind_params(p))
}
records <- function(df) lapply(seq_len(nrow(df)), function(i)
  lapply(as.list(df[i, , drop = FALSE]), function(x) if (is.na(x[[1]])) NULL else x[[1]]))

write_transaction <- function(db, expr) {
  DBI::dbExecute(db, "BEGIN IMMEDIATE")
  complete <- FALSE
  on.exit(if (!complete) DBI::dbRollback(db))
  value <- force(expr)
  DBI::dbCommit(db)
  complete <- TRUE
  value
}

migration_hash <- function(sql) digest::digest(charToRaw(sql), algo = "sha256", serialize = FALSE)

migrate <- function(db, directory) {
  files <- sort(list.files(directory, pattern = "^[0-9]{3}_[A-Za-z0-9_]+[.]sql$", full.names = TRUE))
  if (!length(files)) stop("Migration files are missing.")
  # A table rebuild can replace a referenced table. Validate every FK before publishing
  # the schema and restore enforcement on this connection, including on rollback.
  execute(db, "PRAGMA foreign_keys = OFF")
  on.exit(execute(db, "PRAGMA foreign_keys = ON"))
  write_transaction(db, {
    execute(db, "CREATE TABLE IF NOT EXISTS schema_migrations
      (version INTEGER PRIMARY KEY, sha256 TEXT NOT NULL, applied_at TEXT NOT NULL) STRICT")
    applied <- query(db, "SELECT version, sha256 FROM schema_migrations ORDER BY version")
    versions <- as.integer(substr(basename(files), 1, 3))
    if (!identical(versions, seq_along(files)) || !identical(applied$version, seq_len(nrow(applied))) ||
        nrow(applied) > length(files)) stop("Unsupported database migration history.")
    upgrading <- nrow(applied) < length(files)
    for (i in seq_along(files)) {
      # Keep the final newline significant. Older checkouts hashed either LF or CRLF.
      bytes <- readBin(files[i], "raw", n = file.size(files[i]))
      if (any(bytes == 0L)) stop("Migration contains a NUL byte.")
      sql <- gsub("\r\n", "\n", rawToChar(bytes), fixed = TRUE)
      hash <- migration_hash(sql)
      if (i <= nrow(applied)) {
        if (applied$sha256[i] != hash &&
            applied$sha256[i] != migration_hash(gsub("\n", "\r\n", sql, fixed = TRUE)))
          stop("Previously applied migration has changed.")
      } else {
        # A semicolon at the end of a line terminates each top-level migration statement.
        statements <- trimws(strsplit(sql, ";[[:blank:]]*(\n|$)", perl = TRUE)[[1]])
        for (statement in statements[nzchar(statements)]) execute(db, statement)
        execute(db, "INSERT INTO schema_migrations VALUES (?, ?, ?)", i, hash, utc_now())
      }
    }
    if (upgrading && nrow(query(db, "PRAGMA foreign_key_check")))
      stop("Foreign-key check failed during migration.")
  })
}

database_path <- function() Sys.getenv("CULTR_DB", file.path(tools::R_user_dir("cultr", "data"), "cultr.sqlite"))
open_database <- function(path = database_path(), migrations = "migrations") {
  path <- path.expand(path)
  if (!dir.exists(dirname(path)) && !dir.create(dirname(path), recursive = TRUE, mode = "0700"))
    stop("Could not create the database directory.")
  db <- DBI::dbConnect(RSQLite::SQLite(), path)
  ready <- FALSE
  on.exit(if (!ready) DBI::dbDisconnect(db))
  if (path != ":memory:" && !Sys.chmod(path, "0600")) stop("Could not restrict database permissions.")
  execute(db, "PRAGMA busy_timeout = 5000")
  execute(db, "PRAGMA foreign_keys = ON")
  query(db, "PRAGMA journal_mode = WAL")
  migrate(db, migrations)
  # Upgrade fixtures also write records through this service before migrating.
  if (!DBI::dbExistsTable(db,"event_day_order"))
    execute(db,"CREATE TEMP VIEW ordered_events AS SELECT rowid AS rowid,*,occurred_at AS sort_at FROM events")
  if (!DBI::dbExistsTable(db,"group_passages"))
    execute(db,"CREATE TEMP VIEW group_episodes AS SELECT g.id AS group_id,e.id,e.cell_line_id,
      e.started_at,e.started_on,e.start_precision,CAST(e.passage AS INTEGER) AS passage,
      CAST(e.passage_source AS TEXT) AS passage_source
      FROM culture_groups g JOIN episodes e ON e.id=g.episode_id")
  ready <- TRUE
  db
}
change_version <- function(db) query(db, "SELECT version FROM change_state WHERE singleton=1")$version[[1]]
