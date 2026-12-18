source("src/load.R")

test_review_search <- function() {
  zone <- Sys.getenv("CULTR_TZ",unset=NA)
  on.exit(if (is.na(zone)) Sys.unsetenv("CULTR_TZ") else Sys.setenv(CULTR_TZ=zone))
  Sys.setenv(CULTR_TZ="America/New_York")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db),add=TRUE)
  api <- function(name,...) dispatch_tool(db,name,object(...),list(channel="mcp",client="Review search"))
  save <- function(kind,...) {
    draft <- api("preview_operation",operation=list(kind=kind,...))
    api("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  ids <- function(...) vapply(api("list_cultures",...)$cultures,`[[`,"","id")
  reject <- function(field,...) {
    err <- tryCatch(ids(...),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),err$code=="VALIDATION_ERROR",err$field==field)
  }
  line <- save("register_cell_line",name="Series",clone="Red")$entity_id
  plain <- save("register_cell_line",name="Series")$entity_id
  other <- save("register_cell_line",name="Series Plus",clone="Red")$entity_id
  variant <- save("register_cell_line",name="Series",clone="Red 2")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  register <- function(label,cell=line,...) save("register_group",label=label,quantity=1L,
    cell_line_id=cell,vessel_id=vessel,...)

  # The local day spans only 23 hours. Include a start on either side of both boundaries.
  day <- "2026-03-08"
  original <- register("Reused",passage=2L,started_at="2026-03-08T04:59Z",location="Room 1")
  ended <- original$entity_id
  next_group <- save("passage",group_id=ended,occurred_at="2026-03-08T05:00Z",harvested=1L,
    outputs=list(list(label="Reused",vessel_id=vessel,quantity=1L,mode="ratio",dose=10)))
  first <- next_group$children[[1]]$group_id
  save("correct",group_id=ended,event_id=original$event_id,field="passage",replacement_passage=4L)
  last <- register("Late",passage=6L,started_at="2026-03-09T03:59Z",location="Room 1",
                   culture_mode="suspension")$entity_id
  after <- register("Next",other,passage=7L,started_at="2026-03-09T04:00Z")$entity_id
  dated <- register("Date only",plain,started_on=day)$entity_id
  undated <- register("Unknown date",variant,passage=0L,location="Suspension room")$entity_id
  extra <- register("Another location",passage=5L,started_on=day,location="Room 2",
                    culture_mode="suspension")$entity_id

  active <- c(first,last,after,dated,undated,extra)
  stopifnot(setequal(ids(),active),identical(ids(status="active"),ids()),
    identical(ids(status="ended"),ended),setequal(ids(status="all"),c(active,ended)),
    identical(ids(status="all",search="reu",sort="time_since_start_desc"),c(ended,first)),
    setequal(ids(cell_line="sERies"),setdiff(active,after)),
    setequal(ids(clone="RED"),c(first,last,after,extra)),
    setequal(ids(search="reD"),setdiff(active,dated)),
    !length(ids(cell_line="Ser")),!length(ids(clone="R%")))
  # The literal location match is adherent. Mode filters apply before paging.
  stopifnot(identical(ids(search="suspension"),undated),
    setequal(ids(culture_mode="suspension"),c(last,extra)),
    setequal(ids(culture_mode="adherent"),setdiff(active,c(last,extra))),
    identical(ids(culture_mode="adherent",status="ended"),ended),
    identical(ids(culture_mode="suspension",search="Room 1"),last),
    identical(ids(culture_mode="suspension",sort="label_asc",limit=1L,offset=1L),last),
    !length(ids(group_id=undated,culture_mode="suspension")))
  stopifnot(identical(ids(passage_max=0L),undated),setequal(ids(passage_min=6L),c(last,after)),
    setequal(ids(passage_min=5L,passage_max=5L),c(first,extra)),
    identical(ids(status="all",passage_max=3L),undated),
    setequal(ids(status="all",started_from=day),c(first,last,after,dated,extra)),
    setequal(ids(status="all",started_to=day),c(ended,first,last,dated,extra)),
    setequal(ids(status="all",started_from=day,started_to=day),c(first,last,dated,extra)))

  page <- function(offset) ids(status="all",search="room 1",cell_line="Series",clone="Red",
    passage_min=5L,passage_max=6L,started_from=day,started_to=day,
    sort="time_since_start_asc",limit=1L,offset=offset)
  stopifnot(identical(page(0L),last),identical(page(1L),first),!length(page(2L)))
  Sys.setenv(CULTR_TZ="Asia/Tokyo")
  stopifnot(setequal(ids(status="all",started_from=day,started_to=day),c(ended,first,dated,extra)))

  reject("status",status="inactive")
  reject("culture_mode",culture_mode="floating")
  reject("passage_min",passage_min=-1L)
  reject("passage_max",passage_max=2.5)
  reject("passage_max",passage_min=2L,passage_max=1L)
  reject("started_from",started_from="2026-02-29")
  reject("started_to",started_to="2026-3-08")
  reject("started_to",started_from=day,started_to="2026-03-07")
  cat("PASS: group search, corrected passage ranges, lab calendar days and filtered pages.\n")
}
test_review_search()
