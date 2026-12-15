source("src/load.R")
source("src/ui.R")

test_thaw_dates <- function() {
  Sys.setenv(CULTR_TZ="America/New_York")
  path <- tempfile(fileext=".sqlite")
  db <- open_database(path)
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Thaw date test")
  save <- function(kind,...) {
    d <- dispatch_tool(db,"preview_operation",object(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",object(draft_id=d$draft_id,request_id=new_id(db)),ctx)
  }
  move <- function(thaw,at,commit=FALSE) {
    g <- group_snapshot(db,thaw$entity_id)
    f <- list(kind="correct",group=g,target=edit_target(db,thaw$event_id,g),
              event_id=thaw$event_id,version=change_version(db))
    values <- list(birth=list(occurred_at=at),editor="Editor")
    if (commit) commit_edit(db,f,values,ctx) else review_edit(db,f,values)
  }
  reject <- function(expr,reason) {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),grepl(reason,err$message,fixed=TRUE))
  }
  sort_at <- function(record) query(db,"SELECT sort_at FROM ordered_events WHERE id=?",record$event_id)$sort_at
  start <- function(id) {
    g <- group_snapshot(db,id)
    g$started_at %||% g$started_on
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  source <- save("register_group",label="Source",cell_line_id=line,vessel_id=vessel,quantity=3L,
                 passage=3L,started_on="2026-10-30")$entity_id
  output <- function(label) list(label=label,vessel_id=vessel,quantity=1L,mode="ratio")
  lot <- save("passage",group_id=source,occurred_at="2026-10-30T15:00Z",harvested=1L,
              outputs=list(output("Other")),freeze=list(label="Lot",vials=4L))
  draw <- function(name,at) save("thaw",stock_id=lot$stock_id,label=name,vessel_id=vessel,
                                 quantity=3L,vials=1L,occurred_at=at)
  first <- draw("First","2026-10-31")
  second <- draw("Second","2026-11-01T01:30-04:00")
  last <- draw("Last","2026-11-01T01:30-05:00")
  reject(move(first,"2026-10-30T14:59Z"),"before the Freeze & Passage")
  reject(move(last,"2026-11-01T01:29-04:00"),'previous Thaw from this stock for "Second"')
  reject(move(second,"2026-11-01T01:31-05:00",TRUE),'next Thaw from this stock for "Last"')
  stopifnot(start(second$entity_id)=="2026-11-01T05:30:00Z",!length(record_changes(db,second$event_id)))
  move(second,"2026-11-01T01:15-05:00",TRUE)
  move(last,"2026-11-01",TRUE)
  stopifnot(start(last$entity_id)=="2026-11-01",sort_at(last)==sort_at(second))
  save("note",group_id=last$entity_id,occurred_at="2026-11-01T06:25Z",note="Later record")
  reject(move(second,"2026-11-01T06:26Z",TRUE),'after Note for "Last"')
  stopifnot(sort_at(last)=="2026-11-01T06:15:00Z")

  day <- "2026-11-02"
  split <- save("split_group",group_id=last$entity_id,occurred_at=day,
                outputs=list(list(label="Split child",quantity=1L)))
  child <- split$children[[1]]$group_id
  values <- move(last,"2026-11-01T06:17Z")
  stopifnot(values$required,values$impact[[1]]$group_id==child,values$impact[[1]]$metric=="Culture start",
            start(child)=="2026-11-01",sort_at(last)==sort_at(second))
  move(last,"2026-11-01T06:17Z",TRUE)
  stopifnot(start(child)=="2026-11-01T06:17:00Z",start(last$entity_id)==start(child),
            !nrow(query(db,"SELECT * FROM event_day_order WHERE event_id=?",last$event_id)),
            read_detail(db,last$event_id)$operation$occurred_at==start(child),
            query(db,"SELECT remaining_vials FROM frozen_stocks WHERE id=?",lot$stock_id)$remaining_vials==1L,
            length(record_changes(db,last$event_id))==2L)

  external <- save("thaw",label="External",cell_line_id=line,vessel_id=vessel,vials=1L,
                   passage=3L,quantity=2L,occurred_at=day)
  pool <- save("passage",group_id=source,occurred_at=day,harvested=1L,
               additional_pooled_sources=list(list(group_id=external$entity_id,harvested=1L)),
               outputs=list(output("Pooled")))
  pooled <- pool$children[[1]]$group_id
  save("observe",group_id=pooled,occurred_at="2026-11-02T10:00Z",confluence_pct=20)
  reject(move(external,"2026-11-03"),'after Passage for "Source"')
  reject(move(external,"2026-11-02T10:01Z",TRUE),'after Observation for "Pooled"')
  move(external,"2026-11-02T09:59Z",TRUE)
  stopifnot(sort_at(pool)==sort_at(external),start(pooled)==day)
  move(external,"2026-11-01",TRUE)
  stopifnot(sort_at(pool)==day_bounds(day)[1])

  DBI::dbDisconnect(db)
  db <- open_database(path)
  lookup <- function(rows) Filter(function(x) x$id==child,rows)[[1]]
  stopifnot(lookup(lineage_data(db,child)$groups)$started_at==start(child),
            lookup(compare_data(db,child,display_zone())$groups)$start_label=="2026-11-01 01:17",
            start(external$entity_id)=="2026-11-01",!nrow(query(db,"PRAGMA foreign_key_check")))
  cat("PASS: Thaw date edits, stock order, shared episodes, pooled transfers, rollback and restart.\n")
}
test_thaw_dates()
