source("src/load.R", local = TRUE)
source("src/ui.R", local = TRUE)
settings <- authority_settings()
zone <- display_zone()
db <- open_database()
shiny::onStop(function() DBI::dbDisconnect(db))
tickets <- browser_tickets(db)
ui <- function(req) app_page(zone)
server <- function(input, output, session) {
  if (!trusted_socket(session$request, settings)) { session$close(); return() }
  observeEvent(input$page_key, {
    if (!tickets$consume(input$page_key)) { session$close(); return() }
    mount_workspace(input, output, session, db, zone)
  }, once = TRUE)
}
invoke <- function(name, args, client) dispatch_tool(db, name, args,
  list(channel = "mcp", client = substr(client, 1, 200)))
app <- with_mcp(shiny::shinyApp(ui, server), catalog, invoke, settings)
handler <- app$httpHandler
app$httpHandler <- function(req) {
  if (identical(req$PATH_INFO, "/session-ticket")) return(ticket_response(req, settings, tickets$issue))
  handler(req)
}
app
