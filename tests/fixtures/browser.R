# Synthetic G01 fixture for the local Playwright scenarios. Write only to a
# new test file, independently of the user's application database.
source("src/load.R")

browser_fixture <- function(path,scenario) {
  stopifnot(nzchar(path),!file.exists(path),nzchar(scenario))
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  data <- decode(paste(readLines("tests/fixtures/culture.json"),collapse=""))
  ctx <- list(channel="mcp",client="Browser fixture")
  save <- function(kind,fields) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=c(list(kind=kind),fields)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  group <- data$group
  group$cell_line_id <- save("register_cell_line",data$cell_line)$entity_id
  group$vessel_id <- save("register_vessel",data$vessel)$entity_id
  if (scenario=="lineage") group$quantity <- 7L
  if (scenario=="branch") {
    group$passage <- 3L
    group$seed_live_per_unit <- 500000
  }
  if (scenario %in% c("branch","forms"))
    save("register_vessel",list(name="Example plate",unit="plate"))
  if (scenario=="forms") save("register_vessel",list(name="Example flask",unit="flask"))
  data$observation$group_id <- save("register_group",group)$entity_id
  save("observe",data$observation)
  if (scenario=="stock-plans") {
    today <- as.Date(Sys.time(),tz=display_zone())
    group$label <- "Bank"
    group$started_on <- as.character(today-3L)
    group$quantity <- 22L
    source <- save("register_group",group)$entity_id
    for (i in 1:22) {
      stock <- save("freeze",list(group_id=source,quantity=1L,occurred_at=as.character(today-2L),
        label=sprintf("Batch %02d",i),vials=if (i %in% 1:2) 5L+i else 1L))
    }
    save("thaw",list(stock_id=stock$stock_id,label="Other draw",occurred_at=as.character(today-1L),
      vials=1L,vessel_id=group$vessel_id,quantity=1L))
    # Keep completed items in the list even if the exercise crosses midnight.
    day <- as.character(today+1L)
    plan_write(db,list(op="save",mode="new",name="Test starts",rows=list(
      list(kind="thaw",day=day,destinations=list(list(planned_label="Listed")),amounts=list(vials=2L)),
      list(kind="thaw",day=day,destinations=list(list(planned_label="Outside"))),
      list(kind="thaw",day=day,destinations=list(list(planned_label="Later")),amounts=list(vials=2L)))))
  }
  if (scenario=="plan-batch") {
    day <- function(n) as.character(as.Date(Sys.time(),tz=display_zone())+n)
    create <- function(name,...) plan_write(db,list(op="save",mode="new",name=name,rows=list(...)))$ids
    first <- create("First week",
      list(kind="passage",group_id=data$observation$group_id,day=day(0),destinations=list(list(planned_label="Next"))),
      list(kind="task",title="Undated task"),list(kind="task",title="Done",day=day(0)))
    plan_write(db,list(op="task",id=first[[3]],revision=1L,checked=TRUE))
    target <- plan_item(db,first[[1]])$destinations[[1]]$planned_id
    create("Second week",list(kind="observe",planned_id=target,day=day(1)),
      list(kind="task",title="Other",day=day(2),planned_label="G02"))
    group$label <- "G02"
    save("register_group",group)
  }
  if (scenario=="plan-restore") {
    day <- function(n) as.character(as.Date(Sys.time(),tz=display_zone())+n)
    plan <- new_plan(db,"Shared starts")
    output <- new_planned_group(db,"")
    for (n in c(1L,10L))
      plan_insert(db,list(plan_id=plan,kind="thaw",day=day(n),destinations=list(list(planned_id=output))))
    plan_insert(db,list(plan_id=plan,kind="feed",day=day(2),planned_id=output))
    # A previous version allowed a new follow-up to reference a canceled start.
    old <- new_planned_group(db,"Legacy")
    start <- plan_insert(db,list(plan_id=plan,kind="passage",day=day(3),destinations=list(list(planned_id=old))))
    plan_write(db,list(op="cancel",id=start,revision=1L))
    plan_insert(db,list(plan_id=plan,kind="observe",day=day(4),planned_id=old))
  }
  if (scenario=="plan-grid") {
    # 6.4 stored the seeding unit without an explicit culture mode.
    plan <- new_plan(db,"Earlier outputs")
    today <- as.Date(Sys.time(),tz=display_zone())
    old_branch <- function(source,label,mode) {
      output <- new_planned_group(db,label)
      plan_insert(db,list(plan_id=plan,kind="passage",day=as.character(today),group_id=source,
        destinations=list(list(planned_id=output)),amounts=list(outputs=list(list(mode=mode,dose=100)))))
      plan_insert(db,list(plan_id=plan,kind="feed",day=as.character(today+1L),planned_id=output))
    }
    old_branch(data$observation$group_id,"Old volume","live_cells_ml")
    group$label <- "G02"
    group$culture_mode <- "suspension"
    suspension <- save("register_group",group)$entity_id
    old_branch(suspension,"Old area","live_cells_cm2")
    # A shared output and its follow-up as saved before independent copies.
    repeated <- new_plan(db,"Repeated starts")
    shared <- new_planned_group(db,"Shared dates")
    for (offset in c(5L,1L))
      plan_insert(db,list(plan_id=repeated,kind="passage",day=as.character(today+offset),time="09:00",
        group_id=if (offset==1L) suspension else data$observation$group_id,
        destinations=list(list(planned_id=shared))))
    plan_insert(db,list(plan_id=repeated,kind="feed",day=as.character(today+2L),time="08:00",planned_id=shared))
  }
  if (scenario=="plan-entry") {
    plan_insert(db,list(plan_id=new_plan(db,"Change starts"),kind="observe",group_id=data$observation$group_id))
    old <- new_plan(db,"Earlier starts")
    plan_insert(db,list(plan_id=old,kind="register_group",planned_id=new_planned_group(db,"Old assignment")))
    plan_insert(db,list(plan_id=old,kind="thaw",group_id=data$observation$group_id))
    start <- list(planned_label="Named thaw",planned_key="draft:thaw")
    plan_write(db,list(op="save",mode="new",name="Start and feed",rows=list(
      list(kind="thaw",destinations=list(start)),c(list(kind="feed"),start))))
    shared <- list(planned_label="Shared future",planned_key="draft:shared")
    plan_write(db,list(op="save",mode="new",name="Ambiguous starts",rows=list(
      list(kind="thaw",destinations=list(shared)),list(kind="thaw",destinations=list(shared)),
      c(list(kind="feed"),shared))))
  }
  if (scenario=="recovery") {
    group$label <- "G02"
    save("register_group",group)
    tomorrow <- as.character(as.Date(Sys.time(),tz=display_zone())+1L)
    plan_write(db,list(op="save",mode="new",rows=list(list(kind="task",title="Review",day=tomorrow))))
  }
  if (scenario=="suspension-entry") {
    group$culture_mode <- "suspension"
    group$volume_per_vessel_ml <- 3.5
    group$label <- "G02"
    second <- save("register_group",group)$entity_id
    group$volume_per_vessel_ml <- 2
    group$label <- "G03"
    third <- save("register_group",group)$entity_id
    today <- as.character(as.Date(Sys.time(),tz=display_zone()))
    plan_write(db,list(op="save",mode="new",rows=list(
      list(kind="observe",day=today,time="09:00",group_id=data$observation$group_id),
      list(kind="observe",day=today,time="10:00",group_id=second),
      list(kind="observe",group_id=third))))
  }
  if (scenario=="quick-entry") {
    other <- group
    other$label <- "G02"
    other$cell_line_id <- save("register_cell_line",list(name="Second line"))$entity_id
    other$medium <- "Second medium"
    # Older names beyond the three recent suggestions, including a spelling
    # shared by both lines. Keep the active groups' histories unchanged.
    previous <- function(row,media) {
      row$label <- paste("Previous",row$label)
      row$medium <- media[1L]
      id <- save("register_group",row)$entity_id
      for (name in media[-1L])
        save("feed",list(group_id=id,occurred_at="2026-12-02",medium=name))
      save("end",list(group_id=id,occurred_at="2026-12-03",quantity=row$quantity))
    }
    previous(group,c("DMEM + low","DMEM + high","DMEM basic"))
    previous(other,c("dMEM + HIGH","DMEM + serum","DMEM plain"))
    second <- save("register_group",other)$entity_id
    group$label <- "G03"
    save("register_group",group)
    today <- as.character(as.Date(Sys.time(),tz=display_zone()))
    plan_write(db,list(op="save",mode="new",rows=list(
      list(kind="observe",group_id=data$observation$group_id),
      list(kind="observe",day=as.character(as.Date(today)-1L),time="07:30",group_id=second),
      list(kind="feed",day=today,time="08:30",group_id=second),
      list(kind="observe",day=today,time="09:00",group_id=second),
      list(kind="observe",day=today,time="10:00",group_id=second))))
  }
  if (scenario=="plan-today") {
    first <- data$observation$group_id
    group$label <- "G02"
    second <- save("register_group",group)$entity_id
    day <- function(offset=0) as.character(as.Date(Sys.time(),tz=display_zone())+offset)
    plan_write(db,list(op="save",mode="new",name="Daily checks",rows=list(
      list(kind="task",day=day(),title="Review images"),
      list(kind="observe",day=day(),group_id=first,time="09:00"),
      list(kind="observe",day=day(),group_id=first,time="10:00"),
      list(kind="observe",day=day(),group_id=second,time="08:00",notes="First check"),
      list(kind="observe",day=day()),
      list(kind="observe",day=day(),planned_label="Future group"),
      list(kind="treat",day=day(),group_id=first,amounts=list(treatment="First marker")),
      list(kind="treat",day=day(-1),time="14:30",group_id=first),
      list(kind="register_group",day=day(-1),destinations=list(list(planned_label=""))),
      list(kind="feed",day=day(-1),group_id=first),
      list(kind="observe",day=day(-1),group_id=first,time="08:00"),
      list(kind="observe",day=day(-1),group_id=first,time="08:00",notes="Repeat check"),
      list(kind="observe",day=day(-1),group_id=second,time="09:00"),
      list(kind="observe",day=day(1),group_id=first),
      list(kind="observe",group_id=second))))
  }
  if (scenario=="saved-links") {
    first <- data$observation$group_id
    group$label <- "G02"
    second <- save("register_group",group)$entity_id
    today <- as.Date(Sys.time(),tz=display_zone())
    add <- function(kind,id,offset=0L,time=NULL)
      list(kind=kind,group_id=id,day=as.character(today+offset),time=time)
    plan_write(db,list(op="save",mode="new",name="Morning checks",rows=list(
      add("feed",first),add("observe",second),
      add("observe",first,time="09:00"),add("observe",first,time="10:00"),add("observe",first,time="11:00"),
      add("observe",first,-1L,"08:00"),add("observe",second,-1L,"09:00"),add("feed",first,-1L))))
  }
  if (scenario=="saved-notice") {
    for (i in 2:22) {
      group$label <- sprintf("G%02d",i)
      save("register_group",group)
    }
  }
  if (scenario=="reference") {
    group$label <- "G02"
    save("register_group",group)
    for (i in seq_len(21L)) {
      save("register_cell_line",list(name=sprintf("Series %02d",i),clone=paste0("C",i),source="Fixture 100%"))
      save("register_vessel",list(name=sprintf("Tray %02d",i),unit="plate",area_cm2=10,area_source=paste0("Lot ",i)))
    }
  }
  if (scenario=="thaw-counts")
    plan_write(db,list(op="save",mode="new",rows=list(
      list(kind="passage",group_id=data$observation$group_id,destinations=list(list(planned_label="Reserved"))))))
  if (scenario %in% c("frozen-stock","ended","inventory-lineage")) {
    save("freeze",list(group_id=data$observation$group_id,quantity=if (scenario=="ended") group$quantity else 1L,occurred_at="2026-12-04",
                       label=strrep("AB1234",20L),vials=3L,storage_location="Box A",cells_per_vial=100L))
    if (scenario=="ended") group$quantity <- 1L
    if (scenario=="frozen-stock")
      group$cell_line_id <- save("register_cell_line",list(name="Example Line",clone="Second clone"))$entity_id
    group$label <- "G02"
    group$passage <- 4L
    source <- save("register_group",group)$entity_id
    # Sunday in the lab, Monday in UTC. The destination will be P5.
    entry <- save("passage",list(group_id=source,harvested=1L,occurred_at="2026-12-07T03:30Z",
      freeze=list(label="Lot B",vials=2L,storage_location="Box B",cells_per_vial=200L),
      outputs=list(list(label="G03",vessel_id=group$vessel_id,quantity=1L,mode="ratio"))))
    if (scenario=="ended") {
      save("end",list(group_id=entry$children[[1L]]$group_id,quantity=1L,occurred_at="2026-12-08",note="Project complete"))
      draw <- save("thaw",list(stock_id=entry$stock_id,label="From B",vials=1L,
        vessel_id=group$vessel_id,quantity=1L,occurred_at="2026-12-10"))
      save("end",list(group_id=draw$entity_id,quantity=1L,occurred_at="2026-12-14",note="Review complete"))
      prior <- group
      prior$label <- "Earlier"
      prior$started_on <- "2026-10-30"
      old <- save("register_group",prior)
      save("end",list(group_id=old$entity_id,quantity=1L,occurred_at="2026-11-25"))
    }
    group$passage <- 3L
    group$label <- "G04"
    primary <- save("register_group",group)$entity_id
    group$label <- "G05"
    secondary <- save("register_group",group)$entity_id
    save("passage",list(group_id=primary,harvested=1L,occurred_at="2026-12-08",
      additional_pooled_sources=list(list(group_id=secondary,harvested=1L)),
      freeze=list(label="Lot C",vials=2L,storage_location="Box C",cells_per_vial=200L),
      outputs=list(list(label="G06",vessel_id=group$vessel_id,quantity=1L,mode="ratio"))))
    if (scenario=="frozen-stock") plan_write(db,list(op="save",mode="new",rows=list(
      list(kind="thaw",day=as.character(as.Date(Sys.time(),tz=display_zone()))))))
    if (scenario=="inventory-lineage") {
      save("split_group",list(group_id=source,occurred_at="2026-12-09",outputs=list(list(label="G07",quantity=1L))))
      save("split_group",list(group_id=primary,occurred_at="2026-12-09",outputs=list(list(label="G08",quantity=1L))))
      yesterday <- as.character(as.Date(Sys.time(),tz=display_zone())-1)
      observe <- function(id,time) list(kind="observe",group_id=id,day=yesterday,time=time)
      plan_write(db,list(op="save",mode="new",rows=list(
        observe(source,"09:00"),observe(data$observation$group_id,"10:00"),
        observe(entry$children[[1L]]$group_id,"11:00"))))
    }
  }
  execute(db,"VACUUM INTO ?",path)
}

browser_fixture(Sys.getenv("CULTR_BROWSER_FIXTURE"),Sys.getenv("CULTR_BROWSER_SCENARIO"))
