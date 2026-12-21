source("scripts/library.R")
use_cultr_library()
port <- as.integer(Sys.getenv("CULTR_PORT", "4317"))
if (is.na(port) || port < 1 || port > 65535) stop("Invalid CULTR_PORT.")
host <- Sys.getenv("CULTR_HOST", "127.0.0.1")
tryCatch(
  shiny::runApp(".", host = host, port = port, launch.browser = FALSE),
  interrupt = function(e) invisible(NULL)
)
