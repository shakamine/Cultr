source("src/load.R")
source("src/ui.R")

test_history_episode <- function() {
  Sys.setenv(CULTR_TZ="America/New_York")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="History episode test")
  source("tests/fixtures/record.R",local=TRUE)
  save <- function(...) record_fixture(db,ctx,...)
  episode <- function(id) {
    group <- list_cultures(db,list(status="all",group_id=id))$cultures[[1]]
    history_view(db,group)$group$episode
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish",area_cm2=10)$entity_id
  registration <- save("register_group",label="Root",quantity=2L,cell_line_id=line,
    vessel_id=dish,seed_live_per_cm2=100)
  root <- registration$entity_id
  stopifnot(is.null(episode(root)$start))
  start <- "2026-03-07T03:30:00Z"
  save("correct",group_id=root,event_id=registration$event_id,field="culture_start",replacement_at=start)
  day <- "2026-03-08"
  transfer <- save("passage",group_id=root,occurred_at=day,harvested=2L,
    count_mode="live",concentration=1000,volume_ml=2,outputs=list(
      list(label="Sibling",vessel_id=dish,quantity=1L,mode="live_cells_ml",dose=50,
           culture_mode="suspension",volume_per_vessel_ml=2),
      list(label="Root",vessel_id=dish,quantity=2L,mode="ratio",dose=4)))

  # Late registration can sort after the transfer that ended this group.
  first <- episode(root)
  stopifnot(identical(first$origin$id,registration$event_id),identical(first$start,start),
    identical(first$end,day),is.null(first$allocation),identical(first$origin$details$seed_live_per_cm2,100L))

  # The second destination kept its source label. A later Rename and Split
  # must still resolve that destination by ID and preserve its original dose.
  child <- transfer$children[[2]]$group_id
  save("split_group",group_id=child,occurred_at="2026-03-09",outputs=list(),retained_label="Renamed")
  branch <- save("split_group",group_id=child,occurred_at="2026-03-10",
    outputs=list(list(label="Branch",quantity=1L)))$children[[1]]$group_id
  inherited <- episode(branch)
  sibling <- episode(transfer$children[[1]]$group_id)
  stopifnot(identical(inherited$origin$id,transfer$event_id),identical(inherited$start,day),
    is.null(inherited$end),identical(inherited$allocation$mode,"ratio"),
    identical(inherited$allocation$dose,4L),identical(inherited$allocation$live_per_unit,250L),
    identical(sibling$allocation$mode,"live_cells_ml"),identical(sibling$allocation$dose,50L))
  stopifnot(identical(names(inherited$sources),root),identical(names(sibling$sources),root),
    grepl("Day 2",as.character(history_day(first,day,display_zone()))),
    is.null(history_day(first,"2026-03-09",display_zone())),
    grepl("Split 1:4.*calculated",as.character(history_seed(inherited,"dish"))),
    grepl("live cells/mL",as.character(history_seed(sibling,"dish"))))

  thaw <- save("thaw",cell_line_id=line,label="External",vessel_id=dish,quantity=1L,vials=1L,occurred_at=day)
  save("correct",group_id=thaw$entity_id,event_id=thaw$event_id,field="occurred_at",replacement_at=start)
  external <- episode(thaw$entity_id)
  stopifnot(identical(external$origin$id,thaw$event_id),identical(external$start,start),!length(external$sources))

  parent <- save("register_group",label="Partial",quantity=3L,cell_line_id=line,vessel_id=dish,
    started_on=day)$entity_id
  note <- save("note",group_id=parent,occurred_at=day,note="Original")
  save("correct",group_id=parent,event_id=note$event_id,field="note",replacement_note="Revised")
  save("passage",group_id=parent,occurred_at=day,harvested=1L,
    outputs=list(list(label="Other",quantity=1L,vessel_id=dish,mode="ratio")))
  target <- save("passage",group_id=parent,occurred_at=day,harvested=1L,
    outputs=list(list(label="Target",quantity=1L,vessel_id=dish,mode="ratio")))$children[[1]]$group_id
  save("note",group_id=parent,occurred_at=day,note="Later")
  preview <- as.character(previous_episode(db,list_cultures(db,list(group_id=parent))$cultures[[1]],
                                            episode(target),display_zone()))
  stopifnot(grepl("Revised",preview),!grepl("Original|Other|Later",preview))
}

test_history_episode()
