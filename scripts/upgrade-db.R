# Offline conversion from a Cultr 4 backup. Only the operator runs this
# script, from the Cultr 5 directory, before switching databases.
source("scripts/library.R",local=TRUE)
use_cultr_library()
source("src/load.R",local=TRUE)

# SHA-256 of the sorted sqlite_schema definitions in an empty Cultr 4
# database. The cross-release test checks this against the 4.4.0 application.
check_format_1 <- function(db) {
  if (query(db,"PRAGMA application_id")[[1]]!=cultr_id || query(db,"PRAGMA user_version")[[1]]!=1L)
    stop("Unsupported database format. Choose a Cultr 4 format 1 backup.")
  fingerprint <- digest::digest(enc2utf8(json(restore_schema(db))),algo="sha256",serialize=FALSE)
  if (query(db,"PRAGMA encoding")[[1]]!="UTF-8" ||
      fingerprint!="02094242f113522dda7452a9ee584596e604b74cb94099dc87e7a0149ee2be97")
    stop("Incompatible Cultr 4 database schema.")
}

# Archive or a later edit can change the displayed labels. Resolve a missing
# M16 recipient only from one unambiguous original Passage receipt.
repair_handoffs <- function(db) {
  rows <- records(query(db,"
    SELECT e.id,e.group_id,0 AS voided,d.detail_json AS detail
    FROM events e JOIN event_details d ON e.id=d.event_id
    WHERE json_extract(d.detail_json,'$.changes.rename.transferred')=1
      AND coalesce(json_extract(d.detail_json,'$.changes.rename.recipient_id'),'')=''
    UNION ALL
    SELECT id,group_id,1,json_extract(record_json,'$.details') FROM voided_records
    WHERE json_extract(record_json,'$.details.changes.rename.transferred')=1
      AND coalesce(json_extract(record_json,'$.details.changes.rename.recipient_id'),'')=''"))
  for (row in rows) {
    fail <- function() stop("Cannot verify the original label recipient for Passage ",row$id,
                            ". Choose a backup with the original receipt.")
    detail <- decode(row$detail)
    previous <- detail$changes$rename$previous
    result <- query(db,"SELECT result_json FROM operation_results
      WHERE json_extract(result_json,'$.event_id')=? AND json_extract(result_json,'$.kind')='passage'",row$id)
    if (nrow(result)!=1L || !scalar_text(previous) || !nzchar(previous)) fail()
    receipt <- decode(result$result_json)
    children <- receipt[["children"]]
    if (!identical(receipt[["entity_id"]],row$group_id) || !length(children) ||
        !all(vapply(children,function(child) is_object(child) && scalar_text(child[["label"]]),TRUE))) fail()
    labels <- vapply(children,`[[`,"","label")
    pos <- which(label_keys(labels)==label_keys(previous))
    if (length(pos)!=1L) fail()
    id <- children[[pos]][["group_id"]]
    if (!scalar_text(id) || !nzchar(id) ||
        !id %in% vapply(detail$children,`[[`,"","group_id")) fail()
    if (row$voided) {
      execute(db,"UPDATE voided_records SET record_json=json_set(record_json,
        '$.details.changes.rename.recipient_id',?) WHERE id=?",id,row$id)
    } else {
      if (!nrow(query(db,"SELECT 1 FROM allocations WHERE event_id=? AND child_id=?",row$id,id))) fail()
      execute(db,"UPDATE event_details SET detail_json=json_set(detail_json,
        '$.changes.rename.recipient_id',?) WHERE event_id=?",id,row$id)
    }
  }
}

write_format_2 <- function(source,image) {
  db <- DBI::dbConnect(RSQLite::SQLite(),image,synchronous="full",loadable.extensions=FALSE)
  on.exit(DBI::dbDisconnect(db))
  if (!Sys.chmod(image,"0600")) stop("Could not restrict the converted file's permissions.")
  execute(db,"PRAGMA trusted_schema=OFF")
  initialize_database(db)
  schema <- restore_schema(db)
  execute(db,"PRAGMA foreign_keys=OFF")
  execute(db,"ATTACH DATABASE ? AS staged",DBI::dbGetInfo(source)$dbname)
  write_transaction(db,{
    restore_rows(db,source)
    backup_check(db)
    if (!identical(restore_schema(db),schema) || change_version(db)!=change_version(source))
      stop("Could not verify the converted database.")
  })
  execute(db,"DETACH DATABASE staged")
}

convert_backup <- function(backup,destination) {
  if (schema_version!=2L) stop("Run this converter from Cultr 5.")
  journals <- function(path) paste0(path,c("-wal","-shm","-journal"))
  check_destination <- function() {
    files <- c(destination,journals(destination))
    if (any(file.exists(files)) || any(utils::file_test("-L",files)))
      stop("Choose a new destination without an existing database or journal.")
  }
  check_destination()
  if (!backup_exists(backup) || any(file.exists(journals(backup))))
    stop("Choose a standalone format 1 backup without SQLite journal files.")
  directory <- tempfile(".cultr-upgrade-",tmpdir=dirname(destination))
  if (!dir.create(directory,mode="0700")) stop("Could not create the staging directory.")
  on.exit(unlink(directory,recursive=TRUE,expand=FALSE))
  copy <- file.path(directory,"backup.sqlite")
  image <- file.path(directory,"converted.sqlite")
  if (!file.copy(backup,copy,copy.mode=FALSE)) stop("Could not copy the backup for verification.")
  # Open only the private copy and discard uncommitted previews there.
  db <- DBI::dbConnect(RSQLite::SQLite(),copy,flags=RSQLite::SQLITE_RW,
                       loadable.extensions=FALSE,synchronous=NULL)
  on.exit(DBI::dbDisconnect(db),add=TRUE,after=FALSE)
  execute(db,"PRAGMA trusted_schema=OFF")
  execute(db,"PRAGMA foreign_keys=ON")
  if (query(db,"PRAGMA journal_mode")[[1]]=="wal")
    stop("A WAL file may be missing recent changes. Choose a standalone Cultr 4 backup.")
  check_format_1(db)
  prepare_backup_rows(db,file.size(copy))
  repair_handoffs(db)
  write_format_2(db,image)
  # Publish only the closed, verified image. A hard link never replaces a
  # file created since the first check and needs no cross-volume rename.
  check_destination()
  if (any(file.exists(journals(image))) || !file.link(image,destination))
    stop("Could not publish a standalone database. Use a local filesystem supporting hard links.")
  message("Verified Cultr format 2 database created at ",normalizePath(destination))
}

if (sys.nframe()==0L) {
  args <- commandArgs(trailingOnly=TRUE)
  if (length(args)!=2L) stop("Usage: Rscript --vanilla scripts/upgrade-db.R BACKUP.sqlite NEW.sqlite")
  convert_backup(args[[1]],args[[2]])
}
