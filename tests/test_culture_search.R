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
  cat("PASS: pasted search text, selection updates and clearing filters.\n")
}
test_culture_search()
