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

test_today_queue <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Today test")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",object(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",object(draft_id=draft$draft_id,request_id=new_id(db)),ctx)$entity_id
  }
  line <- save("register_cell_line",name="Example")
  vessel <- save("register_vessel",name="Example",unit="dish")
  group <- function(label) save("register_group",label=label,quantity=1L,cell_line_id=line,vessel_id=vessel)
  a <- group("A")
  b <- group("B")
  today <- "2026-12-10"
  ids <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="observe",day=today,group_id=a),list(kind="observe",day=today,group_id=b),
    list(kind="observe",day=today,group_id=b),list(kind="observe",day=today),
    list(kind="feed",day=today,group_id=b),
    list(kind="observe",day="2026-12-09",group_id=b),
    list(kind="observe",group_id=b))))$ids
  entries <- lapply(ids,function(id) list(id=id,revision=1L))
  queue <- function(which,day=today) plan_observation_queue(db,entries[which],day)
  reject <- function(...) stopifnot(inherits(tryCatch(queue(...),cultr_error=identity),"cultr_error"))
  stopifnot(identical(vapply(queue(c(2,1)),`[[`,"","group_id"),c(b,a)),
    identical(vapply(queue(c(1,2),"2026-12-11"),`[[`,"","group_id"),c(a,b)))
  reject(1)
  reject(c(2,3))
  reject(c(1,4))
  reject(c(1,5))
  reject(c(1,6))
  reject(c(1,7))
  reject(c(1,2),"2026-12-09")
  plan_change(db,ids[[3]],1L,list(needs_review=1L),"Needs review")
  entries[[3]]$revision <- 2L
  reject(c(1,3))
  plan_change(db,ids[[2]],1L,list(notes="Changed"),"Edited")
  reject(c(1,2))
  stopifnot(plan_item(db,ids[[1]])$status=="pending")
  cat("PASS: observation queues check dates, assignments, review flags, group uniqueness and revisions.\n")
}
test_today_queue()
