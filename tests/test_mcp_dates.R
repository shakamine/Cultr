source("src/load.R")

test_mcp_dates <- function() {
  Sys.setenv(CULTR_TZ="America/New_York")
  db <- open_database(tempfile(fileext=".sqlite"))
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="MCP date test")
  api <- function(tool,...) dispatch_tool(db,tool,object(...),ctx)
  draft <- function(kind,...) api("preview_operation",operation=list(kind=kind,...))
  commit <- function(d,key=new_id(db)) api("commit_operation",draft_id=d$draft_id,request_id=key)
  save <- function(...) commit(draft(...))
  correct <- function(record,field,...) draft("correct",group_id=record$entity_id,
    event_id=record$event_id,field=field,...)
  reject <- function(expr,reason=NULL,code="VALIDATION_ERROR") {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),identical(err$code,code))
    if (!is.null(reason)) stopifnot(grepl(reason,err$message,fixed=TRUE))
  }
  group <- function(id) group_snapshot(db,id)
  event <- function(record) {
    history <- api("get_culture_history",group_id=record$entity_id)$events
    Filter(function(e) e$id==record$event_id,history)[[1]]
  }
  sort_at <- function(record) query(db,"SELECT sort_at FROM ordered_events WHERE id=?",record$event_id)$sort_at
  split <- function(id,label,day) save("split_group",group_id=id,occurred_at=day,
    outputs=list(list(label=label,quantity=2L)))

  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  original <- "2026-10-31"
  day <- "2026-11-01"
  registration <- save("register_group",label="Source",cell_line_id=line,vessel_id=vessel,
                       quantity=5L,passage=1L,started_on=original)
  owner <- registration$entity_id
  logged <- event(registration)$occurred_at
  fork <- split(owner,"Subset",day)
  child <- fork$children[[1]]$group_id
  transfer <- save("passage",group_id=child,occurred_at=day,harvested=1L,
    outputs=list(list(label="Next",vessel_id=vessel,quantity=1L,mode="ratio")))
  leaf <- transfer$children[[1]]$group_id
  start <- function(at) correct(registration,"culture_start",replacement_at=at)
  reject(correct(registration,"occurred_at",replacement_at=day))
  reject(correct(registration,"culture_start",replacement_at=day,clear_value=TRUE))
  reject(start("2026-11-31"))

  # A later entry on the next passage changes the limit without touching the owner.
  offset <- "2026-11-01T01:15:42-05:00"
  utc <- "2026-11-01T06:15:00Z"
  stale <- start(offset)
  save("observe",group_id=leaf,occurred_at="2026-11-01T06:30Z",confluence_pct=15)
  reject(commit(stale),code="CONFLICT")
  reject(start("2026-11-01T06:31Z"),'after Observation for "Next"')
  before <- group(child)
  d <- start(offset)
  impact <- d$changes$impact
  stopifnot(identical(d$changes$previous,original),identical(d$changes$replacement,utc),
            length(impact)==1L,identical(impact[[1]]$group_id,child),identical(impact[[1]]$metric,"Culture start"),
            identical(group(child),before),identical(before$started_on,original),sort_at(transfer)==day_bounds(day)[1])
  commit(d)
  stopifnot(identical(group(owner)$started_at,utc),identical(group(child)$started_at,utc),
            group(child)$revision==before$revision+1L,identical(group(leaf)$started_on,day),
            sort_at(fork)==utc,sort_at(transfer)==utc,event(registration)$occurred_at==logged)
  reject(start(utc))
  commit(start(original))
  stopifnot(identical(group(child)$started_on,original),is.null(group(owner)$started_at),
            sort_at(transfer)==day_bounds(day)[1])
  clear <- correct(registration,"culture_start",clear_value=TRUE)
  stopifnot(identical(clear$changes$previous,original),is.null(clear$changes$replacement))
  commit(clear)
  stopifnot(group(child)$start_precision=="unknown",is.null(group(owner)$started_on))
  reject(correct(registration,"culture_start",clear_value=TRUE))
  commit(start(original))

  # A second draw makes an earlier Thaw preview stale and limits both neighbors.
  frozen <- save("freeze",group_id=owner,quantity=1L,vials=3L,occurred_at="2026-11-02T14:00Z")
  stock <- function() query(db,"SELECT revision,remaining_vials FROM frozen_stocks WHERE id=?",frozen$stock_id)
  draw <- function(label,at) save("thaw",stock_id=frozen$stock_id,label=label,vessel_id=vessel,
                                  quantity=3L,vials=1L,occurred_at=at)
  move <- function(record,at) correct(record,"occurred_at",replacement_at=at)
  first <- draw("First","2026-11-03")
  later <- "2026-11-04T12:00:00Z"
  stale <- move(first,later)
  second <- draw("Second","2026-11-04T13:00Z")
  reject(commit(stale),code="CONFLICT")
  reject(correct(first,"occurred_at",clear_value=TRUE))
  reject(correct(first,"culture_start",replacement_at=later))
  reject(move(first,"2026-11-02T13:59Z"),"before the Freeze")
  reject(move(first,"2026-11-04T13:01Z"),"next Thaw")
  reject(move(second,"2026-11-02"),"previous Thaw")
  shared <- split(first$entity_id,"Thaw subset","2026-11-05")$children[[1]]$group_id
  prior <- stock()
  d <- move(first,"2026-11-04T07:00-05:00")
  stopifnot(identical(d$changes$previous,"2026-11-03"),identical(d$changes$replacement,later),
            identical(d$changes$impact[[1]]$group_id,shared),identical(stock(),prior))

  # Fail the receipt write after applying the date, then retry the same request.
  key <- "move-thaw"
  result <- function() api("get_operation_result",request_id=key)
  execute(db,"CREATE TEMP TRIGGER fail_receipt BEFORE INSERT ON operation_results
              BEGIN SELECT RAISE(ABORT,'test failure'); END")
  failure <- tryCatch(commit(d,key),error=identity)
  stopifnot(inherits(failure,"error"),grepl("test failure",conditionMessage(failure),fixed=TRUE))
  execute(db,"DROP TRIGGER fail_receipt")
  stopifnot(result()$status=="unknown",identical(stock(),prior),identical(group(shared)$started_on,"2026-11-03"),
            event(first)$occurred_at=="2026-11-03",!length(record_changes(db,first$event_id)))
  receipt <- commit(d,key)
  stopifnot(identical(commit(d,key),receipt))
  saved <- result()
  audit <- event(receipt)
  thaw <- event(first)
  stopifnot(saved$status=="committed",identical(saved$result$event_id,receipt$event_id),
            audit$kind=="correct",audit$channel=="mcp",identical(audit$details$changes$target_event_id,first$event_id),
            length(record_changes(db,first$event_id))==1L,identical(group(shared)$started_at,later),
            thaw$occurred_at==later,identical(thaw$details$operation$occurred_at,later),
            stock()$remaining_vials==1L,stock()$revision==prior$revision+1L)
  commit(move(first,"2026-11-02"))
  stopifnot(identical(group(shared)$started_on,"2026-11-02"),sort_at(first)==sort_at(frozen))

  external <- save("thaw",label="External",cell_line_id=line,vessel_id=vessel,
                   quantity=1L,vials=1L,occurred_at=day)
  commit(move(external,original))
  stopifnot(identical(group(external$entity_id)$started_on,original),!nrow(query(db,"PRAGMA foreign_key_check")))
  cat("PASS: MCP registration and Thaw dates, Split impact, descendant and stock bounds, rollback and replay.\n")
}
test_mcp_dates()
