source("src/load.R")
source("src/ui.R")

test_ai_records <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  zone <- "UTC"
  save <- function(kind,...) {
    d <- draft_operation(db,list(kind=kind,...))
    commit_operation(db,d$draft_id,new_id(db),list(channel="shiny",client="Form test"))
  }
  line <- save("register_cell_line",name="Demo")$entity_id
  vessel <- save("register_vessel",name="Demo dish",unit="dish")$entity_id
  register <- function(label,n) save("register_group",label=label,cell_line_id=line,passage=2L,
    vessel_id=vessel,quantity=n,started_on="2026-01-01")$entity_id
  h <- register("H11",1L)
  row <- list_cultures(db,list(group_id=h))$cultures
  day <- "2026-12-21"
  item <- function(kind,offset) list(kind=kind,group_id=h,
    day=if (!is.null(offset)) as.character(as.Date(day)+offset))
  ids <- plan_write(db,list(op="save",mode="new",rows=list(item("observe",0),item("feed",0),
    item("observe",-1),item("observe",1),item("feed",NULL),item("observe",2),item("observe",-2))),zone)$ids
  fails <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  request <- function(operation,...) ai_record_proposal(db,list(operation=operation,intent="open",...),zone)
  fails(request("note"))
  fails(request("note",group_label="H1"))
  stopifnot(request("note",group_label="h11")$auto)
  checked <- function(...) validate_fields(list(operation="note",intent="open",draft=list(...)),ai_form_tool$inputSchema)
  fails(checked(save=TRUE))
  fails(checked(performed_clock="25:00"))
  fails(checked(confluence_pct=101))
  fails(request("note",group_id=h,draft=list(medium="x")))
  fails(request("edit",group_id=h,record_kind="passage",draft=list(note="x")))
  fails(request("passage",group_id=h,draft=list(outputs=list(list(label="A"),list(label="a")))))
  # Check all rows before allocating tabs. A manually changed tab can differ from the source.
  passage <- function(...) {
    rows <- ai_passage_rows(list(...),row[[1]],reference_vessels(db),2L,
      list(list(label="X01",suspension=TRUE,locked_vessel=vessel)))
    ai_passage_values(list(),rows,function(...) stop("Unexpected tab"))
  }
  density <- list(label="X01",mode="live_cells_ml",dose=100)
  stopifnot(passage(density)$dest_2_density==100)
  fails(passage(list(label="X02"),list(label="X03",mode="live_cells_ml")))
  fails(passage(list(label="X01",mode="live_cells_cm2")))
  proposal <- ai_record_proposal(db,c(checked(note="Private draft"),list(group_id=h,follow_up="Anything else?")),zone)
  stopifnot(proposal$fill,!proposal$auto,proposal$question,!grepl("Private draft",json(proposal)))
  registration <- request("edit",group_id=h,record_kind="register_group")
  stopifnot(grepl("1 × Demo dish",registration$choices[[1]]$label,fixed=TRUE))
  p <- request("feed",group_id=h,day=day)
  near <- Filter(function(i) i$near,p$plans)
  stopifnot(!p$auto,length(p$plans)==7L,setequal(ai_values(near,"id"),unlist(ids[1:4])),
            all(vapply(near[1:2],function(i) i$due,TRUE)))
  links_for <- function(use) ai_record_links(db,p$plans,as.list(ids[use]),row[[1]])
  fails(links_for(c(1,3)))
  fails(ai_record_links(db,p$plans,list(new_id(db)),row[[1]]))
  fails(ai_record_links(db,p$plans,as.list(ids[1]),list(id=new_id(db),status="active")))
  for (use in list(integer(),1,2,1:2)) {
    links <- links_for(use)
    f <- quick_session(db,row,links=links)
    values <- list(observe_link=links$observe$id,feed_link=links$feed$id)
    both <- quick_links(f,row[[1]],values,list(kind="feed",confluence_pct=40))
    feed <- quick_links(f,row[[1]],values,list(kind="feed"))
    stopifnot(identical(both$link$id,links$feed$id),identical(both$observation$id,links$observe$id),
              is.null(feed$observation),identical(feed$link$id,links$feed$id))
  }
  plan_change(db,ids[[1]],1L,list(status="canceled"),"Canceled")
  fails(links_for(1))
  stopifnot(length(request("observe",group_id=h,day=day)$plans)==6L)
  # Change a candidate between the reply and the click. Only the replacement
  # token and a new user choice may proceed.
  server <- function(input,output,session) {
    mount_ai_records(input,session,db,zone,NULL,function(...) opened <<- TRUE,NULL)
  }
  opened <- FALSE
  testServer(server,{
    messages <- list()
    session$sendCustomMessage <- function(type,message) messages[[type]] <<- message
    original <- session$userData$prepare_form(list(operation="feed",group_id=h,intent="open",day=day))
    pick <- list(token=original$token,key=h,links=as.list(ids[2]))
    plan_change(db,ids[[2]],1L,list(status="canceled"),"Canceled")
    session$setInputs(ask_record=pick)
    fresh <- messages[["ask-record-refresh"]]
    stopifnot(!opened,scalar_text(fresh$token),fresh$token!=pick$token,
              !ids[[2]] %in% ai_values(fresh$plans,"id"))
    pick$links <- list()
    session$setInputs(ask_record=pick)
    stopifnot(!opened,scalar_text(messages[["ask-record-error"]]))
    pick$token <- fresh$token
    session$setInputs(ask_record=pick)
    stopifnot(opened)
  })
  # Stocks that run out and groups that end are no longer recording targets.
  save("freeze",group_id=h,occurred_at=day,quantity=1L,vials=1L)
  fails(request("note",group_id=h))
  stock <- request("thaw",source="stock")$choices[[1]]$stock
  stopifnot(scalar_text(stock),length(request("thaw")$choices)==2L,
            identical(request("thaw",source="choose")$choices,request("thaw")$choices))
  fails(request("thaw",source="current_group",group_id=new_id(db)))
  from_h <- request("thaw",source="current_group",group_id=h)
  stopifnot(from_h$auto,identical(from_h$choices[[1]]$stock,stock))
  thawed <- save("thaw",stock_id=stock,occurred_at="2026-12-22",label="H12",vessel_id=vessel,quantity=1L,vials=1L)
  fails(request("thaw",source="stock"))
  stopifnot(is.null(request("thaw",source="external")$choices[[1]]$stock))
  # The model reply can arrive outside the session. Both passes must use
  # the original freeze date, including when the last vial was already used.
  testServer(function(input,output,session) {
    session$userData$stock_names <- reactive(stock_names(db,zone))
    mount_ai_records(input,session,db,zone,NULL,NULL,function(row,target,...) session$userData$edited <- target$id)
  },{
    args <- list(operation="edit",group_label="H12",record_kind="thaw",intent="open")
    proposal <- withReactiveDomain(NULL,session$userData$prepare_form(args))
    choice <- proposal$choices[[1]]
    stopifnot(grepl(paste("Unlabeled",day),choice$label,fixed=TRUE))
    session$setInputs(ask_record=list(token=proposal$token,key=choice$key))
    stopifnot(identical(session$userData$edited,thawed$event_id))
  })

  # A combined record matches both operations. A later split inherits only
  # the rename, which must never lead to editing the sibling's transfer.
  parent <- register("Original",4L)
  donor <- register("Donor",2L)
  solo <- save("freeze",group_id=donor,occurred_at="2026-01-02",quantity=1L,vials=1L,label="Solo")
  save("freeze",group_id=parent,occurred_at="2026-01-02",quantity=1L,vials=1L,label="Earlier")
  transfer <- save("passage",group_id=parent,occurred_at="2026-01-03",harvested=1L,
    additional_pooled_sources=list(list(group_id=donor,harvested=1L)),
    retained_label="Remaining",outputs=list(list(label="Sibling",quantity=1L,vessel_id=vessel,mode="ratio",dose=3)),
    freeze=list(label="Later",vials=1L))
  side <- save("split_group",group_id=parent,occurred_at="2026-01-04",
    outputs=list(list(label="Side",quantity=1L)))$children[[1]]$group_id
  for (kind in c("passage","freeze")) {
    latest <- request("edit",group_id=parent,record_kind=kind,latest=TRUE)$choices[[1]]
    stopifnot(latest$event==transfer$event_id,grepl("Freeze & Passage",latest$label,fixed=TRUE))
  }
  fails(request("edit",group_id=side,event_id=transfer$event_id))
  fails(request("edit",group_id=side,record_kind="passage",latest=TRUE))
  stopifnot(!transfer$event_id %in% ai_values(request("edit",group_id=side)$choices,"event"))
  # An exact match on any contributor must show both solo and pooled stock.
  by_id <- request("thaw",group_id=donor)
  by_label <- request("thaw",group_label="donor")
  stopifnot(!by_id$auto,identical(by_id$choices,by_label$choices),
    setequal(ai_values(by_id$choices,"stock"),c(solo$stock_id,transfer$stock_id)),
    any(grepl("Remaining + Donor",ai_values(by_id$choices,"label"),fixed=TRUE)))
  fails(request("thaw",group_id=parent,group_label="Donor"))
  plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="thaw",day=day,destinations=list(list(planned_label="Future"))))),zone)
  thaw <- request("thaw",day=day)
  stopifnot(length(thaw$choices)>2L,length(thaw$plans)==1L,
            all(vapply(thaw$choices,function(x) is.null(x$plans),TRUE)),
            identical(ai_record_links(db,thaw$plans,list(thaw$plans[[1]]$id),NULL)$thaw$id,thaw$plans[[1]]$id))
}
test_ai_records()
cat("PASS: verified form targets, three lab days, stale plans and independent links.\n")
