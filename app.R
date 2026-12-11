source("src/load.R", local = TRUE)
source("src/ui.R", local = TRUE)
settings <- authority_settings()
zone <- display_zone()
db <- open_database()
shiny::onStop(function() DBI::dbDisconnect(db))
page_key <- new_id(db)
ui <- function(req) app_page(page_key)
server <- function(input, output, session) {
  # The page-bound value also protects transports where the Shiny proxy omits Origin.
  if (!trusted_request(session$request, settings)) { session$close(); return() }
  observeEvent(input$page_key, {
    if (!identical(input$page_key, page_key)) { session$close(); return() }
    mount_workspace(input, output, session, db, zone)
  }, once = TRUE)
}
invoke <- function(name, args, client) dispatch_tool(db, name, args,
  list(channel = "mcp", client = substr(client, 1, 200)))
with_mcp(shiny::shinyApp(ui, server), catalog, invoke, settings)
