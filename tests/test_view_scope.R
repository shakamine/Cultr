source("src/load.R")
source("src/ui.R")

test_view_scope <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="View scope test")
  save <- function(kind,...) {
    d <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=d$draft_id,request_id=new_id(db)),ctx)
  }
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  register <- function(label) save("register_group",label=label,quantity=5L,passage=4L,
    cell_line_id=line,vessel_id=vessel)
  day <- "2026-02-01"
  split <- function(id,...) save("split_group",group_id=id,occurred_at=day,outputs=list(...))
  row <- function(label,n=1L) list(label=label,quantity=n)
  child <- function(event,i=1L) event$children[[i]]$group_id

  # Edit the displayed group's own Split from the chart. The write succeeds
  # and the session must remain usable after its reference is gone.
  root <- register("A")
  fork <- split(root$entity_id,row("B"),row("C"))
  server <- function(input,output,session) {
    # MockShinySession normally discards the message without reading its
    # argument, so explicitly evaluate the reactive Compare snapshot.
    session$sendCustomMessage <- function(type,message) invisible(force(message))
    mount_workspace(input,output,session,db,"UTC")
  }
  testServer(server,{
    session$setInputs(inventory="active",search="",lineage_scope="ancestors",lineage_mode="timeline")
    session$setInputs(open_compare=list(id=child(fork)))
    stopifnot(output$group_view=="compare")
    session$setInputs(compare_record=fork$event_id)
    session$setInputs(pick_correction=list(id=fork$event_id,compare=TRUE))
    session$setInputs(remove_split=1L,dest_2_label="C",dest_2_quantity=1L,
                      performed_by="",editor_name="",reason="",note="")
    session$setInputs(preview=1)
    session$setInputs(commit=1)
    stopifnot(!session$isClosed(),output$group_view=="inventory",
              setequal(query(db,"SELECT label FROM culture_groups")$label,c("A","C")))
    # Simulate another tab removing the focused group while Lineage is open.
    session$setInputs(open_lineage=list(id=child(fork,2L)))
    stopifnot(output$group_view=="lineage")
    commit_void(db,preview_void(db,fork$event_id))
    session$elapse(1000)
    stopifnot(!session$isClosed(),output$group_view=="inventory")
    # History can be requested before the automatic refresh runs.
    session$setInputs(open_compare=list(id=root$entity_id))
    stopifnot(output$group_view=="compare")
    commit_void(db,preview_void(db,root$event_id))
    session$setInputs(group_tab="history")
    stopifnot(!session$isClosed(),output$group_view=="inventory")
  })

  # A stale Edit click can arrive after another tab voided the record but
  # before the next poll. Each edit entry point should keep the session alive.
  race <- register("Race A")
  obs <- save("observe",group_id=race$entity_id,occurred_at=day,confluence_pct=90)
  testServer(server,{
    session$setInputs(inventory="active",search="",lineage_scope="ancestors",lineage_mode="timeline")
    session$setInputs(pick_group=race$entity_id)
    session$setInputs(action_note=1)
    session$setInputs(performed_mode="day",performed_day=day,note="Just saved",save_record=1)
    note <- query(db,"SELECT id FROM events WHERE group_id=? AND kind='note'",race$entity_id)$id
    note_edit <- paste0('data-correct-id="',note,'"')
    stopifnot(grepl(note_edit,output$group_records$html,fixed=TRUE))
    # A receipt cannot open a different event, even one visible in History.
    opened <- FALSE
    session$sendModal <- function(type,message) if (type=="show") opened <<- TRUE
    session$setInputs(pick_correction=list(id=obs$event_id,saved=TRUE))
    stopifnot(!opened)
    commit_void(db,preview_void(db,note))
    session$setInputs(pick_correction=list(id=note,saved=TRUE))
    stopifnot(!session$isClosed(),!opened,!grepl(note_edit,output$group_records$html,fixed=TRUE))

    edit <- paste0('data-correct-id="',obs$event_id,'"')
    stopifnot(grepl(edit,output$group_records$html,fixed=TRUE))
    commit_void(db,preview_void(db,obs$event_id))
    session$setInputs(pick_correction=list(id=obs$event_id,source=FALSE))
    stopifnot(!session$isClosed(),!grepl(edit,output$group_records$html,fixed=TRUE))
    commit_void(db,preview_void(db,race$event_id))
    session$setInputs(pick_passage=list(id=race$entity_id,source=FALSE))
    stopifnot(!session$isClosed(),is.null(output$group_records))
  })

  # A passage edit uses the shared creation event but belongs to one branch.
  # Include it on that branch and its subsequent splits, alongside common edits.
  parent <- register("Parent")$entity_id
  shared <- split(parent,row("Left",2L),row("Right"))
  left <- child(shared)
  right <- child(shared,2L)
  changes <- function(id) {
    rows <- group_history(db,id)$events
    Filter(function(e) e$id==shared$event_id,rows)[[1L]]$edits
  }
  save("correct",group_id=left,event_id=shared$event_id,field="passage",
       replacement_passage=8L,performed_by="Left editor",reason="Left only")
  stopifnot(!length(changes(parent)),!length(changes(right)),changes(left)[[1]]$reason=="Left only")
  later <- child(split(left,row("Later")))
  save("correct",group_id=parent,event_id=shared$event_id,field="note",
       replacement_note="New text",reason="Shared edit")
  reasons <- function(id) vapply(changes(id),`[[`,"","reason")
  stopifnot(identical(reasons(parent),"Shared edit"),identical(reasons(right),"Shared edit"),
            identical(reasons(left),c("Left only","Shared edit")),identical(reasons(later),reasons(left)),
            length(record_changes(db,shared$event_id))==2L)

  # Renaming a parent changes the visible source on both a Split and a pooled
  # Passage. The old label may now identify an unrelated group.
  origin <- register("Original")
  contributor <- register("Contributor")
  fork <- split(origin$entity_id,row("Branch"))
  pool <- save("passage",group_id=contributor$entity_id,occurred_at=day,harvested=1L,
    additional_pooled_sources=list(list(group_id=origin$entity_id,harvested=1L)),
    outputs=list(list(label="Destination",quantity=1L,vessel_id=vessel,mode="ratio")))
  stock <- save("freeze",group_id=origin$entity_id,occurred_at=day,quantity=1L,vials=1L)
  thaw <- save("thaw",stock_id=stock$stock_id,occurred_at=day,label="Thawed",
               quantity=1L,vials=1L,vessel_id=vessel)
  group <- group_snapshot(db,origin$entity_id)
  form <- list(group=group,event_id=origin$event_id,target=edit_target(db,origin$event_id,group),
               version=change_version(db))
  commit_edit(db,form,list(birth=list(group_label="Renamed")),ctx)
  register("Original")
  transfer_html <- function(transfer) {
    id <- child(transfer)
    rows <- group_history(db,id)$events
    event <- Filter(function(e) e$id==transfer$event_id,rows)[[1]]
    as.character(history_event(event,list(id=id,quantity_unit="dish"),"UTC"))
  }
  branch <- transfer_html(fork)
  pooled <- transfer_html(pool)
  target <- edit_target(db,pool$event_id,group_snapshot(db,contributor$entity_id))
  excess <- tryCatch(save("correct",group_id=contributor$entity_id,event_id=pool$event_id,
    field="source_quantities",replacement_quantities=list(list(quantity=1L),list(quantity=5L))),
    cultr_error=identity)
  thawed <- group_history(db,thaw$entity_id)$events[[1]]
  stopifnot(grepl("From Renamed",branch),grepl("Renamed · 4 of 5",branch),
            grepl("From Contributor + Renamed",pooled,fixed=TRUE),
            grepl('data-column="Parent group">Renamed</td>',pooled,fixed=TRUE),
            !grepl("Original",branch),!grepl("Original",pooled),
            target$detail$changes$sources[[2]]$label=="Renamed",
            identical(target$source_labels,list("Contributor","Renamed")),
            inherits(excess,"cultr_error"),grepl("Renamed",excess$message),
            thawed$details$changes$source=="Renamed",
            read_detail(db,fork$event_id)$changes$source=="Original",
            read_detail(db,pool$event_id)$changes$sources[[2]]$label=="Original",
            read_detail(db,thaw$event_id)$changes$source=="Original",
            record_changes(db,origin$event_id)[[1]]$fields[[1]]$previous=="Original")
  cat("PASS: removed Compare and Lineage references, History navigation and branch-specific edits.\n")
}
test_view_scope()
