# Synthetic G01 fixture for the local Playwright scenarios. Write only to a
# new test file, independently of the user's application database.
source("src/load.R")

browser_fixture <- function(path,scenario) {
  stopifnot(nzchar(path),!file.exists(path),nzchar(scenario))
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  data <- decode(paste(readLines("tests/fixtures/culture.json"),collapse=""))
  ctx <- list(channel="mcp",client="Browser fixture")
  save <- function(kind,fields) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=c(list(kind=kind),fields)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  group <- data$group
  group$cell_line_id <- save("register_cell_line",data$cell_line)$entity_id
  group$vessel_id <- save("register_vessel",data$vessel)$entity_id
  if (scenario=="branch") {
    group$passage <- 3L
    group$seed_live_per_unit <- 500000
  }
  if (scenario %in% c("branch","forms"))
    save("register_vessel",list(name="Example plate",unit="plate"))
  if (scenario=="forms") save("register_vessel",list(name="Example flask",unit="flask"))
  data$observation$group_id <- save("register_group",group)$entity_id
  save("observe",data$observation)
  execute(db,"VACUUM INTO ?",path)
}

browser_fixture(Sys.getenv("CULTR_DB"),Sys.getenv("CULTR_BROWSER_SCENARIO"))
