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
  demo_hash <- function() tools::sha256sum(reset_demo)[[1]]
  original <- demo_hash()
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
  save_counter_preset(db,"Fixture",1,1,NULL)
  saved <- backup_revision(db)
  reject(backup_restore(store,stale),"CONFLICT")
  empty <- backup_preview(store,reset="empty")
  dir <- store$dir
  store$dir <- store$source
  suppressMessages(reject(backup_restore(store,empty)))
  store$dir <- dir
  stopifnot(identical(backup_revision(db),saved),identical(backup_history(store),initial))

  # Simulate a changed read-only installation using only a disposable copy.
  local({
    sys.source("src/backup_restore.R",envir=environment())
    clone <- file.path(root,"bundle.sqlite")
    stopifnot(file.copy(reset_demo,clone))
    reset_demo <- clone
    prior <- backup_preview(store,reset="demo")
    edit <- DBI::dbConnect(RSQLite::SQLite(),clone)
    execute(edit,"UPDATE cell_lines SET name='Altered' WHERE name='HEK999 (Demo)'")
    DBI::dbDisconnect(edit)
    stopifnot(Sys.chmod(clone,"0444"))
    revised <- backup_preview(store,reset="demo")
    stopifnot(identical(revised$target,prior$target),revised$sha256!=prior$sha256)
    reject(backup_restore(store,prior),"CONFLICT")
    stopifnot(Sys.chmod(clone,"0600"))
  })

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
    request("confirm",key=reply$offer$key)
    key <- reply$offer$key
    request("cancel")
    request("confirm",key=key)
    stopifnot(grepl("expired",reply$error),!session$isClosed())
  })
  stopifnot(identical(backup_revision(db),saved),identical(backup_history(store),initial))

  # Both targets use the same transactional restore path and durable safety copies.
  demo <- backup_preview(store,reset="demo")
  recovery <- backup_restore(store,demo)
  active <- list_cultures(db,list())$cultures
  stopifnot(recovery$kind=="before_reset",identical(restore_summary(db),demo$target),
            identical(sort(vapply(active,`[[`,"","label")),c("C02","H11","H13","U01")),
            nrow(query(db,"SELECT id FROM plan_items"))>0L)
  reject(backup_restore(store,empty),"CONFLICT")
  undo <- backup_restore(store,backup_preview(store,reset="empty"))
  stopifnot(undo$kind=="before_reset",identical(backup_revision(db),""),
            identical(restore_summary(db),empty$target),backup_check(db))
  backup_restore(store,backup_preview(store,backup_path(store,recovery$id)))
  stopifnot(identical(backup_revision(db),saved),identical(backup_settings(store),settings),
            length(backup_history(store))==4L,file.exists(backup_path(store,manual$id)),
            identical(demo_hash(),original),identical(stages(),before))
}

test_backup_reset()
cat("PASS: reset choices, confirmation keys, stale data, safety backup, recovery and demo integrity.\n")
