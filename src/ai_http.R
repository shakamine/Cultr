# Only return our own error text. Provider responses and curl diagnostics may
# include credentials, server addresses or parts of the request.
ai_http_error <- function(error, transient = FALSE) {
  list(ok = FALSE, transient = transient, error = error)
}

ai_http_failure <- function(reason) {
  if (inherits(reason, "curl_error_filesize_exceeded"))
    return(ai_http_error("The model response exceeded 4 MiB. Try a smaller request."))
  if (inherits(reason, "curl_error_operation_timedout"))
    return(ai_http_error("The model service timed out. Try again.", TRUE))
  network <- c("couldnt_resolve_host", "couldnt_resolve_proxy", "couldnt_connect",
               "recv_error", "send_error", "got_nothing", "partial_file", "http2", "http2_stream")
  if (inherits(reason, paste0("curl_error_", network)))
    return(ai_http_error("Could not reach the model service. Check the connection and try again.", TRUE))
  ai_http_error("The connection failed. Check the endpoint URL and certificate.")
}

# Usage is optional. Never copy arbitrary provider metadata into the log.
ai_token_counts <- function(usage) {
  if (!is_object(usage)) return(NULL)
  counts <- list()
  add <- function(source,key) {
    if (!is_object(source)) return()
    n <- source[[key]]
    if (is.numeric(n) && length(n)==1L && is.finite(n) && n>=0 && n==floor(n))
      counts[[key]] <<- n
  }
  for (key in c("prompt_tokens","completion_tokens","total_tokens")) add(usage,key)
  add(usage[["prompt_tokens_details"]],"cached_tokens")
  add(usage[["completion_tokens_details"]],"reasoning_tokens")
  if (length(counts)) counts
}

ai_http_response <- function(response, discovery, effort="", tools=FALSE) {
  status <- response$status_code
  body <- tryCatch({
    text <- rawToChar(response$content)
    Encoding(text) <- "UTF-8"
    decode(text)
  }, error = function(e) NULL)
  error <- if (is_object(body)) body[["error"]]
  code <- if (is_object(error)) error[["code"]] %||% error[["type"]]
  if (!scalar_text(code)) code <- ""
  if (status %in% c(401, 403, 407) || code %in% c("invalid_api_key", "authentication_error"))
    return(ai_http_error("Access denied. Check the server credentials and model permissions."))
  if (status == 413 || code == "context_length_exceeded")
    return(ai_http_error("The request is too large. Try a shorter question."))
  if (status == 404 || code == "model_not_found")
    return(ai_http_error("Check the endpoint URL and selected model."))
  if (code == "insufficient_quota")
    return(ai_http_error("Check the quota for this endpoint."))
  if (status == 429)
    return(ai_http_error("The model service reached its rate limit. Try again later.", TRUE))
  if (status %in% c(408, 500, 502, 503, 504, 529))
    return(ai_http_error("The model service is unavailable. Try again later.", TRUE))
  if (!discovery && status %in% c(400,422)) {
    # Match known parameter names locally. Never echo provider messages.
    fields <- if (is_object(error)) error[c("param","message","code")] else list(error)
    hint <- tolower(paste(Filter(scalar_text,fields),collapse=" "))
    reasoning <- grepl("reasoning[._ ]effort",hint)
    if (tools && (reasoning || grepl("tools|tool_choice|function.calling|tool.call",hint)))
      return(ai_http_error(paste("The model rejected this search configuration.",
        "Try None or Default for reasoning effort, or a model with function calling.")))
    if (reasoning || nzchar(effort))
      return(ai_http_error("Request rejected. Check the model ID or try Default for reasoning effort."))
  }
  if (status != 200)
    return(ai_http_error("The request was rejected. Check the endpoint and model settings."))

  invalid <- ai_http_error("Unexpected response. Check that the endpoint supports the OpenAI API.")
  if (!is_object(body) || !is.null(error)) return(invalid)
  if (discovery) {
    models <- body[["data"]]
    if (!is.list(models) || !is.null(names(models))) return(invalid)
    ids <- lapply(models, function(m) if (is_object(m)) m[["id"]])
    if (!all(vapply(ids, function(id) scalar_text(id) && nzchar(trimws(id)), logical(1))))
      return(invalid)
    return(list(ok = TRUE, models = unique(ids)))
  }

  choices <- body[["choices"]]
  if (!is.list(choices) || !is.null(names(choices)) || !length(choices) || !is_object(choices[[1]]))
    return(invalid)
  choice <- choices[[1]]
  finish_reason <- choice[["finish_reason"]]
  msg <- choice[["message"]]
  if (!is_object(msg) || !identical(msg[["role"]], "assistant")) return(invalid)
  content <- msg[["content"]]
  calls <- msg[["tool_calls"]]
  if (!is.null(content) && !scalar_text(content)) return(invalid)
  if (!is.null(calls) && (!is.list(calls) || !is.null(names(calls)) ||
                          !all(vapply(calls, is_object, logical(1))))) return(invalid)
  empty <- is.null(content) || !nzchar(trimws(content))
  if (!is.null(finish_reason)) {
    if (!scalar_text(finish_reason)) return(invalid)
    if (finish_reason %in% c("length", "content_filter")) {
      # A truncated call can still contain valid JSON. Reject the entire batch.
      if (length(calls))
        return(ai_http_error("The model's search request was interrupted. Cultr skipped that search."))
      if (empty)
        return(ai_http_error("The model stopped before returning an answer. Try a narrower question."))
    } else if (!finish_reason %in% c("stop", "tool_calls")) return(invalid)
  }
  if (!length(calls) && empty) return(invalid)
  message <- list(role = "assistant", content = content)
  if (length(calls)) message$tool_calls <- calls
  list(ok = TRUE, message = message, finish_reason = finish_reason,
       usage = ai_token_counts(body[["usage"]]))
}

ai_http <- function(endpoint, model = NULL, messages = NULL, tools = NULL, done, timeout = 60, effort = "") {
  force(done)
  discovery <- is.null(model)
  active <- TRUE
  result <- NULL
  handle <- tryCatch({
    base <- sub("/+$", "", endpoint$base_url)
    stopifnot(scalar_text(base), grepl("^https?://", base), is.finite(timeout), timeout > 0)
    h <- curl::new_handle(followlocation = FALSE, disallow_username_in_url = TRUE,
                          timeout_ms = ceiling(timeout * 1000), maxfilesize = 4 * 1024^2)
    # A gateway can run on loopback and still send prompts to an external model.
    if (!isTRUE(endpoint$external) ||
        grepl("^https?://(localhost|127[.]0[.]0[.]1|\\[::1\\])(:|/|$)", base, ignore.case = TRUE))
      curl::handle_setopt(h, noproxy = "*")
    headers <- list(Accept = "application/json")
    key <- endpoint$api_key
    if (!is.null(key) && nzchar(key)) {
      stopifnot(scalar_text(key), !grepl("[[:cntrl:]]", key))
      headers$Authorization <- paste("Bearer", key)
    }
    if (!discovery) {
      body <- list(model = model, messages = messages)
      if (nzchar(effort)) body$reasoning_effort <- effort
      if (!is.null(tools)) body$tools <- tools
      headers[["Content-Type"]] <- "application/json"
      curl::handle_setopt(h, postfields = charToRaw(enc2utf8(json(body))))
    }
    curl::handle_setheaders(h, .list = headers)
    url <- paste0(base, if (discovery) "/models" else "/chat/completions")
    pool <- curl::new_pool()
    curl::curl_fetch_multi(url, pool = pool, handle = h,
      done = function(response) result <<- ai_http_response(response, discovery, effort, !is.null(tools)),
      fail = function(reason) result <<- ai_http_failure(reason))
  }, error = function(e) NULL)

  # A private pool keeps each session's callbacks and cancellation independent.
  # Give Shiny and MCP control between polls, even for a stalled connection.
  poll <- function() {
    if (!active) return()
    if (!is.null(handle)) {
      pending <- tryCatch(curl::multi_run(pool = pool, timeout = 0)$pending, error = function(e) {
        curl::multi_cancel(handle)
        0L
      })
      if (pending > 0) return(later::later(poll, 0.02))
    }
    active <<- FALSE
    done(result %||% ai_http_error("Could not complete the request. Check the endpoint settings."))
  }
  later::later(poll)
  function() {
    if (!active) return()
    active <<- FALSE
    if (!is.null(handle)) curl::multi_cancel(handle)
    invisible(NULL)
  }
}
