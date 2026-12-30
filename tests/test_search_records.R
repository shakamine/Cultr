source("src/load.R")

test_search_records <- function() {
  Sys.setenv(CULTR_TZ="America/New_York")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  mcp <- function(name,args) dispatch_tool(db,name,args,list(channel="mcp",client="Lookup test"))
  save <- function(kind,...) {
    draft <- mcp("preview_operation",list(operation=list(kind=kind,...)))
    mcp("commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)))
  }
  lookup <- function(domain="events",...) dispatch_read_tool(db,"search_records",object(domain=domain,...))
  reject <- function(expr,field) {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),err$code=="VALIDATION_ERROR",err$field==field)
    err
  }
  for (domain in names(search_defaults)) {
    empty <- lookup(domain)
    stopifnot(empty$total_records==0L,identical(empty$records,list()))
  }
  # An unsupported event kind is distinct from a valid search with no matches.
  bad_kind <- reject(lookup(kind="observation",summary_only=TRUE),"kind")
  stopifnot(grepl("observe",bad_kind$message,fixed=TRUE),lookup(kind="end_treatment")$total_records==0L)
  for (kind in c("task","correct","void","register_vessel","edit_cell_line"))
    reject(lookup(kind=kind),"kind")
  line <- save("register_cell_line",name="Demo line",clone="Alpha")$entity_id
  vessel <- save("register_vessel",name="Dish",unit="dish")$entity_id
  register <- function() save("register_group",label="G01",cell_line_id=line,vessel_id=vessel,
    quantity=1L,started_on="2026-02-01")$entity_id
  id <- register()
  note <- paste0(strrep("x",120),"100% [A] ",strrep("y",160))
  reading <- save("observe",group_id=id,occurred_at="2026-04-01T03:59Z",confluence_pct=0,note="Old")$event_id
  save("correct",group_id=id,event_id=reading,field="note",replacement_note=note)
  save("end",group_id=id,quantity=1L,occurred_at="2026-04-01")
  commit_archive(db,archive_candidates(db),id)
  current <- register()
  plan_write(db,list(op="save",mode="new",name="First",rows=list(
    list(kind="task",title="Unlinked task",day="2026-03-31"),
    list(kind="feed",group_id=current,day="2026-03-31"))))
  plan_write(db,list(op="save",mode="new",name="Second",rows=list(list(kind="task",title="Other"))))
  execute(db,"PRAGMA query_only=ON")
  for (tool in c("preview_operation","preview_plan_changes","commit_operation","get_operation_result","restore","unknown"))
    reject(dispatch_read_tool(db,tool),"tool")
  compact <- dispatch_read_tool(db,"list_cultures",object(fields=list("id","label")))
  stopifnot(identical(compact$cultures,list(list(id=current,label="G01"))))
  archived <- mcp("list_cultures",object(group_id=id,status="all",fields=list("id","last_confluence_pct")))
  stopifnot(identical(archived$cultures,list(list(id=id,last_confluence_pct=0))))
  stopifnot(lookup(kind="Observe")$records[[1]]$id==reading,lookup("plans",kind="task")$total_records==2L)
  reject(lookup("plans",kind="observation"),"kind")
  wrong <- reject(lookup("plans",fields=list("planned_at","label")),"fields")
  stopifnot(grepl("planned_at",wrong$message),grepl("day, time",wrong$message))
  aliases <- lookup(kind="observe",fields=list("label","group_label"))$records[[1]]
  stopifnot(identical(names(aliases),c("label","group_label")),aliases$group_label==aliases$label)

  filters <- object(domain="events",search="g01",day_from="2026-03-01",day_to="2026-03-31",
                    cell_line="DEMO LINE",clone="alpha")
  march <- dispatch_read_tool(db,"search_records",filters)
  stopifnot(identical(march,mcp("search_records",filters)))
  hit <- march$records[[1]]
  stopifnot(march$total_records==1L,hit$id==reading,hit$group_id==id,hit$label!="G01",
            hit$day=="2026-03-31",!"note" %in% names(hit),lookup(search="Old")$total_records==0L)
  summary <- lookup(search="100% [a]",summary_only=TRUE)
  stopifnot(summary$total_records==1L,"note" %in% summary$available_fields,is.null(summary$records))
  detail <- lookup(ids=list(reading),fields=list("excerpt","confluence_pct","note"))$records[[1]]
  stopifnot(identical(names(detail),c("excerpt","confluence_pct","note")),identical(detail$note,note),
            startsWith(detail$excerpt,"x"),isTRUE(detail$confluence_pct==0))
  excerpt <- lookup(search="100% [a]",fields=list("excerpt"))$records[[1]]$excerpt
  stopifnot(grepl("100% [A]",excerpt,fixed=TRUE),nchar(excerpt)<nchar(note))

  schedule <- lookup("plans",search="first",fields=list("plan_id"))$records[[1]]$plan_id
  page <- function(offset) lookup("plans",plan_id=schedule,status="pending",limit=1L,offset=offset)
  first <- page(0L)
  last <- page(first$next_offset)
  stopifnot(first$total_records==2L,first$has_more,!last$has_more,is.null(last$next_offset),
            first$records[[1]]$id!=last$records[[1]]$id,
            lookup("plans",search="unlinked",day_to="2026-03-31")$total_records==1L,
            lookup("plans",group_id=current)$total_records==1L,
            !length(page(2L)$records),lookup("plans")$total_records==3L)
  reject(page(3L),"offset")
  reject(lookup(fields=list("detail_json")),"fields")
  reject(lookup("vessels",day_from="2026-01-01"),"day")
  reject(lookup(status="active"),"status")
  reject(lookup(day_from="2026-02-30"),"day_from")
  reject(lookup(day_from="2026-03-01",day_to="2026-02-01"),"day_to")
  stopifnot(is.null(lookup(cell_line="DEMO LINE",day_from="2030-01-01")$lookup_hint))
  reject(lookup(ids=list("bad")),"ids")
  reject(lookup(sql="SELECT 1"),"sql")
  cat("PASS: shared read tools, performed dates, field selection, literal search and paging.\n")
}
test_search_records()
