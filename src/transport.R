# Stateless, JSON-response Streamable HTTP on the Shiny worker's listener.
object <- function(...) structure(list(...), names = names(list(...)) %||% character())
is_object <- function(x) is.list(x) && !is.null(names(x)) && !anyDuplicated(names(x))
scalar_text <- function(x) is.character(x) && length(x) == 1L && !is.na(x)
json <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null",
                                                 na = "null", digits = NA))
decode <- function(x) jsonlite::parse_json(x, simplifyVector = FALSE)
cultr_version <- "6.14.0-dev"
mcp_version <- "2025-11-25"
body_limit <- 65536L

authority_settings <- function() {
  port <- Sys.getenv("CULTR_PORT", "4317")
  origins <- strsplit(Sys.getenv("CULTR_ORIGINS",
    paste0("http://", c("127.0.0.1", "localhost"), ":", port, collapse = ",")), ",", fixed = TRUE)[[1]]
  if (!length(origins) || any(!grepl("^https?://([a-zA-Z0-9.-]+|\\[::1\\])(:[0-9]{1,5})?$", origins)))
    stop("Configure exact HTTP or HTTPS origins without paths.")
  # Browsers omit the scheme's default port from both Host and Origin.
  origins <- sub("^(http://.+):0*80$", "\\1", origins)
  origins <- sub("^(https://.+):0*443$", "\\1", origins)
  list(origins = tolower(origins), hosts = tolower(sub("^https?://", "", origins)))
}

trusted_request <- function(req, settings) {
  host <- req$HTTP_HOST
  origin <- req$HTTP_ORIGIN
  if (!scalar_text(host) || !tolower(host) %in% settings$hosts) return(FALSE)
  if (is.null(origin)) return(TRUE)
  # A second allowed address does not authorize cross-origin requests between them.
  scalar_text(origin) && tolower(origin) %in% settings$origins &&
    sub("^https?://", "", tolower(origin)) == tolower(host)
}

http_reply <- function(status, body = "", mime = "text/plain; charset=utf-8", headers = list()) {
  shiny::httpResponse(status=as.integer(status),content_type=mime,content=body,
                      headers=c(list(`Cache-Control`="no-store"),headers))
}

rpc_reply <- function(id, result = NULL, code = NULL, message = NULL, status = 200L) {
  value <- list(jsonrpc = "2.0", id = id)
  if (is.null(code)) value$result <- result else value$error <- list(code = code, message = message)
  http_reply(status, json(value), "application/json")
}

schema_object <- function(properties = object(), required = character()) {
  s <- list(type = "object", properties = properties, additionalProperties = FALSE)
  if (length(required)) s$required <- as.list(required)
  s
}

cultr_error <- function(code, message, field = NULL, details = NULL) {
  stop(structure(list(message = message, call = NULL, code = code, field = field, details = details),
                 class = c("cultr_error", "error", "condition")))
}

tool_result <- function(value, error = FALSE) {
  list(content = list(list(type = "text", text = json(value))),
       structuredContent = value, isError = error)
}

mcp_dispatch <- function(req, catalog, invoke) {
  if (!identical(req$REQUEST_METHOD, "POST"))
    return(http_reply(405, headers = list(Allow = "POST")))
  if (!grepl("^application/json([[:space:]]*;|$)", tolower(req$CONTENT_TYPE %||% "")))
    return(http_reply(415, "Expected application/json."))
  accept <- tolower(req$HTTP_ACCEPT %||% "")
  if (!grepl("application/json", accept, fixed = TRUE) || !grepl("text/event-stream", accept, fixed = TRUE))
    return(http_reply(406, "Accept application/json and text/event-stream."))
  revision <- req$HTTP_MCP_PROTOCOL_VERSION
  if (!is.null(revision) && !identical(revision, mcp_version))
    return(http_reply(400, "Unsupported MCP protocol version."))
  bytes <- req$rook.input$read(body_limit + 1L)
  if (length(bytes) > body_limit) return(http_reply(413, "Request too large."))
  msg <- tryCatch(decode(rawToChar(bytes)), error = function(e) NULL)
  if (!is_object(msg) || !identical(msg$jsonrpc, "2.0") || !scalar_text(msg$method))
    return(rpc_reply(NULL, code = -32600L, message = "Invalid JSON-RPC request.", status = 400L))
  if (!"id" %in% names(msg)) {
    if (startsWith(msg$method, "notifications/")) return(http_reply(202))
    return(http_reply(400, "Request ID required."))
  }
  id <- msg$id
  if (!(scalar_text(id) || (is.numeric(id) && length(id) == 1L && is.finite(id))))
    return(rpc_reply(NULL, code = -32600L, message = "Invalid request ID.", status = 400L))
  params <- msg$params %||% object()
  if (!is_object(params)) return(rpc_reply(id, code = -32602L, message = "Invalid parameters."))
  if (msg$method == "initialize") {
    return(rpc_reply(id, list(protocolVersion = mcp_version, capabilities = list(tools = object()),
                              serverInfo = list(name = "cultr", version = cultr_version))))
  }
  if (msg$method == "ping") return(rpc_reply(id, object()))
  if (msg$method == "tools/list") return(rpc_reply(id, list(tools = unname(catalog))))
  if (msg$method != "tools/call")
    return(rpc_reply(id, code = -32601L, message = "Unknown method."))
  if (!scalar_text(params$name) || !params$name %in% names(catalog))
    return(rpc_reply(id, code = -32602L, message = "Unknown tool."))
  args <- params$arguments %||% object()
  value <- tryCatch({
    if (!is_object(args)) cultr_error("VALIDATION_ERROR", "Expected an argument object.", "arguments")
    tool_result(invoke(params$name, args, req$HTTP_USER_AGENT %||% "MCP client"))
  }, cultr_error = function(e) {
    reply <- list(schema_version = 1L, code = e$code, field = e$field, message = e$message)
    reply$details <- e$details
    tool_result(reply, TRUE)
  }, error = function(e) {
    message("Cultr tool failure: ", conditionMessage(e))
    tool_result(list(schema_version = 1L, code = "INTERNAL_ERROR", message = "Operation failed."), TRUE)
  })
  rpc_reply(id, value)
}

mcp_catalog <- function(access=Sys.getenv("CULTR_MCP_ACCESS","full")) {
  switch(access,full=catalog,read=read_catalog,off=NULL,
         stop("CULTR_MCP_ACCESS must be full, read or off."))
}

with_mcp <- function(app, catalog, invoke, settings = authority_settings()) {
  options(shiny.maxRequestSize = body_limit, shiny.sanitize.errors = TRUE)
  original <- app$httpHandler
  app$httpHandler <- function(req) {
    if (!trusted_request(req, settings)) return(http_reply(403, "Untrusted Host or Origin."))
    if (identical(req$PATH_INFO, "/mcp")) {
      if (is.null(catalog)) return(http_reply(404,"Not found."))
      return(mcp_dispatch(req, catalog, invoke))
    }
    response <- original(req)
    if (inherits(response, "httpResponse")) {
      response$headers[["Cache-Control"]] <- "no-store"
      response$headers[["Content-Security-Policy"]] <- "frame-ancestors 'self'"
    }
    response
  }
  app
}
