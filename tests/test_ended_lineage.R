source("src/load.R")

test_ended_lineage <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Ended lineage test")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  dish <- save("register_vessel",name="Dish",unit="dish")$entity_id
  register <- function(label,n) save("register_group",label=label,cell_line_id=line,vessel_id=dish,
    quantity=n,started_on="2026-01-01",passage=2L)$entity_id
  output <- function(label) list(label=label,vessel_id=dish,quantity=1L,mode="ratio",dose=10)
  thaw <- function(stock,label,at) save("thaw",stock_id=stock$stock_id,vials=1L,vessel_id=dish,
    quantity=1L,label=label,occurred_at=at)$entity_id
  ids <- function(rows,key="id") vapply(rows,`[[`,"",key)
  zone <- "America/New_York"
  window <- function(search=NULL,archived=FALSE,month=NULL,span="1")
    ended_window(db,search,archived,month,span,zone)
  day <- "2026-01-31"
  on_day <- function(ids) DBI::dbWithTransaction(db,ended_lineage_data(db,ids,day,day,zone))
  evening <- "2026-02-01T02:30:00Z"
  late <- "2026-02-01T04:59:00Z"
  midnight <- "2026-02-01T05:00:00Z"

  # Both the split and partial Freeze occurred on January 30 in New York.
  a <- register("Kept",3L)
  b <- register("Other",2L)
  split <- save("split_group",group_id=a,occurred_at="2026-01-30",
    outputs=list(list(label="Separate",quantity=1L)))
  separate <- split$children[[1]]$group_id
  frozen <- save("freeze",group_id=a,occurred_at="2026-01-31T04:00:00Z",
    quantity=1L,vials=1L,label="Old")
  earlier <- thaw(frozen,"Earlier stock",day)
  pool <- save("passage",group_id=a,occurred_at=evening,harvested=1L,
    additional_pooled_sources=list(list(group_id=b,harvested=1L)),
    outputs=list(output("Kept"),output("Active")),freeze=list(label="Joint",vials=1L))
  kept <- pool$children[[1]]$group_id
  joint <- thaw(pool,"Joint stock",late)
  save("end",group_id=separate,quantity=1L,occurred_at=day)
  for (id in c(earlier,kept,joint)) save("end",group_id=id,quantity=1L,occurred_at=late)
  closed <- save("end",group_id=b,quantity=1L,occurred_at=midnight,note="Initial")
  save("correct",group_id=b,event_id=closed$event_id,field="note",replacement_note="Complete")
  save("correct",group_id=a,event_id=frozen$event_id,field="stock_label",replacement_text="Revised")

  # The second source ended at local midnight in February. The active
  # child has no end date and cannot supply a month, even by name.
  latest <- window()
  january <- window(month="2026-01")
  prior <- window(month="2026-01",span="2")
  active <- window("Active")
  expected <- c(a,separate,earlier,kept,joint)
  stopifnot(identical(latest$months,c("2026-02","2026-01")),
    identical(latest$window,c("2026-02-01","2026-02-28")),identical(ids(latest$cultures),b),
    identical(january$window,c("2026-01-01",day)),identical(ids(january$cultures),expected),
    identical(prior$window,c("2025-12-01",day)),identical(ids(prior$cultures),expected),
    !length(active$months),!length(active$cultures),!length(active$order),
    !length(active$edges),!length(active$outcomes))

  # All January exits were on the 31st. Only transfers on that day connect.
  last_day <- on_day(ids(january$cultures))
  stopifnot(identical(ids(last_day$cultures),expected),
    identical(last_day$outcomes,ended_outcomes(db,expected)),
    identical(ids(last_day$cultures,"label"),c("Kept","Separate","Earlier stock","Kept","Joint stock")),
    identical(ids(last_day$edges,"child_id"),c(kept,joint)),
    all(ids(last_day$edges,"parent_id")==a),all(vapply(last_day$edges,`[[`,TRUE,"pooled")),
    identical(ids(last_day$edges,"relation"),c("passage","thaw")))
  draw <- last_day$edges[[2]]
  stopifnot(draw$stock_label=="Joint",draw$stock_id==pool$stock_id,
    draw$source_event_id==pool$event_id,draw$source_at==evening,draw$occurred_at==late)

  # A wider window restores both parents, the earlier branches and the
  # corrected stock name. The partial Freeze never becomes the source's exit.
  all_days <- window(span="2")
  stopifnot(identical(all_days$window,c("2026-01-01","2026-02-28")),
    identical(ids(all_days$cultures),c(a,b,separate,earlier,kept,joint)),
    identical(ids(all_days$cultures,"exit_at"),c(evening,midnight,day,rep(late,3L))),
    all(vapply(all_days$cultures,function(g) !g$truncated && g$cell_line=="Fixture",TRUE)),
    all_days$outcomes[[b]]$reason=="Complete",length(all_days$edges)==6L)
  for (id in c(kept,joint)) {
    links <- Filter(function(e) e$child_id==id,all_days$edges)
    stopifnot(setequal(ids(links,"parent_id"),c(a,b)))
  }
  partial <- all_days$edges[[2]]
  stopifnot(all_days$edges[[1]]$relation=="split",partial$stock_label=="Revised",
    partial$stock_id==frozen$stock_id,partial$source_at=="2026-01-31T04:00:00Z")

  alone <- on_day(kept)
  empty <- list(cultures=list(),edges=list(),outcomes=list())
  stopifnot(identical(ids(alone$cultures),kept),!length(alone$edges),
    identical(names(alone$outcomes),kept),identical(on_day(character()),empty))

  # Search and archive selection can hide one of two generations with the
  # same name without adding ancestors.
  commit_archive(db,archive_candidates(db,zone),a,zone=zone)
  visible <- window("kEpT")
  archived <- window("kEpT",TRUE)
  stopifnot(identical(visible$months,"2026-01"),identical(ids(visible$cultures),kept),
    !length(visible$edges),identical(ids(archived$cultures),c(a,kept)),
    identical(ids(archived$edges,"parent_id"),a))
  cat("PASS: ended lineage local dates, partial transfers, repeated names and pooled stock links.\n")
}

test_ended_lineage()
