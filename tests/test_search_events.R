source("src/load.R")

test_search_events <- function() {
  Sys.setenv(CULTR_TZ="America/New_York")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Event search")
  source("tests/fixtures/record.R",local=TRUE)
  save <- function(...) record_fixture(db,ctx,...)
  events <- function(id=NULL) search_event_rows(db,list(group_id=id))
  edits <- function(id=NULL) search_correction_rows(db,list(group_id=id))
  voids <- function(id=NULL) search_void_rows(db,list(group_id=id))
  stopifnot(!nrow(events()),!nrow(edits()),!nrow(voids()))

  line <- save("register_cell_line",name="Example",clone="Red")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  register <- function(label) save("register_group",label=label,cell_line_id=line,vessel_id=dish,
    quantity=2L,passage=4L,started_on="2026-02-15",medium="Initial",treatment="Original")
  source <- register("Parent")$entity_id
  edit <- function(event,field,...) save("correct",group_id=source,event_id=event$event_id,
    field=field,performed_by="Editor",reason="Check",...)
  at <- "2026-04-01T03:59Z"
  day <- "2026-04-01"
  reading <- save("observe",group_id=source,occurred_at=day,confluence_pct=8,note="Old")
  edit(reading,"occurred_at",replacement_at=at)
  edit(reading,"note",replacement_note="Current")
  edit(reading,"confluence_pct",replacement_pct=0)
  edit(reading,"performed_by",replacement_text="Reader")
  feed <- save("feed",group_id=source,occurred_at=day,medium="Earlier",note="Clear me")
  edit(feed,"note",clear_value=TRUE)
  edit(feed,"medium",replacement_text="Fresh")
  edit(feed,"washed",replacement_washed=TRUE)
  start <- save("treat",group_id=source,occurred_at=day,treatment="Before",ongoing=TRUE)
  finish <- save("end_treatment",group_id=source,occurred_at=day,treatment_ids=list(start$event_id))
  edit(start,"treatment",replacement_text="Revised")
  withdrawn <- save("observe",group_id=source,occurred_at=day,confluence_pct=40)
  edit(withdrawn,"confluence_pct",replacement_pct=42)
  commit_void(db,preview_void(db,withdrawn$event_id),"Reviewer","Duplicate")

  # Split both ways, then reunite the two sources in one pooled passage.
  split <- save("split_group",group_id=source,occurred_at=day,
    outputs=list(list(label="Left",quantity=1L),list(label="Right",quantity=1L)))
  ids <- function(event) vapply(event$children,`[[`,"","group_id")
  parents <- ids(split)
  dest <- function(label,...) list(label=label,vessel_id=dish,quantity=1L,mode="ratio",...)
  pool <- save("passage",group_id=parents[1],harvested=1L,occurred_at=day,
    additional_pooled_sources=list(list(group_id=parents[2],harvested=1L)),
    count_mode="total",concentration=100,volume_ml=2,viability_pct=80,
    outputs=list(dest("A",treatment="Condition",dose=4),dest("B")),freeze=list(label="Lot",vials=2L))
  save("correct",group_id=parents[1],event_id=pool$event_id,field="note",replacement_note="Pooled")
  commit_archive(db,archive_candidates(db),c(source,parents))
  thaw <- save("thaw",stock_id=pool$stock_id,vials=1L,quantity=1L,vessel_id=dish,label="New",occurred_at=day)
  sample <- save("harvest_cells",group_id=thaw$entity_id,quantity=1L,label="Sample",occurred_at=day)

  # A registration can be withdrawn entirely, leaving no live group to join.
  gone <- register("Reuse")
  commit_void(db,preview_void(db,gone$event_id),"Reviewer","Duplicate")
  current <- register("Reuse")
  execute(db,"PRAGMA query_only=ON")
  all <- events()
  row <- function(event) {
    result <- all[all$id==event$event_id,]
    stopifnot(nrow(result)==1L)
    result
  }
  stopifnot(!anyDuplicated(all$id),!"correct" %in% all$kind,!gone$event_id %in% all$id,
    !withdrawn$event_id %in% all$id,is.na(row(feed)$note),
    !any(grepl("json|operation|client",names(all))),!any(all$note=="Old",na.rm=TRUE),
    row(reading)$day=="2026-03-31",row(reading)$lab_time=="2026-03-31 23:59",
    row(reading)$culture_day==44L,row(feed)$lab_time==day,is.na(row(feed)$culture_day),
    row(reading)$confluence_pct==0,row(reading)$note=="Current",
    row(reading)$performed_by=="Reader",row(reading)$original_label=="Parent",
    row(feed)$day==day,is.na(row(feed)$confluence_pct),row(feed)$washed,row(feed)$medium=="Fresh",
    row(start)$ongoing,row(start)$treatment=="Revised",row(finish)$kind=="end_treatment",
    row(finish)$treatment=="Revised",row(thaw)$stock_label=="Lot",row(sample)$sample_label=="Sample")
  stopifnot(identical(events(parents[2])$id,c(pool$event_id,split$event_id)),
    identical(events(ids(pool)[2])$id,pool$event_id),row(pool)$group_id==parents[1],
    is.na(row(pool)$viability_pct),row(pool)$stock_id==pool$stock_id,
    row(pool)$pooled,is.na(row(pool)$vessels_before),row(pool)$vessels_harvested==2L,
    row(pool)$source_live_cells==160,row(pool)$source_vessel=="Fixture",
    row(pool)$destination_labels=="A, B",is.na(row(feed)$pooled),is.na(row(feed)$vessels_before),
    row(pool)$note=="Pooled",row(pool)$treatment=="A = Condition",
    identical(row(pool)$linked_group_ids,paste(c(parents[2],ids(pool)),collapse=", ")),
    grepl("Right",row(pool)$linked_labels),!thaw$event_id %in% events(parents[1])$id)

  # A source vessel is searchable even if it is absent from the projected fields.
  by_vessel <- dispatch_read_tool(db,"search_records",object(domain="events",kind="passage",
    search="IxTuR",fields=list("id")))
  stopifnot(by_vessel$total_records==1L,identical(by_vessel$records[[1]]$id,pool$event_id))

  # The model sees one measured pool before allocation, even from a single destination.
  review <- ai_tool_result(db,"get_review_snapshot",list(group_ids=list(ids(pool)[1])))
  passage <- decode(review$content)$records[[1]]
  stopifnot(!review$incomplete,passage$id==pool$event_id,is.null(passage$viability_pct),
    isTRUE(passage$measurement$viability_pct==80),isTRUE(passage$measurement$counts$live_cells==160),
    isTRUE(passage$destinations[[1]]$live_per_unit==20))

  changes <- edits(source)
  note <- changes[changes$field=="note" & changes$target_event_id==reading$event_id,]
  removed <- voids(gone$entity_id)
  stopifnot(nrow(note)==1L,nrow(removed)==1L,note$previous=="Old",note$replacement=="Current",
    note$editor=="Editor",note$reason=="Check",note$kind=="observe",
    !withdrawn$event_id %in% changes$target_event_id,identical(voids(source)$id,withdrawn$event_id),
    voids(source)$confluence_pct==42,
    "Pooled" %in% edits(parents[2])$replacement,!nrow(voids(current$entity_id)),
    removed$id==gone$event_id,removed$label=="Reuse",removed$cell_line=="Example",
    removed$editor=="Reviewer",removed$reason=="Duplicate",removed$treatment=="Original")
  cat("PASS: read-only event search, current values, shared transfers, edits and withdrawn groups.\n")
}
test_search_events()
