source("src/load.R")
source("src/ui.R")

test_culture_search <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Search test")
  add <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)$entity_id
  }
  line <- add("register_cell_line",name="Example line")
  vessel <- add("register_vessel",name="Example dish",unit="dish")
  for (label in c("Group A","Group B"))
    add("register_group",label=label,cell_line_id=line,vessel_id=vessel,quantity=1L)
  server <- function(input,output,session) mount_workspace(input,output,session,db,"UTC")
  testServer(server,{
    session$setInputs(inventory="active",search="")
    table_has <- function(text) grepl(text,output$current_table$html,fixed=TRUE)
    stopifnot(table_has("Group A"),table_has("Group B"))
    # A pasted spreadsheet row must filter the list and keep selection reactive.
    for (separator in c("\t","\u2028","\u2029","\x01")) {
      session$setInputs(search=paste0("Group",separator,"B"))
      stopifnot(!session$isClosed(),table_has("Group B"),!table_has("Group A"),
                grepl("Group B",output$details$html,fixed=TRUE))
    }
    session$setInputs(search=paste0(strrep(" ",120),"Group A"))
    stopifnot(table_has("Group A"),!table_has("Group B"))
    session$setInputs(search="missing")
    stopifnot(table_has("No cultures match"))
    session$setInputs(search="\t\u3000")
    stopifnot(!session$isClosed(),table_has("Group A"),table_has("Group B"))
  })
  # Voiding an accidental registration removes its automatic filter only.
  testServer(server,{
    updates <- list()
    session$sendInputMessage <- function(name,message) updates[[name]] <<- message$value
    session$setInputs(inventory="active",search="")
    for (i in 1:2) {
      name <- paste("Group Wrong",i)
      session$setInputs(new_group=i)
      session$setInputs(label=name,cell_line_id=line,vessel_id=vessel,quantity=1L,performed_mode="unknown")
      session$setInputs(save_record=i)
      stopifnot(identical(updates$search,name))
      session$setInputs(search=name)
      if (i==2L) session$setInputs(search="Wrong")
      updates <- list()
      id <- query(db,"SELECT id FROM culture_groups WHERE label=?",name)$id
      session$setInputs(pick_correction=list(id=group_creation_event(db,id)$id,source=FALSE))
      session$setInputs(pick_void=i)
      session$setInputs(confirm_void=i)
      stopifnot(!nrow(query(db,"SELECT id FROM culture_groups WHERE id=?",id)))
      if (i==1L) {
        stopifnot(identical(updates$search,""))
        session$setInputs(search=updates$search)
        stopifnot(grepl("Group A",output$current_table$html,fixed=TRUE))
      } else stopifnot(is.null(updates$search))
    }
  })
  # Twenty earlier matches fill the first page. The browser can acknowledge
  # the search text and the inventory switch in different input batches.
  for (label in sprintf("A%02d-target",1:20))
    add("register_group",label=label,cell_line_id=line,vessel_id=vessel,quantity=1L)
  testServer(server,{
    session$setInputs(inventory="ended",search="")
    session$setInputs(new_group=1)
    session$setInputs(label="target",cell_line_id=line,vessel_id=vessel,quantity=1L,performed_mode="unknown")
    session$setInputs(save_record=1)
    id <- query(db,"SELECT id FROM culture_groups WHERE label='target'")$id
    stopifnot(length(id)==1L)
    session$setInputs(search="target")
    session$setInputs(inventory="active")
    stopifnot(grepl(paste0('data-group-id="',id,'"'),output$details$html,fixed=TRUE))
    session$setInputs(groups_prev=1)
    stopifnot(grepl("A01-target",output$current_table$html,fixed=TRUE))
  })
  # An observation can move the selected group across the page boundary.
  # Keep the same ID for the next entry, also after a correction or void.
  for (gid in query(db,"SELECT id FROM culture_groups WHERE label LIKE 'A%-target'")$id)
    add("observe",group_id=gid,occurred_at="2026-04-02",confluence_pct=15)
  target <- query(db,"SELECT id FROM culture_groups WHERE label='target'")$id
  testServer(server,{
    updates <- character()
    session$sendInputMessage <- function(name,message) updates <<- c(updates,name)
    session$setInputs(inventory="active",search="targ",culture_sort="last_observation_asc")
    session$setInputs(groups_next=1)
    session$setInputs(pick_group=target)
    check_page <- function(first) {
      stopifnot(grepl(paste0('data-group-id="',target,'"'),output$details$html,fixed=TRUE),
                grepl("A01-target",output$current_table$html,fixed=TRUE)==first,
                !any(c("search","inventory","culture_sort") %in% updates))
    }
    check_page(FALSE)
    session$setInputs(observe=1)
    session$setInputs(performed_mode="day",performed_day="2026-04-01",confluence_pct=30)
    session$setInputs(save_record=1)
    check_page(TRUE)
    session$setInputs(action_note=1)
    session$setInputs(note="Follow-up",save_record=2)
    stopifnot(identical(query(db,"SELECT group_id FROM events WHERE kind='note'")$group_id,target))
    reading <- query(db,"SELECT id FROM events WHERE kind='observe' AND group_id=?",target)$id
    session$setInputs(pick_correction=list(id=reading,source=FALSE))
    session$setInputs(performed_day="2026-04-03",edit_scope="representative",
                      edit_value_basis="estimate",note="")
    session$setInputs(save_record=3)
    check_page(FALSE)
    session$setInputs(pick_correction=list(id=reading,source=FALSE))
    session$setInputs(pick_void=1)
    session$setInputs(confirm_void=1)
    session$setInputs(feed=1)
    session$setInputs(performed_day="2026-04-01",confluence_pct=50)
    session$setInputs(save_record=4)
    check_page(TRUE)
    combined <- query(db,"SELECT id FROM events WHERE kind='observe' AND group_id=?",target)$id
    session$setInputs(pick_correction=list(id=combined,source=FALSE))
    session$setInputs(pick_void=2)
    session$setInputs(confirm_void=2)
    check_page(FALSE)
  })
  # A single edit can rename a group and bring it back to the active list.
  id <- add("register_group",label="Prior",cell_line_id=line,vessel_id=vessel,quantity=1L)
  birth <- group_creation_event(db,id)$id
  add("end",group_id=id,occurred_at="2026-06-01",quantity=1L)
  testServer(server,{
    updates <- list()
    session$sendInputMessage <- function(name,message) updates[[name]] <<- message$value
    session$setInputs(inventory="ended",search="Prior")
    session$setInputs(pick_correction=list(id=birth,source=FALSE))
    session$setInputs(edit_group_label="Reopened",edit_quantity=2L,edit_line=line,edit_vessel=vessel,
                      performed_mode="unknown")
    session$setInputs(preview=1)
    session$setInputs(commit=1)
    stopifnot(identical(updates$inventory,"active"),identical(updates$search,"Reopened"))
    session$setInputs(inventory=updates$inventory,search=updates$search)
    stopifnot(grepl(paste0('data-group-id="',id,'"'),output$details$html,fixed=TRUE))
  })
  cat("PASS: pasted text, filter changes, saved group selection across pages and renamed groups.\n")
}
test_culture_search()
