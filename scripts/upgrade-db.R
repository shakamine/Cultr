# Offline conversion from a Cultr 5 backup. Only the operator runs this
# script, from the Cultr 6 directory, before switching databases.
source("scripts/library.R",local=TRUE)
use_cultr_library()
source("src/load.R",local=TRUE)

# SHA-256 of the sorted sqlite_schema definitions in an empty Cultr 5
# database. The cross-release test checks this against the 5.7.0 application.
check_format_2 <- function(db) {
  if (query(db,"PRAGMA application_id")[[1]]!=cultr_id || query(db,"PRAGMA user_version")[[1]]!=2L)
    stop("Unsupported database format. Choose a Cultr 5 format 2 backup.")
  fingerprint <- digest::digest(enc2utf8(json(restore_schema(db))),algo="sha256",serialize=FALSE)
  if (query(db,"PRAGMA encoding")[[1]]!="UTF-8" ||
      fingerprint!="bf6de934a6b58875e013618ae25b876787e35daece53ba87b079180d99b50f3a")
    stop("Incompatible Cultr 5 database schema.")
}

write_format_3 <- function(source,image) {
  db <- DBI::dbConnect(RSQLite::SQLite(),image,synchronous="full",loadable.extensions=FALSE)
  on.exit(DBI::dbDisconnect(db))
  if (!Sys.chmod(image,"0600")) stop("Could not restrict the converted file's permissions.")
  execute(db,"PRAGMA trusted_schema=OFF")
  initialize_database(db)
  schema <- restore_schema(db)
  execute(db,"PRAGMA foreign_keys=OFF")
  execute(db,"ATTACH DATABASE ? AS staged",DBI::dbGetInfo(source)$dbname)
  write_transaction(db,{
    restore_rows(db)
    backup_check(db)
    if (!identical(restore_schema(db),schema) || change_version(db)!=change_version(source))
      stop("Could not verify the converted database.")
  })
  execute(db,"DETACH DATABASE staged")
}

convert_backup <- function(backup,destination) {
  if (schema_version!=3L) stop("Run this converter from Cultr 6.")
  journals <- function(path) paste0(path,c("-wal","-shm","-journal"))
  check_destination <- function() {
    files <- c(destination,journals(destination))
    if (any(file.exists(files)) || any(utils::file_test("-L",files)))
      stop("Choose a new destination without an existing database or journal.")
  }
  check_destination()
  if (!backup_exists(backup) || any(file.exists(journals(backup))))
    stop("Choose a standalone format 2 backup without SQLite journal files.")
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
    stop("A WAL file may be missing recent changes. Choose a standalone Cultr 5 backup.")
  check_format_2(db)
  prepare_backup_rows(db,file.size(copy))
  write_format_3(db,image)
  # Publish only the closed, verified image. A hard link never replaces a
  # file created since the first check and needs no cross-volume rename.
  check_destination()
  if (any(file.exists(journals(image))) || !file.link(image,destination))
    stop("Could not publish a standalone database. Use a local filesystem supporting hard links.")
  message("Verified Cultr format 3 database created at ",normalizePath(destination))
}

if (sys.nframe()==0L) {
  args <- commandArgs(trailingOnly=TRUE)
  if (length(args)!=2L) stop("Usage: Rscript --vanilla scripts/upgrade-db.R BACKUP.sqlite NEW.sqlite")
  convert_backup(args[[1]],args[[2]])
}
