source("src/load.R")

test_review <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  api <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="mcp",client="Review test"))
  save <- function(kind,...) {
    draft <- api("preview_operation",operation=list(kind=kind,...))
    api("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  reject <- function(expr,code="VALIDATION_ERROR") {
    error <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(error,"cultr_error"),error$code==code)
  }
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  root <- save("register_group",label="Source",quantity=4L,cell_line_id=line,vessel_id=vessel,
               started_on="2026-05-01",location="Shelf",treatment="Initial")$entity_id
  day <- "2026-05-02"
  obs <- save("observe",group_id=root,occurred_at=day,scope="representative",
              confluence_pct=41,note="Old message",performed_by="Observer")
  split <- save("split_group",group_id=root,occurred_at=day,
                outputs=list(list(label="A",quantity=1L),list(label="B",quantity=1L)))
  groups <- lapply(split$children,function(child) child$group_id)
  review <- function(...,group_ids=groups) api("get_review_snapshot",group_ids=group_ids,...)
  edit <- function(field,...) save("correct",group_id=root,event_id=obs$event_id,field=field,...)
  edit("confluence_pct",replacement_pct=42)

  # Schema validation covers scalar arrays and partial optional field objects.
  reject(api("get_review_snapshot"))
  for (bad in list(list(),root,list(1L),list("bad"),list(list(id=root)),rep(list(root),101L)))
    reject(review(group_ids=bad))
  reject(review(group_ids=list(new_id(db))))
  reject(review(fields=list(extra=TRUE)))
  reject(review(fields=list(notes=0L)))
  reject(review(fields=list()))
  reject(review(scope="previous"))
  reject(review(scope="previous",passages=0))
  reject(review(passages=1L))
  reject(review(summary_only=TRUE,offset=1L))
  reject(review(limit=101L))
  reject(review(offset=1L))
  reject(review(snapshot_id="wrong"))

  execute(db,"PRAGMA query_only=ON")
  defaults <- review()
  stopifnot(identical(defaults$selection$fields,export_defaults()),
    identical(defaults$records,review(fields=object())$records),
    !grepl("Shelf|Observer",json(defaults)),defaults$total_records==3L,
    defaults$records[[2]]$confluence_pct==42L)
  options <- list(corrections=TRUE,notes=FALSE,operator=TRUE,storage=TRUE,plans=TRUE)
  read <- function(...) review(scope="previous",passages=2L,fields=options,...)
  overview <- read(summary_only=TRUE)
  s <- overview$summary
  token <- overview$snapshot_id
  stopifnot(!any(c("records","links","groups","guide") %in% names(overview)),
    s$count==4L,s$group_count==3L,length(s$groups)==3L,
    !grepl("Shelf|Observer|Old message",json(s)))
  file <- export_snapshot(db,unlist(groups),"previous",2L,modifyList(export_defaults(),options),display_zone())
  stopifnot(token==review_id(file))
  file$exported_at <- "2020-01-01T12:34:56Z"
  stopifnot(token==review_id(file))
  page <- read(limit=1L,snapshot_id=token)
  for (key in c("selection","format_version","time_zone","guide","links","groups"))
    stopifnot(identical(page[[key]],file[[key]]))
  rows <- page$records
  while (page$has_more) {
    stopifnot(page$next_offset==length(rows),length(rows)<s$count)
    page <- read(offset=page$next_offset,snapshot_id=token,limit=2L)
    stopifnot(page$snapshot_id==token,!any(c("guide","links","groups") %in% names(page)))
    rows <- c(rows,page$records)
  }
  stopifnot(is.null(page$next_offset),identical(rows,file$records),length(rows)==s$count,
    length(rows[[2]]$applies_to)==2L,rows[[4]]$target_event_id==obs$event_id,
    rows[[2]]$performed_by=="Observer",!grepl("Old message",json(rows)))
  reject(read(offset=100L,snapshot_id=token))
  reject(review(snapshot_id=token),"CONFLICT")
  execute(db,"PRAGMA query_only=OFF")

  # A hidden edit changes neither the visible correction list nor its token.
  edit("note",replacement_note="New message",reason="Hidden reason")
  stopifnot(read(offset=1L,snapshot_id=token)$snapshot_id==token)
  reject(review(snapshot_id=defaults$snapshot_id),"CONFLICT")
  # Linking a plan after the record was saved bypasses the operation counter.
  pending <- plan_write(db,list(op="save",mode="new",
    rows=list(list(plan_id=new_plan(db,"Fixture"),kind="observe"))))$ids[[1]]
  original <- review()
  revision <- change_version(db)
  plan_write(db,list(op="link",id=pending,revision=1L,event_id=obs$event_id))
  stopifnot(change_version(db)==revision,review()$snapshot_id==original$snapshot_id)
  reject(read(offset=1L,snapshot_id=token),"CONFLICT")
  fresh <- read()
  stopifnot(fresh$records[[2]]$linked_plan$id==pending,fresh$snapshot_id!=token,
    !grepl("New message|Hidden reason",json(fresh)))
  cat("PASS: MCP summary, read-only file parity, shared rows, corrections and selected changes across pages.\n")
}
test_review()
