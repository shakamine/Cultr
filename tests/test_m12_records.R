source("src/load.R")
source("src/ui.R")

test_group_records <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Routine entry test")
  zone <- "America/New_York"
  call <- function(tool,...) dispatch_tool(db,tool,object(...),ctx)
  draft <- function(kind,...) call("preview_operation",operation=list(kind=kind,...))
  commit <- function(d,links=NULL,key=new_id(db)) dispatch_tool(db,"commit_operation",
    object(draft_id=d$draft_id,request_id=key),c(ctx,list(plan_links=links)))
  save <- function(...) commit(draft(...))
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  group <- save("register_group",label="A",cell_line_id=line,vessel_id=vessel,quantity=4L)$entity_id
  day <- "2026-12-02"
  timed <- "2026-12-03T17:50:00Z"
  entries <- function() call("get_culture_history",group_id=group)$events
  event <- function(id) Filter(function(e) e$id==id,entries())[[1]]
  current <- function() call("list_cultures")$cultures[[1]]
  compare <- function() compare_data(db,group,zone)
  observed <- function() {
    chart <- compare()
    points <- Filter(function(e) e$kind=="observe" && e$id %in% chart$groups[[1]]$event_ids,chart$events)
    vapply(points,`[[`,"","id")
  }
  lineage <- function() lineage_data(db,group,observe=TRUE,feed=TRUE)
  edit <- function(id,field,...) save("correct",group_id=group,event_id=id,field=field,...)
  observe <- function(...) draft("observe",group_id=group,occurred_at=day,...)
  ref <- call("get_reference_data")
  stopifnot(setequal(unlist(ref$operations),c("register_group","register_cell_line","register_vessel",
    "edit_cell_line","edit_vessel","observe","feed","treat","end_treatment","note","passage","split_group","freeze",
    "thaw","harvest_cells","harvest_supernatant","end","correct","void")))
  reject(draft("unknown",group_id=group,occurred_at=day))
  reject(observe())
  reject(observe(confluence_pct=20,scope="unsupported"))
  reject(observe(confluence_pct=20,sampled_quantity=5L))
  obs <- observe(confluence_pct=0,note="Checked")
  retired <- c("scope","sampled_quantity","value_basis")
  stopifnot(!length(obs$warnings),!any(retired %in% names(obs$operation)))
  for (kind in c("observe","feed","treat"))
    stopifnot(!any(retired %in% names(operation_schemas[[kind]]$properties)))
  stopifnot(!any(retired %in% names(edit_labels)))
  saved <- commit(obs)
  first <- event(saved$event_id)
  stopifnot(is.null(first$sampled_quantity),first$target_quantity==4L,
            first$confluence_pct==0,first$note=="Checked")
  second <- commit(observe(confluence_pct=25))
  stopifnot(!any(paste0("last_",retired) %in% names(current())),
            identical(observed(),c(first$id,second$event_id)))

  # Clearing a slider omits the field entirely, including after selecting 0%.
  for (kind in c("feed","treat")) {
    f <- list(kind=kind,group=list(id=group))
    input <- list(performed_day=as.Date(day),performed_mode="day",confluence_pct=0,
      medium="Routine",treatment="Repeat",performed_by="User",note="Kept")
    op <- form_operation(f,input,zone)
    stopifnot(identical(op$confluence_pct,0),!any(retired %in% names(op)))
    input$confluence_pct <- NULL
    op <- form_operation(f,input,zone)
    d <- call("preview_operation",operation=op)
    stopifnot(is.null(d$observation),d$changes$events_added==1L,d$changes$observations_added==0L,
              is.null(op$confluence_pct),is.null(op$sampled_quantity),op$note=="Kept")
    commit(d)
    stopifnot(current()$last_confluence_pct==25,identical(observed(),c(first$id,second$event_id)))
  }
  reject(draft("feed",group_id=group,occurred_at=day,confluence_pct=101))
  reject(draft("feed",group_id=group,occurred_at=day,sampled_quantity=1L))
  reject(draft("feed",group_id=group,occurred_at=day,confluence_pct=0,sampled_quantity=5L))
  paired <- draft("feed",group_id=group,occurred_at=day,confluence_pct=0)
  stopifnot(paired$observation$confluence_pct==0,!any(retired %in% names(paired$observation)))
  reject(draft("treat",group_id=group,occurred_at=day,treatment=" ",confluence_pct=30))
  pair <- function() draft("feed",group_id=group,occurred_at=timed,medium="Later",
    confluence_pct=0,note="Primary only",performed_by="User")
  d <- pair()
  stopifnot(d$changes$events_added==2L,d$changes$observations_added==1L)
  before <- entries()
  revision <- current()$revision
  execute(db,"CREATE TEMP TRIGGER fail_observation BEFORE INSERT ON observations
    BEGIN SELECT RAISE(ABORT,'Test rollback'); END")
  stopifnot(inherits(try(commit(d),silent=TRUE),"try-error"),identical(entries(),before),
            current()$revision==revision, current()$medium=="Routine")
  execute(db,"DROP TRIGGER fail_observation")
  id <- new_id(db)
  result <- commit(d,key=id)
  primary <- event(result$event_id)
  extra <- event(result$observation_event_id)
  receipt <- function(pair) {
    ids <- c(pair$event_id,pair$observation_event_id)
    gsub("[[:space:]]+"," ",as.character(saved_notice_ui(saved_entries(db,ids),zone)))
  }
  stopifnot(grepl("0% + Feed",receipt(result),fixed=TRUE))
  stopifnot(identical(commit(d,key=id),result),length(entries())==length(before)+2L,
            primary$kind=="feed",primary$note=="Primary only",is.null(extra$note),
            extra$kind=="observe",extra$confluence_pct==0,extra$occurred_at==timed,
            extra$performed_by=="User",primary$performed_by==extra$performed_by,
            current()$last_confluence_pct==0,identical(observed(),c(first$id,second$event_id,extra$id)))
  edit(primary$id,"medium",replacement_text="Edited")
  edit(extra$id,"confluence_pct",replacement_pct=35)
  stopifnot(event(primary$id)$medium=="Edited",current()$last_confluence_pct==35)

  # The primary and accompanying records have independent, optional links.
  plan <- new_plan(db,"Upcoming")
  add <- function(kind) plan_insert(db,list(plan_id=plan,kind=kind,group_id=group,day=day))
  scheduled <- add("observe")
  d <- pair()
  links <- plan_link_preview(db,d)
  stopifnot(length(links$candidates)==0L,length(links$observations)==1L,
    grepl("plan_observation_link",as.character(plan_link_controls(links))),
    is.null(plan_link_inputs(links,list(plan_observation_link="none"))))
  unscheduled <- commit(d)
  stopifnot(plan_item(db,scheduled)$status=="pending")
  treatment <- add("treat")
  d <- draft("treat",group_id=group,occurred_at="2026-12-04",treatment="Two",
             confluence_pct=45,note="Treatment only")
  input <- list(plan_link=treatment,plan_observation_link=scheduled)
  choices <- function() plan_link_inputs(plan_link_preview(db,d,treatment),input)
  stale <- choices()
  reject(plan_link_inputs(links,list(plan_observation_link=treatment)))
  plan_change(db,scheduled,1L,list(notes="Changed"),"Edited")
  before <- entries()
  reject(commit(d,stale))
  stopifnot(identical(before,entries()),plan_item(db,treatment)$status=="pending")
  result <- commit(d,choices())
  stopifnot(grepl("45% + Treat",receipt(result),fixed=TRUE))
  stopifnot(plan_item(db,treatment)$event_id==result$event_id,
    plan_item(db,scheduled)$event_id==result$observation_event_id,
    event(result$event_id)$note=="Treatment only",is.null(event(result$observation_event_id)$note),
    is.null(event(result$event_id)$details$operation$confluence_pct),
    event(result$observation_event_id)$occurred_at=="2026-12-04",current()$last_confluence_pct==45,
    identical(observed(),c(first$id,second$event_id,extra$id,unscheduled$observation_event_id,result$observation_event_id)))

  reject(draft("note",group_id=group,occurred_at=day,note=" \u3000\n"))
  reject(draft("note",occurred_at=day,note="No group"))
  reject(draft("note",group_id=group,occurred_at=day))
  state <- function() list(compare=compare(),lineage=lineage(),quantity=current()$quantity,
    observation=current()$last_observed_at,percentage=current()$last_confluence_pct)
  baseline <- state()
  record <- save("note",group_id=group,occurred_at=day,note="One\nTwo")
  stopifnot(identical(baseline,state()),event(record$event_id)$note=="One\nTwo")
  reject(edit(record$event_id,"note",clear_value=TRUE))
  edit(record$event_id,"note",replacement_note="Revised")
  edit(record$event_id,"occurred_at",replacement_at=timed)
  note <- event(record$event_id)
  stopifnot(identical(baseline,state()),note$note=="Revised",note$occurred_at==timed,
            history_headline(note,current(),zone)=="Revised",
            !nrow(query(db,"PRAGMA foreign_key_check")))

  # The treatment strip stays on screen without a timer. Show a fixed local time.
  save("treat",group_id=group,occurred_at=timed,treatment="Example",ongoing=TRUE)
  strip <- as.character(ongoing_treatments_ui(current(),zone))
  stopifnot(grepl("2026-12-03 12:50",strip,fixed=TRUE))
}

test_group_records()
cat("PASS: standalone notes, observation fields, atomic Feed/Treat pairs and schedule links.\n")
