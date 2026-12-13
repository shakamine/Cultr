source("src/load.R")
library(shiny)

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
    mount_plans(input,session,db,"America/New_York",version,NULL)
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
  cat("PASS: lab-clock updates and revision-triggered plan snapshots.\n")
}
test_plan_clock()
