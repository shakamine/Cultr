# Shiny Server opens a new WebSocket to the worker without the browser's headers.
# Issue a one-use ticket on an HTTP POST that still has the original Host and Origin.
browser_tickets <- function(db) {
  pending <- numeric()
  issue <- function() {
    now <- as.numeric(Sys.time())
    pending <<- tail(pending[pending > now], 127L)
    key <- new_id(db)
    pending[[key]] <<- now + 60
    key
  }
  consume <- function(key) {
    if (!scalar_text(key) || !key %in% names(pending)) return(FALSE)
    expires <- pending[[key]]
    pending <<- pending[names(pending) != key]
    expires > as.numeric(Sys.time())
  }
  list(issue = issue, consume = consume)
}

ticket_response <- function(req, settings, issue) {
  if (!identical(req$REQUEST_METHOD, "POST")) return(http_reply(405, headers = list(Allow = "POST")))
  origin <- req$HTTP_ORIGIN
  if (!trusted_request(req, settings) || !scalar_text(origin) ||
      tolower(sub("^https?://", "", origin)) != tolower(req$HTTP_HOST))
    return(http_reply(403, "A same-origin request is required."))
  http_reply(200, json(list(ticket = issue())), "application/json")
}

trusted_socket <- function(req, settings, worker_port = Sys.getenv("SHINY_PORT"),
                           secret = getOption("shiny.sharedSecret")) {
  if (trusted_request(req, settings)) return(TRUE)
  # Only the private, shared-secret-protected Shiny Server TCP worker hop qualifies.
  scalar_text(secret) && nzchar(secret) && identical(req$HTTP_SHINY_SHARED_SECRET, secret) &&
    identical(req$REMOTE_ADDR, "127.0.0.1") && grepl("^[0-9]{1,5}$", worker_port) &&
    identical(req$HTTP_HOST, paste0("127.0.0.1:", worker_port)) && is.null(req$HTTP_ORIGIN)
}
