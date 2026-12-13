source("src/load.R")
source("src/ui.R")

test_compare <- function() {
  zone <- "America/New_York"
  Sys.setenv(CULTR_TZ=zone)
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  call <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="shiny",client="Compare fixture"))
  save <- function(kind,...) {
    draft <- call("preview_operation",operation=list(kind=kind,...))
    call("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  ids <- function(rows) vapply(rows,`[[`,"","id")
  find <- function(rows,id) rows[[match(id,ids(rows))]]
  group <- function(id) find(view$groups,id)
  event <- function(id) find(view$events,id)
  child <- function(x,i=1L) x$children[[i]]$group_id
  fixture <- save("register_cell_line",name="Demo",clone="A")$entity_id
  other <- save("register_cell_line",name="Demo",clone="B")$entity_id
  vessel <- save("register_vessel",name="Vessel S",unit="plate")$entity_id
  register <- function(label,line=fixture,...) save("register_group",label=label,
    cell_line_id=line,vessel_id=vessel,quantity=6L,...)$entity_id
  at <- "2026-12-08T02:00:00Z"
  observe <- function(id,pct,time=at,...) save("observe",group_id=id,occurred_at=time,
    scope="representative",confluence_pct=pct,...)$event_id
  root <- register("Base",started_at="2026-12-08T01:00:00Z",passage=4L,
                   seed_live_per_unit=0,medium="Initial",treatment="Baseline")
  unknown <- register("Unknown")
  outside <- register("Different clone",other)
  hidden <- observe(outside,10)
  view <- compare_data(db,root,zone)
  stopifnot(view$reference==root,view$zone==zone,length(view$events)==0L,
            setequal(ids(view$groups),c(root,unknown)),group(root)$start_type=="Registration",
            group(root)$start_label=="2026-12-07 20:00",group(root)$initial==0,
            group(root)$basis=="recorded",group(root)$unit=="plate",is.null(group(unknown)$initial),
            is.null(group(unknown)$start_label),identical(group(root)$event_ids,list()))
  # All these events share a timestamp. The selected path must include just
  # its own transfers and observations, with source edits applied once.
  first <- observe(root,16,method="Reader",value_basis="measured",note="Original")
  medium <- save("feed",group_id=root,occurred_at=at,medium="Next")$event_id
  tag <- save("treat",group_id=root,occurred_at=at,treatment="Blue")$event_id
  sibling <- save("identify",group_id=root,label="Sibling",occurred_at=at)
  fork <- save("split_group",group_id=root,occurred_at=at,
               outputs=list(list(label="Branch",quantity=3L)))
  branch <- child(fork)
  parent_only <- observe(root,75)
  second <- observe(branch,35,method="Reader")
  token <- save("identify",group_id=branch,occurred_at=at,label="Tracked")
  tracked <- child(token)
  branch_only <- observe(branch,42)
  day <- "2026-12-09"
  day_event <- observe(tracked,53,day,method="Visual")
  edit <- function(id,field,...) save("correct",event_id=id,group_id=root,field=field,...)
  edit(first,"confluence_pct",replacement_pct=21)
  edit(first,"note",replacement_note="Corrected")
  edit(first,"method",replacement_text="Updated")
  edit(medium,"medium",replacement_text="Revised")
  edit(tag,"treatment",replacement_text="Green")
  save("correct",event_id=token$event_id,group_id=tracked,field="passage",replacement_passage=8L)
  view <- compare_data(db,tracked,zone)
  selected <- group(tracked)
  stopifnot(selected$passage==8L,group(branch)$passage==4L,selected$observations==3L,
            selected$method=="Reader · Updated · Visual",selected$medium=="Revised",
            selected$treatment=="Baseline · Green",selected$start_label==group(root)$start_label,
            selected$initial==0,selected$start_type=="Registration",selected$basis=="recorded",
            identical(unlist(selected$event_ids),c(first,medium,tag,fork$event_id,second,token$event_id,day_event)),
            !any(c(hidden,sibling$event_id,parent_only,branch_only) %in% selected$event_ids),
            !anyDuplicated(ids(view$events)),!hidden %in% ids(view$events),
            event(first)$group_id==root,event(first)$group_label=="Base",event(first)$confluence_pct==21,
            event(first)$note=="Corrected",event(first)$method=="Updated",event(first)$value_basis=="measured",
            event(first)$time_label=="2026-12-07 21:00",event(day_event)$occurred_at==day,
            event(day_event)$time_label==day,event(day_event)$value_basis=="estimate",
            identical(group(child(sibling))$event_ids,list(first,medium,tag,sibling$event_id)))
  # A new episode with the same label has its own observations. Compare
  # registration, transfer, additional seeding and thaw records by stable ID.
  output <- function(label,...) list(label=label,vessel_id=vessel,quantity=2L,...)
  transfer <- save("passage",group_id=branch,occurred_at=day,harvested=2L,
    outputs=list(output("Branch",mode="live_cells",dose=1000)))
  moved <- child(transfer)
  sub <- child(save("identify",group_id=moved,label="Tracked later",occurred_at=day))
  extra <- child(save("seed_more",suspension_id=transfer$suspension_id,occurred_at=day,
                     outputs=list(output("Later",mode="ratio",dose=10))))
  thaw <- save("thaw",label="Thawed",cell_line_id=fixture,vessel_id=vessel,
               occurred_at=at,vials=1L,quantity=1L)$entity_id
  view <- compare_data(db,moved,zone)
  stopifnot(group(branch)$status=="ended",group(moved)$status=="active",
            group(branch)$quantity==0L,group(moved)$quantity==1L,
            group(branch)$label==group(moved)$label,group(moved)$observations==0L,
            group(sub)$start_type=="Passage",group(sub)$basis=="target",group(sub)$initial==1000,
            is.null(group(sub)$started_at),group(sub)$started_on==day,group(sub)$start_label==day,
            group(extra)$start_type=="Additional seeding",is.null(group(extra)$basis),
            group(thaw)$start_type=="Thaw",is.null(group(thaw)$initial))
  for (row in view$groups) {
    history <- call("get_culture_history",group_id=row$id,order="asc")$events
    shown <- Filter(function(e) e$kind %in% c("observe","treat","feed","split_group","identify"),history)
    stopifnot(identical(row$event_ids,as.list(ids(shown))))
  }
  # The selected group is distinct from the owner of a shared point. Keep
  # that distinction across views and reject records from an unrelated clone.
  server <- function(input,output,session) {
    selection <- reactiveVal(root)
    source <- reactiveVal(NULL)
    ctx <- mount_group_views(input,output,session,db,zone,function() change_version(db),
      function() view$groups,function() group(selection()),selection,
      reactiveVal(0L),reactiveVal("asc"),source,function(cursor,title) source(cursor))
  }
  shiny::testServer(server,{
    session$setInputs(open_compare=list(id=tracked),lineage_scope="ancestors",lineage_mode="timeline")
    shared <- ctx$compare(first)
    stopifnot(output$group_view=="compare",selection()==tracked,shared$id==tracked,
              shared$events[[1]]$group_id==root,
              inherits(tryCatch(ctx$compare(hidden),error=identity),"shiny.silent.error"))
    session$setInputs(compare_record=first)
    session$setInputs(compare_lineage=1)
    stopifnot(output$group_view=="lineage",ctx$lineage(tracked)$id==tracked)
    session$setInputs(lineage_compare=1)
    stopifnot(output$group_view=="compare",ctx$compare(first)$id==tracked)
    session$setInputs(compare_history=1)
    stopifnot(output$group_view=="inventory",selection()==tracked)
    session$setInputs(open_lineage=list(id=tracked),lineage_scope="ancestors")
    session$setInputs(lineage_pick=root)
    session$setInputs(lineage_compare=2)
    stopifnot(ctx$compare(first)$id==root)
    session$setInputs(compare_close=1)
    stopifnot(output$group_view=="inventory",selection()==root)
  })
  # Neither the inventory page nor the history page limits the comparison.
  for (i in seq_len(51L)) {
    register(paste("Example",i))
    observe(unknown,i)
  }
  version <- change_version(db)
  view <- compare_data(db,unknown,zone)
  stopifnot(length(view$groups)>50L,length(group(unknown)$event_ids)==51L,
            is.null(group(unknown)$start_label),version==change_version(db),
            inherits(tryCatch(compare_data(db,new_id(db),zone),cultr_error=identity),"cultr_error"))
  cat("PASS: comparison groups, inherited history, corrections, provenance, time precision and pagination.\n")
}
test_compare()
