# Only the interactive workspace opens this store. Its catalog stays beside
# the live database so restoring an older generation cannot rewind policy,
# the last successful backup, or the list of recovery files.
backup_store <- function(db) {
  store <- new.env(parent=emptyenv())
  store$db <- db
  main <- query(db,"PRAGMA database_list")
  path <- main$file[main$name=="main"]
  store$source <- if (nzchar(path)) normalizePath(path,winslash="/",mustWork=TRUE)
  store$dir <- paste0(store$source %||% tempfile("cultr-"),".backups")
  store$error <- NULL
  if (dir.exists(store$dir)) backup_status(store)
  store
}

backup_catalog <- function(store,fn) {
  dir <- store$dir
  if (utils::file_test("-L",dir) ||
      (!dir.exists(dir) && !dir.create(dir,mode="0700",showWarnings=FALSE)))
    cultr_error("backup_error","Cannot open the backup folder. Check free space and folder permissions.")
  path <- file.path(dir,"catalog.db")
  if (utils::file_test("-L",path))
    cultr_error("backup_error","Cannot open the backup history. Check the backup folder for file links.")
  catalog <- DBI::dbConnect(RSQLite::SQLite(),path,synchronous="full",loadable.extensions=FALSE)
  on.exit(DBI::dbDisconnect(catalog))
  if (!Sys.chmod(path,"0600")) stop("Could not restrict backup catalog permissions.")
  execute(catalog,"PRAGMA busy_timeout=5000")
  if (!DBI::dbExistsTable(catalog,"settings")) write_transaction(catalog,{
    execute(catalog,"CREATE TABLE IF NOT EXISTS settings (
      singleton INTEGER PRIMARY KEY CHECK(singleton=1), enabled INTEGER NOT NULL,
      interval INTEGER NOT NULL, unit TEXT NOT NULL, keep INTEGER NOT NULL,
      last_success TEXT, revision TEXT, error TEXT) STRICT")
    execute(catalog,"INSERT OR IGNORE INTO settings VALUES (1,1,7,'days',10,NULL,NULL,NULL)")
    execute(catalog,"CREATE TABLE IF NOT EXISTS history (
      id TEXT PRIMARY KEY, kind TEXT NOT NULL, created_at TEXT NOT NULL, note TEXT, size INTEGER NOT NULL) STRICT")
  })
  fn(catalog)
}

backup_message <- function(e) {
  message("Backup: ",conditionMessage(e))
  if (inherits(e,"cultr_error")) conditionMessage(e)
  else "Could not access or verify the backup. Check free space and backup folder permissions."
}

backup_read <- function(store,fn,fallback) {
  tryCatch(backup_catalog(store,fn),error=function(e) {
    store$error <- backup_message(e)
    fallback
  })
}

backup_state <- function(catalog) {
  row <- records(query(catalog,"SELECT * FROM settings WHERE singleton=1"))[[1]]
  row$enabled <- as.logical(row$enabled)
  row
}

backup_status <- function(store) {
  state <- backup_read(store,backup_state,list(enabled=TRUE,interval=7L,unit="days",keep=10L))
  if (!is.null(state$error)) store$error <- state$error
  state
}

backup_settings <- function(store) backup_status(store)[c("enabled","interval","unit","keep")]
backup_last_success <- function(store) backup_status(store)$last_success
backup_next <- function(state) {
  if (!state$enabled || is.null(state$last_success)) return(NULL)
  last <- as.POSIXct(state$last_success,format="%Y-%m-%dT%H:%M:%SZ",tz="UTC")
  last + state$interval*86400*if (state$unit=="weeks") 7 else 1
}
backup_due <- function(store) {
  due <- backup_next(backup_status(store))
  if (!is.null(due)) utc_now(due)
}

backup_configure <- function(store,enabled,interval,unit,keep) {
  check_count <- function(x,label) {
    spec <- int_field(max=.Machine$integer.max)
    if (!is.numeric(x) || length(x)!=1L || !is.finite(x) ||
        x<spec$minimum || x>spec$maximum || x!=floor(x))
      cultr_error("backup_error",paste(label,number_prompt(spec),sep=" — "))
  }
  if (!is.logical(enabled) || length(enabled)!=1L || is.na(enabled))
    cultr_error("backup_error","Turn automatic backups on or off.")
  if (!scalar_text(unit) || !unit %in% c("days","weeks"))
    cultr_error("backup_error","Choose days or weeks for the backup interval.")
  check_count(interval,"Backup interval")
  check_count(keep,"Keep latest")
  backup_catalog(store,function(catalog)
    execute(catalog,"UPDATE settings SET enabled=?,interval=?,unit=?,keep=? WHERE singleton=1",
            enabled,as.integer(interval),unit,as.integer(keep)))
  invisible(NULL)
}

backup_file <- function(store,id) {
  if (!scalar_text(id) || !grepl("^[0-9a-f]{32}$",id)) cultr_error("backup_error","Invalid backup ID.")
  file.path(store$dir,paste0(id,".sqlite"))
}

backup_exists <- function(path) utils::file_test("-f",path) && !utils::file_test("-L",path)

backup_history <- function(store) backup_read(store,function(catalog) {
  rows <- records(query(catalog,"SELECT id,kind,created_at,note,CAST(size AS REAL) AS size
                                 FROM history ORDER BY created_at DESC,rowid DESC"))
  Filter(function(row) backup_exists(backup_file(store,row$id)),rows)
},list())

backup_lookup <- function(store,catalog,id) {
  path <- backup_file(store,id)
  row <- query(catalog,"SELECT id,kind,created_at,note,CAST(size AS REAL) AS size FROM history WHERE id=?",id)
  if (!nrow(row) || !backup_exists(path))
    cultr_error("backup_error","This backup is unavailable. Reopen Backup & restore to refresh the list.")
  c(records(row)[[1]],list(path=path))
}

backup_selection <- function(store,id)
  backup_catalog(store,function(catalog) backup_lookup(store,catalog,id))

backup_path <- function(store,id) backup_selection(store,id)$path

backup_remove <- function(store,catalog,id) {
  # A catalog commit can still fail after DELETE succeeds. Keep the file
  # recoverable by a same-directory rename until that commit completes.
  moved <- complete <- FALSE
  on.exit(if (moved && !complete) file.rename(staged,path))
  write_transaction(catalog,{
    path <- backup_lookup(store,catalog,id)$path
    staged <- tempfile(".remove-",tmpdir=store$dir)
    execute(catalog,"DELETE FROM history WHERE id=?",id)
    if (!file.rename(path,staged))
      cultr_error("backup_error","Could not delete this backup. Check folder permissions and try again.")
    moved <- TRUE
  })
  complete <- TRUE
  if (!file.remove(staged))
    cultr_error("backup_error","Removed the backup from history but could not delete its file. Check folder permissions.")
}
backup_delete <- function(store,id)
  backup_catalog(store,function(catalog) backup_remove(store,catalog,id))

# A restored database can have the same counters but different content. Hash
# saved rows in a stable order, bounding the memory used by large histories.
# A savepoint pins one snapshot even inside the restore write transaction.
backup_revision <- function(db) {
  execute(db,"SAVEPOINT backup_revision")
  on.exit(execute(db,"RELEASE backup_revision"))
  tables <- query(db,"SELECT name FROM main.sqlite_schema WHERE type='table'
    AND name NOT LIKE 'sqlite_%' AND name NOT IN ('change_state',
    'operation_drafts','draft_versions','draft_dependencies') ORDER BY name")$name
  hash <- function(x) digest::digest(x,algo="sha256",serializeVersion=2)
  hashes <- vapply(tables,function(table) {
    sql <- paste("SELECT * FROM main.",DBI::dbQuoteIdentifier(db,table)," ORDER BY rowid",sep="")
    result <- DBI::dbSendQuery(db,sql)
    on.exit(DBI::dbClearResult(result))
    value <- ""
    repeat {
      chunk <- DBI::dbFetch(result,n=1000L)
      if (nrow(chunk)) value <- hash(list(value,chunk))
      if (nrow(chunk)<1000L) break
    }
    value
  },"")
  version <- change_version(db)
  if (version==0 && !any(nzchar(hashes))) return("")
  hash(list(version,hashes))
}

backup_check <- function(db) {
  if (!identical(query(db,"PRAGMA integrity_check")[[1]],"ok"))
    cultr_error("backup_error","The data may be damaged. Keep your backups and have the database checked.")
  if (nrow(query(db,"PRAGMA foreign_key_check")))
    cultr_error("backup_error","Some records refer to missing data. Keep your backups and have the database checked.")
  invisible(TRUE)
}

backup_copy <- function(source,path,revision) {
  target <- DBI::dbConnect(RSQLite::SQLite(),path,synchronous="full",loadable.extensions=FALSE)
  on.exit(DBI::dbDisconnect(target))
  if (!Sys.chmod(path,"0600")) stop("Could not restrict backup permissions.")
  RSQLite::sqliteCopyDatabase(source,target)
  if (!identical(query(target,"PRAGMA journal_mode=DELETE")[[1]],"delete"))
    stop("Could not create a standalone SQLite backup.")
  check_database_format(target)
  backup_check(target)
  if (!identical(backup_revision(target),revision)) stop("Backup contents differ from the snapshot.")
}

# A separate read transaction sees committed WAL pages, even when restore
# holds BEGIN IMMEDIATE on the live connection. Compare and copy the same
# snapshot, so a concurrent commit remains eligible for the next backup.
backup_publish <- function(store,catalog,kind,note,now,visit) {
  published <- complete <- FALSE
  on.exit(if (published && !complete) unlink(path,expand=FALSE))
  item <- write_transaction(catalog,{
    state <- backup_state(catalog)
    due <- backup_next(state)
    if (visit && (!state$enabled || (!is.null(due) && now<due))) return(NULL)
    source <- store$db
    if (!is.null(store$source)) {
      source <- DBI::dbConnect(RSQLite::SQLite(),store$source,flags=RSQLite::SQLITE_RO,
                               synchronous=NULL,loadable.extensions=FALSE)
      on.exit(DBI::dbDisconnect(source),add=TRUE)
      DBI::dbBegin(source)
    }
    revision <- backup_revision(source)
    if (visit && (identical(state$revision,revision) ||
                  (is.null(state$revision) && !nzchar(revision)))) return(NULL)
    id <- new_id(catalog)
    path <- backup_file(store,id)
    stage <- tempfile(".staging-",tmpdir=store$dir)
    if (!dir.create(stage,mode="0700")) stop("Could not stage the backup.")
    on.exit(unlink(stage,recursive=TRUE,expand=FALSE),add=TRUE)
    image <- file.path(stage,"snapshot.sqlite")
    backup_copy(source,image,revision)
    if (any(file.exists(paste0(image,c("-wal","-shm","-journal")))))
      stop("Unexpected SQLite journal beside the backup.")
    created <- utc_now(now)
    size <- file.size(image)
    execute(catalog,"INSERT INTO history VALUES (?,?,?,?,?)",id,kind,created,note,size)
    execute(catalog,"UPDATE settings SET last_success=?,revision=?,error=NULL WHERE singleton=1",
            created,revision)
    if (file.exists(path) || utils::file_test("-L",path) || !file.rename(image,path))
      stop("Could not publish the backup.")
    published <- TRUE
    list(id=id,kind=kind,created_at=created,note=note,size=size)
  })
  complete <- TRUE
  store$error <- NULL
  # Never prune before publication commits. A cleanup failure leaves the
  # verified new backup intact and can be retried on the next generation.
  if (kind=="automatic") tryCatch({
    ids <- query(catalog,"SELECT id FROM history WHERE kind='automatic' ORDER BY rowid")$id
    available <- Filter(function(id) backup_exists(backup_file(store,id)),ids)
    for (id in utils::head(available,-state$keep)) backup_remove(store,catalog,id)
  },error=function(e) message("Backup retention: ",conditionMessage(e)))
  item
}

backup_run <- function(store,kind,note,now,visit) {
  tryCatch(backup_catalog(store,function(catalog) backup_publish(store,catalog,kind,note,now,visit)),
    error=function(e) {
      store$error <- backup_message(e)
      try(backup_catalog(store,function(catalog)
        execute(catalog,"UPDATE settings SET error=? WHERE singleton=1",store$error)),silent=TRUE)
      if (!visit) cultr_error("backup_error",store$error)
      NULL
    })
}

backup_create <- function(store,kind="manual",note=NULL,now=Sys.time()) {
  if (!scalar_text(kind) || !kind %in% c("manual","automatic","before_restore","before_reset"))
    cultr_error("backup_error","Invalid backup type.")
  if (!is.null(note)) {
    if (!scalar_text(note)) cultr_error("backup_error","Enter a text note or leave it blank.")
    note <- trimws(note)
    if (!nzchar(note)) note <- NULL
  }
  backup_run(store,kind,note,now,FALSE)
}

backup_visit <- function(store,now=Sys.time()) backup_run(store,"automatic",NULL,now,TRUE)
