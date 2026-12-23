source("src/load.R")

# Run the model stub on the same event loop as the client. A blocking HTTP
# call would prevent even the first request from completing.
test_ai_http <- function() {
  reply <- function(body, status = 200L, headers = list())
    list(status = status, headers = c(list("Content-Type" = "application/json"), headers),
         body = charToRaw(enc2utf8(json(body))))
  message <- list(role = "assistant", content = "Synthetic reply \u03b2")
  success <- reply(list(choices = list(list(message = message))))
  response <- reply(list(data = list(list(id = "one"), list(id = "two"))))
  received <- list()
  hold <- FALSE
  release <- NULL
  serve <- function(req) {
    text <- rawToChar(req$rook.input$read())
    Encoding(text) <- "UTF-8"
    received[[length(received) + 1L]] <<- list(method = req$REQUEST_METHOD, path = req$PATH_INFO,
      auth = req$HTTP_AUTHORIZATION, type = req$CONTENT_TYPE, body = text)
    if (hold) return(promises::promise(function(resolve, reject) release <<- resolve))
    response
  }
  port <- httpuv::randomPort()
  server <- httpuv::startServer("127.0.0.1", port, list(call = serve))
  on.exit(server$stop())
  base <- paste0("http://127.0.0.1:", port, "/v1/")
  endpoint <- list(base_url = base, api_key = "synthetic-secret")
  messages <- list(list(role = "user", content = "Test \u03b1"))
  wait_for <- function(ready) {
    deadline <- Sys.time() + 5
    while (!ready()) {
      if (Sys.time() > deadline) stop("Loopback request did not finish.")
      later::run_now(0.05)
    }
  }
  request <- function(model = "one", tools = NULL, connection = endpoint, timeout = 3, effort = "") {
    result <- NULL
    cancel <- ai_http(connection, model, messages, tools, function(value) result <<- value, timeout,effort)
    stopifnot(is.function(cancel), is.null(result))
    wait_for(function() !is.null(result))
    cancel()
    result
  }

  found <- request(NULL)
  get <- received[[1]]
  stopifnot(found$ok, identical(found$models, list("one", "two")), get$method == "GET",
            get$path == "/v1/models", get$auth == "Bearer synthetic-secret", get$body == "")
  response <- success
  chat <- request(connection = list(base_url = base))
  post <- received[[2]]
  stopifnot(chat$ok, identical(chat$message, message), is.null(chat$finish_reason), post$method == "POST",
            post$path == "/v1/chat/completions", is.null(post$auth), post$type == "application/json",
            identical(decode(post$body), list(model = "one", messages = messages)))

  tools <- list(list(type = "function", `function` = list(name = "search_records")))
  call <- list(id = "call_1", type = "function", `function` = list(name = "search_records", arguments = "{}"))
  tool_message <- list(role = "assistant", content = NULL, tool_calls = list(call))
  response <- reply(list(choices = list(list(message = tool_message))))
  chat <- request(tools = tools)
  stopifnot(chat$ok, identical(chat$message, tool_message), received[[3]]$auth == get$auth,
            identical(decode(received[[3]]$body)$tools, tools))
  response <- reply(list(choices=list(list(message=message)),usage=list(
    prompt_tokens=9, completion_tokens=7, total_tokens=16,
    completion_tokens_details=list(reasoning_tokens=4,other="synthetic-secret"),
    prompt_tokens_details=list(cached_tokens=0), extra="synthetic-secret")))
  for (effort in ai_efforts) {
    chat <- request(tools=tools,effort=effort)
    post <- decode(received[[length(received)]]$body)
    stopifnot(chat$ok,identical(post$reasoning_effort,effort),chat$usage$reasoning_tokens==4,
              chat$usage$cached_tokens==0,chat$usage$total_tokens==16,!grepl("synthetic-secret",json(chat)))
  }
  stopifnot(is.null(ai_token_counts(list(prompt_tokens="secret",completion_tokens=-1,
    total_tokens=1.5,completion_tokens_details="secret"))))
  response <- reply(list(error=list(param="reasoning_effort",message="synthetic-secret")),400L)
  issue <- request(effort="high")
  stopifnot(!issue$ok,!issue$transient,grepl("Default",issue$error),!grepl("secret",json(issue)))
  issue <- request(effort="high",tools=tools)
  stopifnot(!issue$ok,!issue$transient,grepl("function calling",issue$error),!grepl("secret",json(issue)))

  completion <- function(message, reason)
    reply(list(choices = list(list(message = message, finish_reason = reason))))
  response <- completion(message, "stop")
  chat <- request()
  stopifnot(chat$ok, identical(chat$message, message), identical(chat$finish_reason, "stop"))
  response <- completion(tool_message, "tool_calls")
  chat <- request(tools = tools)
  stopifnot(chat$ok, identical(chat$message, tool_message), identical(chat$finish_reason, "tool_calls"))

  for (reason in c("length", "content_filter")) {
    response <- completion(message, reason)
    chat <- request()
    stopifnot(chat$ok, identical(chat$message, message), identical(chat$finish_reason, reason))
    for (content in list(NULL, "  ")) {
      response <- completion(list(role = "assistant", content = content), reason)
      error <- request()
      stopifnot(!error$ok, !error$transient, grepl("before returning an answer", error$error))
    }
    for (interrupted in list(tool_message, c(message, list(tool_calls = list(call))))) {
      response <- completion(interrupted, reason)
      error <- request(tools = tools)
      stopifnot(!error$ok, !error$transient, is.null(error$message), grepl("skipped", error$error))
    }
  }
  for (reason in list("synthetic-secret", list("stop"))) {
    response <- completion(tool_message, reason)
    error <- request(tools = tools)
    stopifnot(!error$ok, !error$transient, !grepl("synthetic-secret", json(error)))
  }

  for (status in c(400L, 401L, 403L, 404L, 408L, 413L, 429L, 500L, 502L, 503L, 504L)) {
    response <- reply(list(error = list(message = "synthetic-secret")), status)
    error <- request()
    stopifnot(!error$ok, !grepl("synthetic-secret", json(error)),
              identical(error$transient, status %in% c(408, 429, 500, 502, 503, 504)))
  }
  for (code in c("invalid_api_key", "context_length_exceeded", "model_not_found", "insufficient_quota")) {
    response <- reply(list(error = list(code = code)), 429L)
    error <- request()
    stopifnot(!error$ok, !error$transient)
  }
  response <- reply(list(data = list(list(id = 123))))
  stopifnot(!request(NULL)$ok)
  response <- reply(list(choices = list(list(message = list(role = "user", content = "echo")))))
  stopifnot(!request()$ok)
  response <- reply(list(choices = list(list(message = list(role = "assistant", tool_calls = list("bad"))))))
  stopifnot(!request()$ok)
  response$body <- "invalid JSON synthetic-secret"
  error <- request()
  stopifnot(!error$ok, !error$transient, !grepl("synthetic-secret", json(error)))

  prior <- length(received)
  response <- reply(list(), 307L, list(Location = "/elsewhere"))
  error <- request()
  stopifnot(!error$ok, !error$transient, length(received) == prior + 1L)
  bad <- request(connection = list(base_url = base, api_key = "synthetic-secret\r\nX-Extra: value"))
  stopifnot(!bad$ok, !bad$transient, length(received) == prior + 1L)
  stopifnot(ai_http_failure(structure("offline", class = "curl_error_couldnt_connect"))$transient,
            !ai_http_failure(structure("bad URL", class = "curl_error_url_malformat"))$transient)

  # A second session can finish during a delayed reply. Cancel the first
  # after the server receives it, then let the server send the late answer.
  hold <- TRUE
  response <- success
  late <- NULL
  cancel <- ai_http(endpoint, "slow", messages, done = function(x) late <<- x)
  wait_for(function() is.function(release))
  hold <- FALSE
  stopifnot(request()$ok, is.null(late))
  cancel()
  cancel()
  release(success)
  stopifnot(request()$ok, is.null(late))

  hold <- TRUE
  release <- NULL
  timed <- request(timeout = 0.25)
  stopifnot(!timed$ok, timed$transient, grepl("timed out", timed$error))
  if (!is.null(release)) release(success)
  hold <- FALSE
  stopifnot(request()$ok, is.null(late))
}
test_ai_http()
