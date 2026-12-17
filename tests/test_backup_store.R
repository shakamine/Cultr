source("src/load.R")

test_backup_store <- function() {
  root <- tempfile("backup-store-")
  dir.create(root)
  path <- file.path(root,"test database.sqlite")
  db <- open_database(path)
  on.exit({DBI::dbDisconnect(db); unlink(root,recursive=TRUE)})
  now <- as.POSIXct("2026-01-01 15:30:00",tz="UTC")
  day <- function(n) now+86400*n
  reject <- function(expr) stopifnot(inherits(try(force(expr),silent=TRUE),"try-error"))
  ctx <- list(channel="mcp",client="Backup fixture")
  preview <- function(...) dispatch_tool(db,"preview_operation",object(operation=list(...)),ctx)
  commit <- function(d) dispatch_tool(db,"commit_operation",
    object(draft_id=d$draft_id,request_id=new_id(db)),ctx)$entity_id
  ids <- function() vapply(backup_history(store),`[[`,"","id")
  visit <- function(n) backup_visit(store,day(n))

  # No catalog or snapshot on startup or through the MCP service.
  directory <- paste0(normalizePath(path,winslash="/"),".backups")
  draft <- preview(kind="register_cell_line",name="Synthetic")
  stopifnot(!file.exists(directory),!any(grepl("backup|restore",names(catalog))))
  store <- backup_store(db)
  stopifnot(identical(store$dir,directory),is.null(visit(0)),is.null(backup_due(store)),
    !length(ids()),identical(backup_settings(store),list(enabled=TRUE,interval=7L,unit="days",keep=10L)))
  line <- commit(draft)
  stopifnot(!length(ids()),is.null(backup_last_success(store)),file.exists(paste0(path,"-wal")))
  first <- visit(0)
  stopifnot(first$kind=="automatic",is.null(first$note),identical(ids(),first$id),
    identical(backup_history(store)[[1]],first),
    identical(backup_last_success(store),utc_now(now)),identical(backup_due(store),utc_now(day(7))))
  file <- backup_path(store,first$id)
  stopifnot(first$size==file.size(file),!any(file.exists(paste0(file,c("-shm","-wal","-journal")))))
  # The downloaded main file alone contains data committed in the live WAL.
  download <- file.path(root,"download.sqlite")
  stopifnot(file.copy(file,download))
  snapshot <- DBI::dbConnect(RSQLite::SQLite(),download,flags=RSQLite::SQLITE_RO)
  stopifnot(backup_check(snapshot),query(snapshot,"PRAGMA journal_mode")[[1]]=="delete",
    query(snapshot,"SELECT id FROM cell_lines")$id==line,backup_revision(snapshot)==backup_revision(db),
    !DBI::dbExistsTable(snapshot,"history"),!DBI::dbExistsTable(snapshot,"settings"))
  DBI::dbDisconnect(snapshot)

  revision <- backup_revision(db)
  vessel <- preview(kind="register_vessel",name="Test",unit="dish")
  stopifnot(identical(backup_revision(db),revision),is.null(visit(7)),is.null(visit(28)),
    backup_due(store)==utc_now(day(7)),backup_last_success(store)==first$created_at)
  vessel <- commit(vessel)
  stopifnot(identical(ids(),first$id),backup_due(store)==utc_now(day(7)))
  second <- visit(28)
  group <- commit(preview(kind="register_group",label="Fixture",quantity=1L,
    cell_line_id=line,vessel_id=vessel))
  stopifnot(identical(ids(),c(second$id,first$id)),is.null(visit(34)),visit(35)$kind=="automatic")

  backup_configure(store,FALSE,2,"weeks",1)
  store <- backup_store(db)
  stopifnot(identical(backup_settings(store),list(enabled=FALSE,interval=2L,unit="weeks",keep=1L)),
    is.null(backup_due(store)),is.null(visit(60)),length(ids())==3L)
  for (bad in list(0,-1L,1.25,.Machine$integer.max+1,NA,Inf,"1",NULL,c(1,2))) {
    interval <- tryCatch(backup_configure(store,TRUE,bad,"days",1),cultr_error=identity)
    keep <- tryCatch(backup_configure(store,TRUE,1,"days",bad),cultr_error=identity)
    stopifnot(inherits(interval,"cultr_error"),inherits(keep,"cultr_error"),
              grepl("Backup interval.*1 to 2,147,483,647",interval$message),
              grepl("Keep latest.*1 to 2,147,483,647",keep$message))
  }
  reject(backup_configure(store,1,1,"weeks",1))
  reject(backup_configure(store,TRUE,1,"months",1))
  reject(backup_create(store,"unknown"))
  reject(backup_create(store,note=list("note")))
  note <- "Before maintenance <&>"
  manual <- backup_create(store,note=note,now=day(60))
  before <- write_transaction(db,backup_create(store,"before_restore",now=day(60)))
  backup_configure(store,TRUE,2,"weeks",1)
  stopifnot(backup_history(store)[[2]]$note==note,backup_history(store)[[1]]$kind=="before_restore",
    backup_due(store)==utc_now(day(74)),is.null(visit(74)),length(ids())==5L)

  # No generation can be removed by a skip or a failed verification.
  protected <- ids()
  files <- list.files(directory,all.files=TRUE)
  # A catalog reader can allow INSERT/DELETE yet block the final COMMIT.
  reader <- DBI::dbConnect(RSQLite::SQLite(),file.path(directory,"catalog.db"))
  DBI::dbBegin(reader)
  query(reader,"SELECT id FROM history")
  backup_catalog(store,function(catalog) {
    execute(catalog,"PRAGMA busy_timeout=10")
    reject(backup_publish(store,catalog,"automatic",NULL,day(75),FALSE))
    reject(backup_remove(store,catalog,manual$id))
  })
  DBI::dbRollback(reader)
  DBI::dbDisconnect(reader)
  stopifnot(identical(protected,ids()),identical(files,list.files(directory,all.files=TRUE)))

  execute(db,"PRAGMA foreign_keys=OFF")
  execute(db,"UPDATE culture_groups SET vessel_id='missing' WHERE id=?",group)
  execute(db,"PRAGMA foreign_keys=ON")
  stopifnot(is.null(visit(75)),scalar_text(store$error),nzchar(store$error),identical(protected,ids()),
    identical(files,list.files(directory,all.files=TRUE)),backup_last_success(store)==utc_now(day(60)))
  stopifnot(grepl("missing data",store$error),!grepl("SQLite|foreign key",store$error))
  reject(backup_create(store,"before_restore",now=day(75)))
  store <- backup_store(db)
  execute(db,"UPDATE culture_groups SET vessel_id=? WHERE id=?",vessel,group)
  stopifnot(is.null(visit(76)),scalar_text(store$error),nzchar(store$error),identical(protected,ids()))

  # Independent plan, schedule status and legacy data changes must each qualify.
  version <- change_version(db)
  write <- function(...) plan_write(db,list(...),"UTC")
  task <- write(op="save",mode="new",rows=list(list(kind="task",title="Review")))$ids[[1]]
  automatic <- visit(76)
  stopifnot(is.null(store$error),is.null(backup_store(db)$error),!file.exists(file),
    identical(ids(),c(automatic$id,before$id,manual$id)))
  plan_change(db,task,1L,list(status="canceled"),"Canceled")
  stopifnot(is.null(visit(89)),visit(90)$kind=="automatic")
  execute(db,"INSERT INTO counter_presets VALUES ('Fixture',1,1,NULL)")
  stopifnot(visit(104)$kind=="automatic",identical(change_version(db),version),length(ids())==3L,
    all(c(manual$id,before$id) %in% ids()),is.null(visit(118)))
  revision <- backup_revision(db)
  execute(db,"UPDATE counter_presets SET consumed_ul=2")
  stopifnot(backup_revision(db)!=revision)

  # The catalog is authoritative even if another .sqlite file appears.
  unknown <- new_id(db)
  stray <- file.path(directory,paste0(unknown,".sqlite"))
  stopifnot(file.copy(download,stray))
  for (id in list(NULL,NA,"../catalog.db",c(before$id,manual$id),first$id,unknown)) {
    reject(backup_path(store,id))
    reject(backup_delete(store,id))
  }
  last <- backup_last_success(store)
  backup_delete(store,manual$id)
  backup_delete(store,before$id)
  stopifnot(file.exists(stray),length(ids())==1L,backup_last_success(store)==last)
  backup_delete(store,ids()[1])
  stopifnot(!length(ids()),is.null(visit(117)),backup_last_success(store)==last)

  # A blocked directory must not prevent launching, saving or a later retry.
  other <- open_database(file.path(root,"other.sqlite"))
  blocked <- backup_store(other)
  stopifnot(file.create(blocked$dir))
  plan_write(other,list(op="save",mode="new",rows=list(list(kind="task",title="Review"))),"UTC")
  stopifnot(is.null(backup_visit(blocked,day(1))),scalar_text(blocked$error),nzchar(blocked$error),
    !length(backup_history(blocked)),is.null(backup_due(blocked)))
  reject(backup_create(blocked,now=day(1)))
  stopifnot(file.remove(blocked$dir),backup_visit(blocked,day(2))$kind=="automatic",
    is.null(blocked$error),!length(ids()))
  # A missing file must not count as a retained generation.
  backup_configure(blocked,TRUE,1,"days",2)
  missing <- backup_create(blocked,"automatic",now=day(3))
  stopifnot(file.remove(backup_path(blocked,missing$id)))
  backup_create(blocked,"automatic",now=day(4))
  stopifnot(length(backup_history(blocked))==2L)
  backup_create(blocked,"automatic",now=day(5))
  stopifnot(length(backup_history(blocked))==2L,backup_history(blocked)[[2]]$created_at==utc_now(day(4)))
  DBI::dbDisconnect(other)
}
test_backup_store()
cat("PASS: standalone WAL backups, visit scheduling, persistence, failure-safe retention and recovery.\n")
