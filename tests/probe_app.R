# Test-only M0 fixture. It requires its own disposable database.
source("scripts/library.R")
use_cultr_library()
source("src/transport.R")
path <- Sys.getenv("CULTR_PROBE_DB")
stopifnot(nzchar(path))
db <- DBI::dbConnect(RSQLite::SQLite(), path)
DBI::dbExecute(db, "CREATE TABLE IF NOT EXISTS probe (request_id TEXT PRIMARY KEY, value TEXT NOT NULL)")
read_probe <- function() DBI::dbGetQuery(db, "SELECT request_id, value FROM probe ORDER BY request_id")
settings <- authority_settings()
ui <- function(req) shiny::fluidPage(shiny::h1("Cultr connection probe"), shiny::tags$p(paste(read_probe()$value, collapse = ", ")),
                                         shiny::tableOutput("records"))
server <- function(input, output, session) {
  if (!trusted_request(session$request, settings)) { session$close(); return() }
  output$records <- shiny::renderTable({ shiny::invalidateLater(500); read_probe() })
}
tool <- function(name, props = object()) list(name = name, description = paste("Connection probe", name),
                                               inputSchema = schema_object(props, names(props)))
string <- list(type = "string")
catalog <- list(list_probe = tool("list_probe"), preview_probe = tool("preview_probe", list(value = string)),
                commit_probe = tool("commit_probe", list(draft = string, request_id = string)))
invoke <- function(name, a, client) {
  if (name == "list_probe") return(list(rows = read_probe()))
  field <- if (name == "preview_probe") "value" else "draft"
  stopifnot(scalar_text(a[[field]]), nchar(a[[field]]) <= 80)
  if (name == "preview_probe") return(list(draft = a$value))
  stopifnot(scalar_text(a$request_id))
  DBI::dbExecute(db, "INSERT INTO probe VALUES (?, ?) ON CONFLICT(request_id) DO NOTHING",
                 params = list(a$request_id, a$draft))
  list(rows = read_probe())
}
app <- with_mcp(shiny::shinyApp(ui, server), catalog, invoke, settings)
shiny::runApp(app, host = "127.0.0.1", port = as.integer(Sys.getenv("CULTR_PORT")), launch.browser = FALSE)
