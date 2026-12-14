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
