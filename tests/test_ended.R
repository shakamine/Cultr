source("src/load.R")

test_ended <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Ended cultures test")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  edit <- function(record,field,...) save("correct",group_id=record$entity_id,event_id=record$event_id,
    field=field,reason="Checked the original entry",...)
  line <- save("register_cell_line",name="Example")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  register <- function(label,n) save("register_group",label=label,quantity=n,vessel_id=dish,
    cell_line_id=line,started_on="2026-01-01",passage=2L)$entity_id
  output <- function(label) list(label=label,vessel_id=dish,quantity=1L,mode="ratio",dose=10)
  child <- function(event,i=1L) event$children[[i]]$group_id
  outcome <- function(id) ended_outcomes(db,id)[[id]]

  # Only the last transfer belongs on the card, even on the same day.
  root <- register("Root",3L)
  earlier <- save("passage",group_id=root,occurred_at="2026-01-02",harvested=1L,outputs=list(output("Earlier")))
  stopifnot(!length(ended_outcomes(db,character())),!length(ended_outcomes(db,root)))
  split <- save("split_group",group_id=root,occurred_at="2026-01-02",
    outputs=list(list(label="Left",quantity=1L),list(label="Right",quantity=1L)))
  left <- child(split)
  right <- child(split,2L)
  stopifnot(identical(outcome(root),list(event_id=split$event_id,kind="split_group",occurred_at="2026-01-02",
    reason=NULL,children=list(list(id=left,label="Left"),list(id=right,label="Right")),
    stock_id=NULL,stock_label=NULL,sample_label=NULL)))

  # Both sources end at one Freeze & Passage. The later Thaw is a separate event.
  pool <- save("passage",group_id=left,occurred_at="2026-01-03",harvested=1L,
    additional_pooled_sources=list(list(group_id=right,harvested=1L)),note="Transfer note",
    outputs=list(output("Right"),output("Other")),freeze=list(label="Joint",vials=1L))
  kept <- child(pool)
  other <- child(pool,2L)
  thaw <- save("thaw",stock_id=pool$stock_id,occurred_at="2026-01-04",vials=1L,
    label="Thawed",vessel_id=dish,quantity=1L)$entity_id
  rows <- ended_outcomes(db,c(right,left,thaw,child(earlier)))
  stopifnot(identical(names(rows),c(right,left)),identical(rows[[right]],rows[[left]]),
    identical(rows[[right]],list(event_id=pool$event_id,kind="passage",occurred_at="2026-01-03",reason=NULL,
      children=list(list(id=kept,label="Right"),list(id=other,label="Other")),
      stock_id=pool$stock_id,stock_label="Joint",sample_label=NULL)))

  frozen <- save("freeze",group_id=kept,occurred_at="2026-01-05",quantity=1L,vials=2L)
  sample <- save("harvest_cells",group_id=other,occurred_at="2026-01-05",quantity=1L,label="Old")
  edit(frozen,"stock_label",replacement_text="Lot")
  edit(sample,"sample_label",replacement_text="Sample")
  stopifnot(outcome(kept)$kind=="freeze",outcome(kept)$stock_id==frozen$stock_id,
    outcome(kept)$stock_label=="Lot",outcome(other)$kind=="harvest_cells",outcome(other)$sample_label=="Sample")

  # Archive both generations with the same label, then reuse it on a new group.
  commit_archive(db,archive_candidates(db),c(right,kept))
  fresh <- register("Right",1L)
  archived <- outcome(left)$children[[1]]
  stopifnot(archived$id==kept,archived$label==group_snapshot(db,kept)$label,archived$label!="Right",
    outcome(right)$event_id==pool$event_id,is.null(outcome(fresh)))
  pass <- save("passage",group_id=fresh,occurred_at="2026-01-06",harvested=1L,outputs=list(output("Right")))
  stopifnot(outcome(fresh)$children[[1]]$id==child(pass),is.null(outcome(fresh)$stock_id))

  # Only the effective End note describes the reason. Simulate a later standalone
  # note in the ledger since the form accepts notes only on active groups.
  at <- "2026-01-07T03:30:00Z"
  closed <- save("end",group_id=thaw,occurred_at=at,quantity=1L,note="Initial")
  edit(closed,"note",replacement_note="Study complete")
  execute(db,"INSERT INTO events VALUES (?,?,'note','2026-01-08',?,'test','shiny','Fixture',NULL,1,1,'Later',NULL)",
          new_id(db),thaw,utc_now())
  stopifnot(identical(outcome(thaw),list(event_id=closed$event_id,kind="end",occurred_at=at,
    reason="Study complete",children=list(),stock_id=NULL,stock_label=NULL,sample_label=NULL)))
  edit(closed,"note",clear_value=TRUE)
  stopifnot(is.null(outcome(thaw)$reason))

  # In New York the timed End belongs to Jan 6, before a date-only End on
  # Jan 7. The later note and corrections must not change the order.
  next_day <- as.character(as.Date(local_day(at))+1L)
  save("end",group_id=child(pass),occurred_at=next_day,quantity=1L)
  ended_ids <- function(sort,...,archived=FALSE) {
    page <- list_cultures(db,list(status="ended",sort=sort,...),show_archived=archived,prior_ids=character())
    vapply(page$cultures,`[[`,"","id")
  }
  newest <- c(child(pass),thaw,fresh,other,left,root)
  stopifnot(identical(ended_ids("end_date_desc"),newest),
            identical(ended_ids("end_date_asc"),rev(newest)),
            identical(ended_ids("end_date_desc",limit=2L,offset=2L),c(fresh,other)),
            identical(ended_ids("end_date_desc",search="Right",archived=TRUE,limit=2L,offset=1L),c(fresh,kept)))
  cat("PASS: final operations, pooled destinations, corrected labels and reasons, archived and reused names.\n")
}

test_ended()
