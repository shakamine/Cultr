source("src/load.R")

test_regroup <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Regroup")
  preview <- function(kind,...) dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
  commit <- function(draft) dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  save <- function(...) commit(preview(...))
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  birth <- save("register_group",label="A",quantity=4L,cell_line_id=line,vessel_id=vessel,
    started_on="2026-01-01",passage=2L)
  id <- birth$entity_id
  at <- "2026-01-02T17:00:00Z"
  row <- function(label,n=1L) list(label=label,quantity=n)
  draft <- function(label=NULL,outputs=list(),group=id) {
    op <- list(kind="split_group",group_id=group,occurred_at=at,outputs=outputs)
    op$retained_label <- label
    dispatch_tool(db,"preview_operation",list(operation=op),ctx)
  }
  void <- function(e) save("void",group_id=e$entity_id,event_id=e$event_id)
  edit <- function(e,field,...) save("correct",group_id=e$entity_id,event_id=e$event_id,field=field,...)
  group <- function(gid=id) group_snapshot(db,gid)
  start <- group()
  reject(draft())
  reject(draft("A"))
  reject(draft("B",list(row("b"))))
  reject(draft("B",list(row("C",2L),row("D",2L))))
  reject(draft(outputs=list(row("A",4L))))
  reject(preview("split_group",group_id=id,occurred_at="2025-12-31",retained_label="B",outputs=list()))

  # A standalone rename keeps scheduled work on the same ID without offering
  # to complete a Split, including through a later manual link.
  plan <- new_plan(db,"Example")
  item <- plan_insert(db,list(plan_id=plan,kind="split_group",group_id=id,day="2026-01-02"))
  d <- draft("B")
  stopifnot(is_rename_only(d),is.null(plan_link_preview(db,d)),group()$label=="A")
  reject(plan_link_preview(db,d,item))
  first <- commit(d)
  detail <- read_detail(db,first$event_id)
  stopifnot(identical(first$entity_id,id),first$retained_label=="B",!length(first$children),
    group()$label=="B",group()$episode_id==start$episode_id,group()$quantity==4L,group()$passage==2L,
    detail$changes$rename$previous=="A",detail$changes$rename$replacement=="B",
    read_history_record(db,first$event_id)$occurred_at==at,plan_item(db,item)$status=="pending",
    !plan_item(db,item)$needs_review,!length(plan_matching_events(db,plan_item(db,item))))
  reject(edit(birth,"group_label",replacement_text="X"))
  reject(edit(first,"destinations",destination_changes=list(row("New"))))
  edit(first,"note",replacement_note="Revised note")
  resize <- preview("correct",group_id=id,event_id=birth$event_id,field="quantity",replacement_quantity=5L)
  stopifnot(any(grepl("Rename",vapply(resize$changes$impact,`[[`,"","metric"))))
  commit(resize)
  stopifnot(read_detail(db,first$event_id)$changes$remaining==5L)
  second <- commit(draft(outputs=list(row("C",5L))))
  stopifnot(!length(second$children),group()$label=="C",group()$quantity==5L)
  reject(void(first))
  void(second)
  stopifnot(group()$label=="B",group_label_status(db,"C")=="available")

  # A mixed record replays quantity corrections and reverts as a unit. An
  # unrelated edit to its child must never reset a subsequent name change.
  both <- commit(draft("D",list(row("E"),row("F"))))
  child <- both$children[[1]]$group_id
  stopifnot(group()$quantity==3L,group()$label=="D",group(child)$episode_id==start$episode_id,
    length(plan_matching_events(db,plan_item(db,item)))==1L)
  reject(edit(both,"destinations",destination_changes=list(list(group_id=child,quantity=4L))))
  renamed <- commit(draft("G",group=child))
  edit(both,"destinations",destination_changes=list(list(group_id=child,quantity=2L)))
  stopifnot(group(child)$label=="G",group(child)$quantity==2L,group()$quantity==2L,
    read_detail(db,both$event_id)$changes$rename$replacement=="D")
  reject(void(both))
  void(renamed)
  void(both)
  stopifnot(group()$label=="B",group()$quantity==5L)
  void(first)
  stopifnot(group()$label=="A",group()$quantity==5L,!group_has_rename(db,id))

  # Reopening a parent must respect a successor's claim to its former name.
  passed <- save("passage",group_id=id,occurred_at=at,harvested=5L,
    outputs=list(list(label="A",quantity=1L,vessel_id=vessel,mode="ratio",dose=2)))
  successor <- passed$children[[1]]$group_id
  last <- commit(draft("Next",group=successor))
  reject(edit(birth,"quantity",replacement_quantity=6L))
  void(last)
  stopifnot(group(successor)$label=="A",group()$status=="ended")

  # Backfilled routine entries can cross a name change. Renames themselves
  # stay ordered, and Archive makes an earlier name change final.
  obs <- save("observe",group_id=successor,occurred_at="2026-01-05",confluence_pct=50)
  change <- save("split_group",group_id=successor,occurred_at="2026-01-04",retained_label="New",outputs=list())
  edit(obs,"occurred_at",replacement_at="2026-01-03")
  reject(save("split_group",group_id=successor,occurred_at="2026-01-03",retained_label="Earlier",outputs=list()))
  save("end",group_id=successor,occurred_at="2026-01-06",quantity=1L)
  commit_archive(db,archive_candidates(db),successor)
  reject(void(change))

  # Moving a reading past two same-day renames must not reverse them.
  gid <- save("register_group",label="X",quantity=1L,cell_line_id=line,vessel_id=vessel,
    started_on="2026-01-01")$entity_id
  reading <- save("observe",group_id=gid,occurred_at="2026-01-07T14:00:00Z",confluence_pct=30)
  day <- local_day("2026-01-07T14:00:00Z",display_zone())
  untimed <- save("split_group",group_id=gid,occurred_at=day,retained_label="Y",outputs=list())
  timed <- save("split_group",group_id=gid,occurred_at="2026-01-07T15:00:00Z",retained_label="Z",outputs=list())
  edit(reading,"occurred_at",replacement_at="2026-01-07T16:00:00Z")
  rows <- group_history(db,gid)$events
  ordered <- vapply(rows,`[[`,"","id")
  stopifnot(match(untimed$event_id,ordered)<match(timed$event_id,ordered),
    match(timed$event_id,ordered)<match(reading$event_id,ordered),
    rows[[match(untimed$event_id,ordered)]]$occurred_at==day,group(gid)$label=="Z")
}

test_regroup()
cat("PASS: Regroup identity, validation, plan links, corrections and Void.\n")
