source("src/load.R")
source("src/ui.R")

test_plan_clock <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  messages <- list()
  server <- function(input,output,session) {
    # Advance the lab clock through the repeated hour using Shiny's virtual time.
    Sys.time <- function() as.POSIXct("2026-11-01 05:59:30",tz="UTC")+session$.now()/1000
    sys.source("src/plans_ui.R",envir=environment())
    session$sendCustomMessage <- function(type,message)
      messages[[type]] <<- c(messages[[type]],list(message))
    version <- reactiveVal(1L)
    plan_revision <- reactiveVal(plan_version(db))
    mount_plans(input,session,db,"America/New_York",version,plan_revision,NULL)
  }
  testServer(server,{
    session$flushReact()
    session$elapse(30001)
    ticks <- messages[["cultr-plan-clock"]]
    stopifnot(length(messages[["cultr-plans"]])==1L,length(ticks)==2L,
      identical(ticks[[1]],list(today="2026-11-01",now="01:59")),
      identical(ticks[[2]],list(today="2026-11-01",now="01:00")))
    version(2L)
    session$flushReact()
    stopifnot(length(messages[["cultr-plans"]])==2L)
  })
  # One record can also complete a task. Both revisions change between
  # polls, but only one updated snapshot should reach the browser.
  sends <- 0L
  workspace <- function(input,output,session) {
    session$sendCustomMessage <- function(type,message) {
      if (type=="cultr-plans") sends <<- sends+1L
    }
    mount_workspace(input,output,session,db,"UTC")
  }
  testServer(workspace,{
    session$flushReact()
    stopifnot(sends==1L)
    add_plan <- function() plan_write(db,list(op="save",mode="new",rows=list(list(kind="observe"))),"UTC")
    add_plan()
    execute(db,"UPDATE change_state SET version=version+1 WHERE singleton=1")
    session$elapse(1200L)
    stopifnot(sends==2L)
    add_plan()
    session$elapse(1200L)
    stopifnot(sends==3L)
  })
  cat("PASS: lab-clock updates and revision-triggered plan snapshots.\n")
}
test_plan_clock()
