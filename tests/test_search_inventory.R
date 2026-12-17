source("src/load.R")

test_search_inventory <- function() {
  zone <- Sys.getenv("CULTR_TZ",unset=NA)
  on.exit(if (is.na(zone)) Sys.unsetenv("CULTR_TZ") else Sys.setenv(CULTR_TZ=zone))
  Sys.setenv(CULTR_TZ="America/New_York")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db),add=TRUE)
  api <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="shiny",client="Inventory search"))
  save <- function(kind,...) {
    draft <- api("preview_operation",operation=list(kind=kind,...))
    api("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  rows <- function(domain,group_id=NULL) search_inventory_rows(db,list(domain=domain,group_id=group_id))
  domains <- c("plans","stocks","samples","cell_lines","vessels")
  for (domain in domains) stopifnot(nrow(rows(domain))==0L)

  line <- save("register_cell_line",name="Fixture",clone="Blue",note="Reference note")$entity_id
  dish <- save("register_vessel",name="Small",unit="dish",area_cm2=10,area_source="Test")$entity_id
  save("register_cell_line",name="Fixture",clone="Red")
  save("register_vessel",name="Other",unit="plate")
  register <- function(label) save("register_group",label=label,quantity=3L,passage=2L,
    cell_line_id=line,vessel_id=dish,started_on="2026-03-01")$entity_id
  first <- register("A")
  plan <- function(...) plan_write(db,list(...))
  proposed <- list(planned_label="B",planned_key="draft:future")
  ids <- unlist(plan(op="save",mode="new",name="Schedule",rows=list(
    list(kind="freeze",group_id=first,day="2026-03-07",time="09:15",amounts=list(vials=2L)),
    list(kind="passage",group_id=first,destinations=list(proposed,object())),
    c(list(kind="feed",notes="Plan only"),proposed),
    list(kind="task",title="Check supplies"),
    list(kind="observe")))$ids)
  plan(op="task",id=ids[4],revision=1L,checked=TRUE)
  plan(op="cancel",id=ids[5],revision=1L)
  second <- register("B") # Reusing a proposal's label does not assign the plan.

  sample <- save("harvest_supernatant",group_id=first,quantity=1L,volume_ml=1,
    occurred_at="2026-03-08T04:59Z",note="Original")
  save("correct",group_id=first,event_id=sample$event_id,field="note",replacement_note="Revised")
  save("correct",group_id=first,event_id=sample$event_id,field="sample_label",replacement_text="Sample")
  frozen <- save("freeze",group_id=first,quantity=1L,vials=1L,label="Stored",occurred_at="2026-03-09T03:59Z",
                 wells_per_vial=1L,confluence_pct=52)
  save("correct",group_id=first,event_id=frozen$event_id,field="note",replacement_note="Stock note")
  plan(op="link",id=ids[1],revision=1L,event_id=frozen$event_id)
  save("thaw",stock_id=frozen$stock_id,quantity=1L,vials=1L,label="From stock",vessel_id=dish,
    occurred_at="2026-03-09")
  pooled <- save("passage",group_id=first,harvested=1L,occurred_at="2026-03-10",
    additional_pooled_sources=list(list(group_id=second,harvested=1L)),
    freeze=list(vials=2L,freezing_medium="Test medium",wells_per_vial=2L,confluence_pct=64),
    outputs=list(list(label="From pool",vessel_id=dish,quantity=1L,mode="ratio",dose=10)))
  removed <- save("harvest_cells",group_id=second,quantity=1L,label="Former sample",occurred_at="2026-03-11")
  commit_void(db,preview_void(db,removed$event_id))
  split <- save("split_group",group_id=second,occurred_at="2026-03-11",
                outputs=list(list(label="Former branch",quantity=1L)))
  commit_void(db,preview_void(db,split$event_id))
  external <- save("thaw",cell_line_id=line,vials=1L,quantity=1L,label="External",vessel_id=dish,
    external_source="Unique lot 47",occurred_at="2026-03-11")

  # After a void the stock is gone, so both forms of Freeze rely on the saved record.
  voided_freeze <- save("freeze",group_id=second,quantity=1L,vials=1L,occurred_at="2026-03-12",
    wells_per_vial=1L,confluence_pct=0)
  commit_void(db,preview_void(db,voided_freeze$event_id))
  voided_passage <- save("passage",group_id=second,harvested=1L,occurred_at="2026-03-12",
    freeze=list(vials=1L,wells_per_vial=2L,confluence_pct=72),
    outputs=list(list(label="Removed",vessel_id=dish,quantity=1L,mode="ratio")))
  commit_void(db,preview_void(db,voided_passage$event_id))

  execute(db,"PRAGMA query_only=ON")
  find <- function(...) dispatch_read_tool(db,"search_records",object(...))$records
  freezes <- find(domain="events",kind="freeze",fields=list("id","confluence_pct"))
  thaws <- find(domain="events",kind="thaw",fields=list("confluence_pct"))
  voided <- find(domain="voids",ids=list(voided_freeze$event_id,voided_passage$event_id),
                 fields=list("kind","confluence_pct"))
  stopifnot(identical(vapply(freezes,`[[`,"","id"),c(pooled$event_id,frozen$event_id)),
    identical(vapply(freezes,`[[`,0,"confluence_pct"),c(64,52)),
    length(thaws)==2L,all(vapply(thaws,function(x) is.null(x$confluence_pct),TRUE)),
    identical(vapply(voided,`[[`,"","kind"),c("passage","freeze")),
    identical(vapply(voided,`[[`,0,"confluence_pct"),c(72,0)),
    find(domain="events",search="unique lot")[[1]]$id==external$event_id,
    find(domain="voids",search="former sample")[[1]]$id==removed$event_id,
    find(domain="voids",search="former branch")[[1]]$id==split$event_id,
    !length(find(domain="events",search="former")),
    find(domain="plans",ids=list(ids[1]),fields=list("amounts"))[[1]]$amounts$vials==2L)
  for (domain in domains) {
    data <- rows(domain)
    stopifnot(identical(data,rows(domain)),!anyDuplicated(data$id),!any(grepl("json",names(data))),
      !any(vapply(data,is.list,TRUE)))
  }
  plans <- rows("plans")
  p <- plans[match(ids,plans$id),]
  stopifnot(identical(p$status,c("completed","pending","pending","completed","canceled")),
    p$event_id[1]==frozen$event_id,p$day[1]=="2026-03-07",p$time[1]=="09:15",
    p$performed_at[1]=="2026-03-09T03:59:00Z",p$destinations[2]=="B, Destination 2",
    p$label[3]=="B",p$title[3]=="Medium change",!is.na(p$planned_id[3]),p$note[3]=="Plan only",is.na(p$group_id[3]),
    p$label[4]=="Check supplies",p$label[5]=="Observation",all(is.na(p$event_id[-1])),
    setequal(rows("plans",first)$id,ids[1:2]),!nrow(rows("plans",second)))
  stocks <- rows("stocks")
  stopifnot(identical(stocks$id,c(pooled$stock_id,frozen$stock_id)),
    identical(stocks$status,c("available","exhausted")),identical(stocks$day,c("2026-03-10","2026-03-08")),
    stocks$source_labels[1]=="A + B",stocks$freezing_medium[1]=="Test medium",
    identical(rows("stocks",second)$id,pooled$stock_id),stocks$remaining_vials[2]==0L,stocks$note[2]=="Stock note")
  samples <- rows("samples")
  stopifnot(identical(samples$id,sample$sample_id),samples$day=="2026-03-07",samples$volume_ml==1,
    samples$label=="Sample",samples$note=="Revised",!nrow(rows("samples",second)))
  lines <- rows("cell_lines",first)
  vessels <- rows("vessels",first)
  stopifnot(identical(lines$id,line),lines$clone=="Blue",lines$note=="Reference note",
    identical(vessels$id,dish),vessels$area_cm2==10,vessels$area_source=="Test")
  cat("PASS: read-only plans, pooled and exhausted stocks, corrected samples and reference data.\n")
}
test_search_inventory()
