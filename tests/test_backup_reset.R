source("src/load.R")
source("src/ui.R")

test_backup_reset <- function() {
  root <- tempfile("backup-reset-")
  dir.create(root)
  db <- open_database(file.path(root,"live.sqlite"))
  on.exit({ DBI::dbDisconnect(db); unlink(root,recursive=TRUE) })
  store <- backup_store(db)
  reject <- function(expr,code="VALIDATION_ERROR") {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),identical(err$code,code))
  }
  plan_write(db,list(op="save",mode="new",rows=list(list(kind="task",title="Review"))),"UTC")
  backup_configure(store,FALSE,2,"weeks",1)
  settings <- backup_settings(store)
  manual <- backup_create(store)
  initial <- backup_history(store)
  stages <- function() list.files(tempdir(),"^cultr-restore-")
  before <- stages()

  # An unrelated change between the two confirmations invalidates the
  # entire comparison, even when the displayed counts stay the same.
  reject(backup_preview(store,reset="../custom.sqlite"))
  stale <- backup_preview(store,reset="demo")
  plan_write(db,list(op="save",mode="new",rows=list(list(kind="task",title="Later"))),"UTC")
  saved <- backup_revision(db)
  reject(backup_restore(store,stale),"CONFLICT")
  empty <- backup_preview(store,reset="empty")
  dir <- store$dir
  store$dir <- store$source
  suppressMessages(reject(backup_restore(store,empty)))
  store$dir <- dir
  stopifnot(identical(backup_revision(db),saved),identical(backup_history(store),initial))

  # The session keeps exactly the database reviewed, even across midnight.
  today <- function() as.Date(Sys.time(),tz=display_zone())
  start <- today()
  demo <- backup_preview(store,reset="demo")
  day <- as.Date(substr(demo$demo_day,1,10))
  stopifnot(day %in% c(start,today()),is.raw(demo$demo_image),is.null(demo$path),
            identical(stages(),before))
  changed <- demo
  changed$demo_image[1L] <- as.raw(0L)
  reject(backup_restore(store,changed),"CONFLICT")
  stopifnot(identical(backup_revision(db),saved),identical(backup_history(store),initial))

  # Repeated and canceled confirmation keys must never complete the reset.
  runtime <- backup_runtime()
  runtime$store <- store
  reply <- NULL
  server <- function(input,output,session) {
    session$sendCustomMessage <- function(type,message) {
      if (type=="cultr-backup") reply <<- message
    }
    mount_backups(input,session,db,"UTC",runtime)
  }
  testServer(server,{
    request <- function(op,...) session$setInputs(backup_request=list(op=op,...))
    request("reset",target="empty")
    first <- reply$offer
    request("confirm",key=first$key)
    second <- reply$offer
    stopifnot(first$kind=="reset",second$kind=="reset_final",first$key!=second$key,
              identical(first$target,second$target),identical(first$current,second$current))
    request("confirm",key=first$key)
    stopifnot(grepl("expired",reply$error))
    request("reset",target="demo")
    first <- reply$offer
    request("confirm",key=first$key)
    stopifnot(is.null(first$demo_image),is.null(reply$offer$demo_image),
              nzchar(first$demo_day),identical(first$demo_day,reply$offer$demo_day))
    key <- reply$offer$key
    request("cancel")
    request("confirm",key=key)
    stopifnot(grepl("expired",reply$error),!session$isClosed())
  })
  stopifnot(identical(backup_revision(db),saved),identical(backup_history(store),initial))

  # Both targets use the same transactional restore path and durable safety copies.
  recovery <- backup_restore(store,demo)
  active <- list_cultures(db,list())$cultures
  pending <- query(db,"SELECT day FROM plan_items WHERE status='pending' ORDER BY day")$day
  stopifnot(recovery$kind=="before_reset",identical(restore_summary(db),demo$target),
            identical(sort(vapply(active,`[[`,"","label")),c("C02","H11","H13","U01")),
            identical(as.Date(pending),day+c(0,1,1,2,3,3,7,9,10)))
  reject(backup_restore(store,empty),"CONFLICT")
  undo <- backup_restore(store,backup_preview(store,reset="empty"))
  stopifnot(undo$kind=="before_reset",identical(backup_revision(db),""),
            identical(restore_summary(db),empty$target),backup_check(db))
  backup_restore(store,backup_preview(store,backup_path(store,recovery$id)))
  stopifnot(identical(backup_revision(db),saved),identical(backup_settings(store),settings),
            length(backup_history(store))==4L,file.exists(backup_path(store,manual$id)),
            identical(stages(),before))
}

test_backup_reset()
cat("PASS: reset choices, confirmation keys, stale data, safety backup, recovery and demo integrity.\n")
