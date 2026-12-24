test_history_plan <- function() {
  source("src/load.R",local=TRUE)
  source("src/ui.R",local=TRUE)
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  zone <- "America/New_York"
  Sys.setenv(CULTR_TZ=zone)
  ctx <- list(channel="shiny",client="History planning test")
  call <- function(tool,...) dispatch_tool(db,tool,object(...),ctx)
  save <- function(kind,...) {
    d <- call("preview_operation",operation=list(kind=kind,...))
    call("commit_operation",draft_id=d$draft_id,request_id=new_id(db))
  }
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  other <- save("register_vessel",name="Second",unit="plate")$entity_id
  register <- function(label) save("register_group",label=label,quantity=4L,cell_line_id=line,
                                   vessel_id=vessel,seed_live_per_unit=0)
  origin <- register("Group")
  root <- origin$entity_id
  start <- "2026-11-01"
  pick <- function(group,...) history_plan_context(db,group,c(...),zone)
  transfer <- save("passage",group_id=root,harvested=4L,occurred_at="2026-03-08T03:00:00Z",
    volume_ml=5,note="Source operation note",performed_by="Private operator",outputs=list(
      list(label="Side",quantity=1L,vessel_id=other,mode="live_cells",dose=250),
      list(label="Group",quantity=3L,vessel_id=vessel,mode="ratio")))
  child <- transfer$children[[2]]$group_id
  event <- function(kind,at,...) save(kind,group_id=child,occurred_at=at,...)
  pair <- event("feed","2026-03-09T13:15:00Z",medium="Example",confluence_pct=40,note="Original")
  correction <- save("correct",group_id=child,event_id=pair$event_id,field="note",
                     replacement_note="Latest",reason="Private correction")
  day <- "2026-03-10"
  note <- event("note",day,note="First line\nSecond line")
  simple <- event("note",day,note="Single line")
  long <- event("note",day,note=strrep("Long ",42))
  observation <- event("observe",day,confluence_pct=90)
  split <- event("split_group",day,outputs=list(list(label="Subset",quantity=1L)))
  subset <- split$children[[1]]$group_id
  end <- save("end",group_id=subset,occurred_at="2026-03-11",quantity=1L)
  reject(pick(subset,origin$event_id))
  reject(pick(subset,correction$event_id))
  # Count rows at the database boundary, before any filtering in R.
  read <- query
  fetched <- list()
  query <- function(db,sql,...) {
    rows <- read(db,sql,...)
    if ("detail_json" %in% names(rows)) fetched[[length(fetched)+1L]] <<- rows$id
    stopifnot(!"relation" %in% names(rows))  # Neither read needs the parent list.
    rows
  }
  item <- pick(subset,note$event_id,pair$observation_event_id,pair$event_id,
               transfer$event_id,pair$event_id,end$event_id)
  record <- read_history_record(db,pair$event_id)
  query <- read
  stopifnot(record$note=="Latest",
            identical(fetched,list(vapply(item$events,`[[`,"","id"),pair$event_id)))
  before <- change_version(db)
  direct <- pick(child,pair$event_id,observation$event_id)
  stopifnot(history_plan_direct(direct,child), !history_plan_direct(direct,root),
    !history_plan_direct(item,child), !history_plan_direct(pick(root,transfer$event_id),root),
    !history_plan_direct(pick(child,split$event_id),child),
    !history_plan_direct(pick(subset,end$event_id),subset))
  defaults <- history_plan_rows(item,start)
  stopifnot(length(defaults)==5L,
    identical(vapply(defaults,`[[`,"","kind"),c("passage","feed","observe","task","end")),
    identical(vapply(defaults,`[[`,"","day"),c(start,"2026-11-03","2026-11-03","2026-11-04","2026-11-05")),
    all(vapply(defaults,function(x) is.null(x$time),TRUE)),
    !grepl("Private|Source operation|Latest|confluence|measured|Original|volume_ml",json(defaults)),
    is.null(defaults[[1]]$group_id),is.null(defaults[[5]]$group_id),
    defaults[[1]]$amounts$harvested==4L,length(defaults[[1]]$destinations)==1L,
    defaults[[1]]$destinations[[1]]$label=="",defaults[[1]]$amounts$outputs[[1]]$quantity==3L,
    defaults[[1]]$amounts$outputs[[1]]$vessel_id==vessel,
    defaults[[1]]$amounts$outputs[[1]]$mode=="ratio",is.null(defaults[[1]]$amounts$outputs[[1]]$dose),
    defaults[[4]]$title=="First line",defaults[[4]]$notes=="First line\nSecond line",
    all(vapply(defaults[2:4],function(row) identical(row$planned_key,defaults[[1]]$destinations[[1]]$planned_key),TRUE)))
  html <- as.character(history_plan_settings(item,start))
  stopifnot(grepl(substr(root,1,8),html),grepl(substr(child,1,8),html),grepl("Include all destinations",html))
  expanded <- history_plan_rows(item,start,all_destinations=transfer$event_id,include_notes=TRUE,include_time=TRUE)
  stopifnot(expanded[[1]]$time=="22:00",expanded[[2]]$time=="09:15",is.null(expanded[[4]]$time),
    expanded[[1]]$notes=="Source operation note",expanded[[2]]$notes=="Latest",
    length(expanded[[1]]$destinations)==2L,expanded[[1]]$amounts$outputs[[1]]$vessel_id==other,
    expanded[[1]]$amounts$outputs[[1]]$dose==250,
    expanded[[2]]$planned_key==expanded[[1]]$destinations[[2]]$planned_key)
  assignments <- item$defaults
  assignments[[child]] <- ""
  bare <- history_plan_rows(item,start,assignments,include_quantities=FALSE)
  stopifnot(!grepl("amounts",json(bare)),is.null(bare[[2]]$planned_key),is.null(bare[[2]]$group_id),
    bare[[4]]$notes==expanded[[4]]$notes)
  independent <- history_plan_rows(pick(subset,observation$event_id,simple$event_id,long$event_id),start)
  stopifnot(independent[[1]]$group_id==child,independent[[1]]$title=="Single line",
    is.null(independent[[1]]$notes),nchar(independent[[2]]$title)<=120L,
    nchar(independent[[2]]$notes)>120L,is.null(independent[[3]]$amounts))
  all <- history_plan_rows(pick(root,transfer$event_id),start)
  stopifnot(length(all[[1]]$destinations)==2L,change_version(db)==before,plan_version(db)==0L)
  expired <- event("note",day,note="Void")
  reject(pick(subset,pair$event_id,expired$event_id))
  commit_void(db,preview_void(db,expired$event_id))
  reject(pick(child,expired$event_id))
  fresh <- register("New")
  g <- fresh$entity_id
  # Compare can select the active reference by ID, but it cannot bypass a branch.
  parent <- pick(root,transfer$event_id)
  direct <- pick(child,pair$event_id,observation$event_id)
  expected <- function(id) list(list(kind="feed",day=start,group_id=id),
                                list(kind="observe",day="2026-11-02",group_id=id))
  stopifnot(identical(history_plan_rows(direct,start),expected(child)))
  parent$defaults[] <- g
  direct$defaults[] <- g
  stopifnot(!history_plan_direct(parent,g),history_plan_direct(direct,g),
            identical(history_plan_rows(direct,start),expected(g)))
  freeze <- save("freeze",group_id=g,occurred_at=day,quantity=1L,vials=2L,cells_per_vial=100)
  collect <- save("harvest_supernatant",group_id=g,occurred_at=day,quantity=2L,
                  volume_ml=0.025,display_volume_unit="uL")
  enter <- history_plan_rows(pick(g,fresh$event_id,freeze$event_id,collect$event_id),start)
  rows <- stats::setNames(enter,vapply(enter,`[[`,"","kind"))
  stopifnot(rows$register_group$amounts$quantity==4L,rows$register_group$amounts$seed_live_per_unit==0,
    rows$register_group$destinations[[1]]$planned_key==rows$freeze$planned_key,is.null(rows$register_group$group_id),
    rows$freeze$amounts$quantity==1L,rows$freeze$amounts$vials==2L,rows$freeze$amounts$cells_per_vial==100,
    rows$harvest_supernatant$amounts$volume==25,rows$harvest_supernatant$amounts$volume_unit=="uL")
  path <- Sys.getenv("CULTR_BROWSER_FIXTURE")
  if (nzchar(path)) {
    save("correct",group_id=g,event_id=fresh$event_id,field="culture_start",replacement_at="2026-03-08")
    # A batch registration shares its recording day with an unrelated note.
    execute(db,"UPDATE events SET occurred_at='2026-03-12' WHERE id=?",fresh$event_id)
    save("note",group_id=g,occurred_at="2026-03-12",note="Same recording day")
    execute(db,"VACUUM INTO ?",path)
    return(invisible(NULL))
  }

  # A batch-entered registration can have an earlier effective day than its
  # audit timestamp. Date precision and start corrections carry into the copy.
  late <- save("register_group",label="Backdated",quantity=1L,cell_line_id=line,vessel_id=vessel,
               started_on="2026-03-07")
  fed <- save("feed",group_id=late$entity_id,occurred_at="2026-03-09T14:30:00Z")
  selected <- function() pick(late$entity_id,fed$event_id,late$event_id)
  dates <- history_plan_rows(selected(),start,include_time=TRUE)
  stopifnot(dates[[1]]$kind=="register_group",dates[[1]]$day==start,is.null(dates[[1]]$time),
    dates[[2]]$day=="2026-11-03",dates[[2]]$time=="10:30",
    length(plan_write(db,list(op="save",mode="new",rows=dates))$ids)==2L)
  save("correct",group_id=late$entity_id,event_id=late$event_id,field="culture_start",
       replacement_at="2026-03-07T03:30:00Z")
  corrected <- history_plan_rows(selected(),start,include_time=TRUE)
  stopifnot(corrected[[1]]$day==start,corrected[[1]]$time=="22:30",corrected[[2]]$day=="2026-11-04")
  unknown <- pick(g,fresh$event_id)
  fallback <- unknown$events[[1]]
  stopifnot(fallback$local==substr(local_time(fallback$occurred_at,zone),1,10),
    is.null(history_plan_rows(unknown,start,include_time=TRUE)[[1]]$time),
    grepl("Culture start unknown",as.character(history_plan_settings(unknown,start))))

  separated <- history_plan_rows(pick(child,split$event_id),start)
  stopifnot(separated[[1]]$kind=="split_group",separated[[1]]$amounts$quantity==1L)
  thaw <- save("thaw",cell_line_id=line,label="Thawed",vials=1L,vessel_id=other,quantity=2L,occurred_at=day)
  created <- thaw$children[[1]]$group_id
  treat <- save("treat",group_id=created,occurred_at=day,treatment="Example",ongoing=TRUE,confluence_pct=55)
  harvest <- save("harvest_cells",group_id=created,occurred_at=day,quantity=1L)
  extra <- history_plan_rows(pick(created,thaw$event_id,treat$event_id,harvest$event_id),start)
  stopifnot(identical(vapply(extra,`[[`,"","kind"),c("thaw","treat","harvest_cells")),
            extra[[1]]$destinations[[1]]$planned_key==extra[[2]]$planned_key,
            extra[[1]]$amounts$quantity==2L,extra[[1]]$amounts$vials==1L,
            extra[[1]]$amounts$vessel_id==other,
            identical(extra[[2]]$amounts,list(treatment="Example",ongoing=TRUE)),!grepl("confluence",json(extra)),
            identical(extra[[3]]$amounts,list(quantity=1L)),
            setequal(history_plan_kinds,c("register_group","note","feed","observe","treat","split_group",
              "passage","freeze","thaw","harvest_cells","harvest_supernatant","end")))

  # Save in reverse order, so draft references must resolve independently of
  # the screen order. The second destination has the selected follow-ups.
  snapshot <- query(db,"SELECT * FROM events ORDER BY rowid")
  ids <- rev(plan_write(db,list(op="save",mode="new",rows=rev(expanded)))$ids)
  saved <- lapply(ids,function(id) plan_item(db,id))
  passage <- saved[[1]]
  planned_destination <- passage$destinations[[2]]
  override <- stats::setNames(paste0("planned:",planned_destination$planned_id),child)
  linked_draft <- history_plan_rows(pick(child,pair$event_id),start,override)
  stopifnot(identical(linked_draft[[1]]$planned_id,planned_destination$planned_id))
  reject(history_plan_rows(pick(child,pair$event_id),start,stats::setNames(root,child)))
  stopifnot(identical(snapshot,query(db,"SELECT * FROM events ORDER BY rowid")),
            all(vapply(saved,function(row) row$status=="pending" && is.null(row$event_id),TRUE)),
            length(unique(vapply(passage$destinations,`[[`,"","planned_id")))==2L,
            all(vapply(passage$destinations,`[[`,"","label")==""),
            identical(vapply(saved[2:4],`[[`,"","planned_id",USE.NAMES=FALSE),
                      rep(planned_destination$planned_id,3L)))
  # Bringing quantities into a record must keep the two blank labels and
  # avoid routing both sets of amounts to the first unnamed tab.
  sent <- list()
  session <- shiny::MockShinySession$new()
  on.exit(session$close(),add=TRUE)
  session$sendInputMessage <- function(id,message) sent[[id]] <<- message$value
  apply_record_amounts(session,list(),passage,3:4,function(...) stop("Unexpected extra destination."))
  stopifnot(identical(as.integer(c(sent$dest_3_quantity,sent$dest_4_quantity)),c(1L,3L)),
            identical(c(sent$dest_3_vessel_id,sent$dest_4_vessel_id),c(other,vessel)),
            is.null(sent$dest_3_label),is.null(sent$dest_4_label))
  # Even with just one actual destination, retaining or redirecting the set
  # is an explicit decision in Preview.
  d <- call("preview_operation",operation=list(kind="passage",group_id=g,harvested=1L,
    occurred_at="2026-04-01",outputs=list(list(label="Actual",quantity=1L,vessel_id=vessel,mode="ratio"))))
  links <- plan_link_preview(db,d,passage$id)
  html <- as.character(plan_link_controls(links))
  choices <- list(plan_link=passage$id)
  stopifnot(grepl("Follow-ups for Destination 2",html),grepl("Keep planned group",html),
            is.null(plan_link_inputs(links,choices)$link$assignments))
  choices[[plan_assignment_key(passage,planned_destination)]] <- "1"
  linked <- dispatch_tool(db,"commit_operation",object(draft_id=d$draft_id,request_id=new_id(db)),
    c(ctx,list(plan_links=plan_link_inputs(links,choices))))
  for (id in ids[2:4]) {
    row <- plan_item(db,id)
    stopifnot(row$status=="pending",is.null(row$planned_id),is.null(row$event_id),
              row$group_id==linked$children[[1]]$group_id)
  }
  cat("PASS: History planning dates, assignment by ID, quantities, follow-ups and note tasks.\n")
}

test_history_plan()
