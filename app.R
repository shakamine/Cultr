source("src/load.R", local = TRUE)
source("src/ui.R", local = TRUE)
shiny::addResourcePath("cultr-assets", "src/assets")
settings <- authority_settings()
external_tools <- mcp_catalog()
zone <- display_zone()
db <- open_database()
shiny::onStop(function() DBI::dbDisconnect(db))
tickets <- browser_tickets(db)
backups <- backup_runtime()
ai <- ai_runtime()
if (!is.null(ai)) {
  ai$log <- ai_log_runtime()
  if (!is.null(ai$log)) ai_log_schedule(ai$log)
}
ui <- function(req) app_page(zone,ai_enabled=!is.null(ai),ai_logging=!is.null(ai$log))
server <- function(input, output, session) {
  if (!trusted_socket(session$request, settings)) { session$close(); return() }
  observeEvent(input$page_key, {
    if (!tickets$consume(input$page_key)) { session$close(); return() }
    mount_backups(input, session, db, zone, backups)
    if (!is.null(ai)) mount_ai(input,session,ai,backups)
    mount_workspace(input, output, session, db, zone)
  }, once = TRUE)
}
invoke <- function(name, args, client) {
  if (backups$restoring && name %in% c("preview_operation","preview_plan_changes","commit_operation"))
    cultr_error("CONFLICT","Restoring the database. Preview again after restoration.")
  dispatch_tool(db, name, args, list(channel = "mcp", client = substr(client, 1, 200)))
}
app <- with_mcp(shiny::shinyApp(ui, server), external_tools, invoke, settings)
# Allow SQLite uploads through Shiny. MCP enforces its own 64 KiB request limit.
options(shiny.maxRequestSize = 128 * 1024^2)
handler <- app$httpHandler
app$httpHandler <- function(req) {
  if (identical(req$PATH_INFO, "/session-ticket")) return(ticket_response(req, settings, tickets$issue))
  handler(req)
}
app
