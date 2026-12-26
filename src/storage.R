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

# Both treatment operations share the same storage category. Queries that
# display operation names without loading full event details use alias e.
record_kind_sql <- "CASE WHEN e.kind='treat' THEN
  (SELECT json_extract(detail_json,'$.operation.kind') FROM event_details WHERE event_id=e.id)
  ELSE e.kind END"

# User-facing chronology and dependency messages follow the History labels.
# Service results and scheduled items keep the stored operation kind.
record_action_sql <- paste0("CASE WHEN e.kind='split_group' THEN
  (SELECT CASE WHEN json_extract(detail_json,'$.changes.rename') IS NULL THEN 'split_group'
    WHEN json_array_length(detail_json,'$.children')=0 THEN 'rename' ELSE 'regroup' END
    FROM event_details WHERE event_id=e.id) ELSE ",record_kind_sql," END")

write_transaction <- function(db, expr) {
  DBI::dbExecute(db, "BEGIN IMMEDIATE")
  complete <- FALSE
  on.exit(if (!complete) DBI::dbRollback(db))
  value <- force(expr)
  DBI::dbCommit(db)
  complete <- TRUE
  value
}

# Previews may run inside a larger write transaction. Always undo just the
# proposed changes, including when validation aborts midway through a replay.
with_preview <- function(db, expr) {
  # Releasing an outermost savepoint can advance PRAGMA data_version even
  # after ROLLBACK TO. A full rollback keeps other sessions unchanged.
  if (!RSQLite::sqliteIsTransacting(db)) {
    DBI::dbBegin(db)
    on.exit(DBI::dbRollback(db))
    return(force(expr))
  }
  execute(db,"SAVEPOINT cultr_preview")
  on.exit({
    execute(db,"ROLLBACK TO cultr_preview")
    execute(db,"RELEASE cultr_preview")
  })
  force(expr)
}

insert_culture_group <- function(db,id,episode,group) {
  execute(db,"INSERT INTO culture_groups
    (id,episode_id,label,vessel_id,quantity,medium,treatment,location,status,revision,
     culture_mode,volume_per_vessel_ml)
    VALUES (?,?,?,?,?,?,?,?,'active',1,?,?)",
    id,episode,group$label,group$vessel_id,group$quantity,group$medium,group$treatment,
    group$location,group$culture_mode,group$volume_per_vessel_ml)
}

insert_event <- function(db,group_id,op,quantity,revision,ctx,now,medium=NULL) {
  event <- new_id(db)
  kind <- if (op$kind=="end_treatment") "treat" else op$kind
  execute(db,"INSERT INTO events
    (id,group_id,kind,occurred_at,recorded_at,actor_id,channel,client,performed_by,
     target_quantity,revision_before,note,medium)
    VALUES (?,?,?,?,?,'local_operator',?,?,?,?,?,?,?)",
    event,group_id,kind,op$occurred_at %||% utc_minute(now),now,ctx$channel,ctx$client,
    op$performed_by,quantity,revision,op$note,medium)
  event
}

# SQLite header identifiers distinguish a current Cultr database from other
# files before any persistent setting or application data is changed.
cultr_id <- 0x43554c54L
schema_version <- 3L

check_database_format <- function(db) {
  app <- query(db,"PRAGMA application_id")[[1]]
  version <- query(db,"PRAGMA user_version")[[1]]
  if (identical(app,cultr_id) && identical(version,2L))
    invalid("backup","This is a Cultr 5 database. Run scripts/upgrade-db.R in Cultr 6 on a standalone backup, then use the converted file.")
  if (!identical(app,cultr_id) || !identical(version,schema_version))
    stop("Unsupported database format. Choose a new Cultr database or a current backup.")
}

initialize_database <- function(db) {
  write_transaction(db,{
    if (!nrow(query(db,"SELECT 1 FROM sqlite_schema LIMIT 1")) &&
        query(db,"PRAGMA application_id")[[1]]==0 && query(db,"PRAGMA user_version")[[1]]==0) {
      sql <- paste(readLines("src/schema.sql",encoding="UTF-8",warn=FALSE),collapse="\n")
      # A top-level statement ends at the end of its line. Trigger statements
      # keep the inner semicolon and END on the same line.
      statements <- trimws(strsplit(sql,";[[:blank:]]*(\n|$)",perl=TRUE)[[1]])
      for (statement in statements[nzchar(statements)]) execute(db,statement)
      execute(db,paste("PRAGMA application_id =",cultr_id))
      execute(db,paste("PRAGMA user_version =",schema_version))
    }
    check_database_format(db)
  })
}

database_path <- function() Sys.getenv("CULTR_DB", file.path(tools::R_user_dir("cultr", "data"), "cultr.sqlite"))
open_database <- function(path = database_path()) {
  path <- path.expand(path)
  if (!dir.exists(dirname(path)) && !dir.create(dirname(path), recursive = TRUE, mode = "0700"))
    stop("Could not create the database directory.")
  db <- DBI::dbConnect(RSQLite::SQLite(), path)
  ready <- FALSE
  on.exit(if (!ready) DBI::dbDisconnect(db))
  execute(db, "PRAGMA busy_timeout = 5000")
  execute(db, "PRAGMA foreign_keys = ON")
  initialize_database(db)
  if (path != ":memory:" && !Sys.chmod(path, "0600")) stop("Could not restrict database permissions.")
  query(db, "PRAGMA journal_mode = WAL")
  ready <- TRUE
  db
}
change_version <- function(db) query(db, "SELECT version FROM change_state WHERE singleton=1")$version[[1]]
