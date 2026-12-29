source("src/load.R")
source("src/ui.R")

test_history_browser <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  zone <- "America/New_York"
  ctx <- list(channel="shiny",client="History test")
  call <- function(tool,...) dispatch_tool(db,tool,object(...),ctx)
  save <- function(kind,...) {
    d <- call("preview_operation",operation=list(kind=kind,...))
    call("commit_operation",draft_id=d$draft_id,request_id=new_id(db))
  }
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  register <- function(label) save("register_group",label=label,quantity=3L,cell_line_id=line,vessel_id=vessel)
  root <- register("Initial")$entity_id
  source <- function(kind,...) save(kind,group_id=root,...)
  day <- "2026-12-03"
  timed <- "2026-12-04T01:30:00Z"
  note <- source("note",occurred_at=day,note="Standalone")
  feed <- source("feed",occurred_at=timed,note="Initial note",medium="Old")
  # Include identical timestamps and enough entries to exceed MCP's default page.
  for (i in 1:51) source("note",occurred_at=timed,note=paste("Memo",i))
  split <- source("split_group",occurred_at="2026-12-05",outputs=list(list(label="Child",quantity=1L)))
  child <- split$children[[1]]$group_id
  unrelated <- source("note",occurred_at="2026-12-06",note="Source only")
  history <- function() group_history(db,child)$events
  ids <- function(rows) vapply(rows,`[[`,"","id")
  row <- function(rows,id) rows[[match(id,ids(rows))]]
  before <- history()
  stopifnot(length(before)==55L,!unrelated$event_id %in% ids(before),
    length(call("get_culture_history",group_id=child)$events)==50L,
    identical(ids(call("get_culture_history",group_id=child,order="desc")$events),head(rev(ids(before)),50L)))

  f <- list(group=group_snapshot(db,root),event_id=feed$event_id,
    version=change_version(db),target=list(kind="feed",occurred_at=timed))
  values <- list(editor="Editor",reason="Checked both",fields=list(
    list(field="medium",replacement_text="New"),
    list(field="note",replacement_note="Attached note")))
  commit_edit(db,f,values,ctx)
  edited <- row(history(),feed$event_id)
  # MCP exposes the two corrections separately. History groups them under the Feed.
  mcp <- call("get_culture_history",group_id=child,limit=100L)$events
  stopifnot(sum(vapply(mcp,`[[`,"","kind")=="correct")==2L,
    identical(ids(history()),ids(before)),edited$medium=="New",edited$note=="Attached note",
    length(edited$edits)==1L,length(edited$edits[[1]]$fields)==2L,
    edited$edits[[1]]$editor=="Editor",edited$edits[[1]]$reason=="Checked both")
  group <- Filter(function(g) g$id==child,call("list_cultures")$cultures)[[1]]
  # Pooled sources may have the same display name. Navigation uses their IDs.
  parents <- list(list(id="abc12345-one",label="Source"),list(id="def67890-two",label="Source"))
  identity <- as.character(history_identity(group,parents))
  stopifnot(grepl("Parent(s):",identity,fixed=TRUE),grepl("Source · abc12345",identity),
            grepl("Source · def67890",identity),grepl('data-source-id="abc12345-one"',identity),
            grepl('data-source-id="def67890-two"',identity))
  markup <- function(rows,source=FALSE,order="asc")
    as.character(history_list(rows,group,zone,source=source,order=order))
  html <- markup(history())
  stopifnot(grepl("history-edited",html),grepl("Checked both",html),
    grepl("Initial note",html),grepl("Attached note",html),grepl("Memo 51",html),
    grepl("Earlier · Initial",html),!grepl('data-event-kind="correct"',html,fixed=TRUE),
    !grepl(paste0('data-link-event="',feed$event_id,'"'),html,fixed=TRUE),
    grepl('data-day="2026-12-03"',html,fixed=TRUE),!grepl('data-day="2026-12-04"',html,fixed=TRUE),
    grepl("source-history-filters",markup(history(),TRUE)),!grepl("history_next",html))
  commit_void(db,preview_void(db,feed$event_id),"Reviewer","Duplicate")
  commit_void(db,preview_void(db,unrelated$event_id),"Reviewer")
  shown <- history()
  archived <- row(shown,feed$event_id)
  archived_html <- as.character(history_event(archived,group,zone))
  newest <- markup(shown,order="desc")
  event_tags <- paste0('data-event-id="',rev(ids(shown)),'"')
  positions <- vapply(event_tags,function(tag) regexpr(tag,newest,fixed=TRUE)[[1L]],1L)
  stopifnot(identical(ids(shown),ids(before)),all(positions>0L),all(diff(positions)>0L),
    !feed$event_id %in% ids(call("get_culture_history",group_id=child)$events),
    length(archived$edits[[1]]$fields)==2L,archived$voided$reason=="Duplicate",
    grepl("Voided",archived_html),grepl("Reviewer",archived_html),grepl("Duplicate",archived_html),
    !grepl("data-correct-id|data-void-id|data-link-event",archived_html))
  orphan <- register("Withdrawn")
  commit_void(db,preview_void(db,orphan$event_id),"Reviewer","Entered by mistake")
  retired <- as.character(orphaned_history(orphaned_voids(db),zone))
  stopifnot(grepl("Withdrawn",retired),grepl("Entered by mistake",retired),
    !grepl("data-correct-id|data-void-id",retired))

  # A later vessel correction must not change the units saved at cancellation.
  flask <- save("register_vessel",name="T25",unit="flask")$entity_id
  birth <- save("register_group",label="Vessel review",quantity=4L,cell_line_id=line,vessel_id=vessel)
  id <- birth$entity_id
  end <- save("end",group_id=id,quantity=1L,occurred_at=day)
  commit_void(db,preview_void(db,end$event_id))
  freeze <- save("freeze",group_id=id,quantity=2L,vials=1L,occurred_at=day)
  commit_void(db,preview_void(db,freeze$event_id))
  g <- group_snapshot(db,id)
  form <- list(group=g,event_id=birth$event_id,version=change_version(db),target=edit_target(db,birth$event_id,g))
  commit_edit(db,form,list(birth=list(vessel_id=flask)),ctx)
  current <- Filter(function(g) g$id==id,call("list_cultures")$cultures)[[1]]
  entries <- group_history(db,id)$events
  render <- function(record) as.character(history_event(row(entries,record$event_id),current,zone))
  stopifnot(grepl("4 × T25",render(birth)),grepl("4 flasks",render(birth)),
            !grepl("data-link-event",render(end)),!grepl("data-link-event",render(freeze)),
            grepl("1 dish ended",render(end)),!grepl("flask",render(end)),
            grepl("2 dishes harvested for freezing",render(freeze)),!grepl("flask",render(freeze)),
            !nrow(query(db,"PRAGMA foreign_key_check")))

  # Optional browser fixture. VACUUM INTO refuses to overwrite a database.
  path <- Sys.getenv("CULTR_BROWSER_FIXTURE")
  if (nzchar(path)) execute(db,"VACUUM INTO ?",path)
}

test_history_browser()
cat("PASS: continuous History, local dates, grouped edits, inherited scope and read-only voids.\n")
