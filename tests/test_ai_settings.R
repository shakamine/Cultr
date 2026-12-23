source("src/load.R")

test_ai_settings <- function() {
  directory <- tempfile("ai-")
  dir.create(directory)
  on.exit(unlink(directory,recursive=TRUE))
  db <- file.path(directory,"records.sqlite")
  config <- file.path(directory,"test.json")
  name <- "CULTR_TEST_MODEL_KEY"
  previous <- Sys.getenv(name,unset=NA)
  on.exit(if (is.na(previous)) Sys.unsetenv(name) else Sys.setenv(CULTR_TEST_MODEL_KEY=previous),add=TRUE)
  Sys.setenv(CULTR_TEST_MODEL_KEY="test-server-secret")
  local <- list(id="local",label="Local",external=FALSE,base_url="http://127.0.0.1:1234/v1/")
  cloud <- list(id="cloud",label="Remote",external=TRUE,base_url="https://test.invalid/v1",key_env=name)
  configure <- function(...) writeLines(json(list(connections=list(...))),config)
  stopifnot(is.null(ai_runtime("",db)))
  configure(local,local)
  stopifnot(is.null(suppressMessages(ai_runtime(config,db))))
  configure(local,cloud)
  runtime <- ai_runtime(config,db)
  read <- function() ai_settings(runtime)
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  s <- read()
  stopifnot(!file.exists(db),s$revision==0L,s$minutes==15L,s$timeout_seconds==90L,
    identical(ai_values(s$profiles,"label"),c("Quick","Standard","Deep")),
    identical(runtime$endpoints$local$base_url,"http://127.0.0.1:1234/v1"))
  s$models <- list(list(id="m1",label="First",connection="local",model="one"),
                   list(id="m2",label="Second",connection="cloud",model="two"))
  s$profiles[[1]]$primary <- "m1"
  s$profiles[[1]]$fallback <- "m2"
  s$profiles[[2]]$primary <- "m1"
  s$default <- "quick"
  # A 6.2 settings file has neither a timeout nor per-model efforts.
  s$timeout_seconds <- NULL
  store <- DBI::dbConnect(RSQLite::SQLite(),runtime$path)
  execute(store,"INSERT INTO preferences VALUES (1,?)",json(s))
  DBI::dbDisconnect(store)
  s <- read()
  stopifnot(s$timeout_seconds==90L,is.null(s$models[[1]]$effort))
  for (value in list(9,601,60.5,"60",FALSE)) reject(ai_settings(runtime,within(s,{timeout_seconds <- value})))
  bad <- s
  bad$models[[1]]$effort <- "unlisted"
  reject(ai_settings(runtime,bad))
  s$timeout_seconds <- 180L
  s$models[[1]]$effort <- "low"
  s$models[[1]]$base_url <- "https://untrusted.invalid"
  settings <- ai_settings(runtime,s)
  stopifnot(identical(read(),settings),settings$revision==1L,!file.exists(db),
    is.null(settings$models[[1]]$base_url),
    !grepl("127.0.0.1|test.invalid|secret|key_env|api_key",json(ai_public_settings(runtime,settings))))
  reject(ai_settings(runtime,s))
  reject(ai_settings(runtime,within(settings,{ minutes <- 0 })))
  reject(ai_settings(runtime,within(settings,{ profiles[[1]]$primary <- "m2" })))
  reject(ai_settings(runtime,within(settings,{ models[[1]]$connection <- "missing" })))
  reject(ai_settings(runtime,within(settings,{ models[[2]]$label <- "first" })))
  reject(ai_settings(runtime,within(settings,{ default <- "deep" })))
  stopifnot(identical(settings,read()))

  clock <- 1000
  current <- TRUE
  calls <- character()
  ready <- NULL
  stopped <- FALSE
  result <- NULL
  sent <- NULL
  mock <- function(endpoint,model,messages,tools,done,timeout,effort) {
    stopifnot(effort==if (model=="one") "low" else "",timeout %in% c(120,180))
    calls <<- c(calls,model %||% "list")
    sent <<- messages
    ready <<- done
    function() stopped <<- TRUE
  }
  client <- ai_client(runtime,function() current,mock,function() clock)
  receive <- function(x) result <<- x
  ask <- function(selection="",...) {
    result <<- NULL
    client$send(settings,selection,list(list(role="user",content="test")),receive,...)
    invisible(NULL)
  }
  transient <- list(ok=FALSE,transient=TRUE)
  success <- list(ok=TRUE)
  reject(ask("deep"))
  reject(ask("unknown"))
  ask()
  stopifnot(!is.null(result$confirm),!length(calls))
  ask(confirm="wrong")
  token <- result$confirm
  stopifnot(!is.null(token),!length(calls))
  ask(confirm=token)
  ready(transient)
  ready(success)
  stopifnot(identical(calls,c("one","two")),result$fallback,result$remaining==15)
  clock <- clock+800
  ask()
  ready(success)
  stopifnot(tail(calls,1)=="two",result$remaining==2)
  # A response arriving after expiry must not extend the original deadline.
  ask()
  clock <- clock+100
  ready(success)
  stopifnot(result$remaining==0L)
  ask("standard")
  ready(transient)
  stopifnot(!result$ok,tail(calls,1)=="one",!result$fallback)
  ask("m1")
  ready(success)
  stopifnot(!result$fallback)
  ask()
  ready(list(ok=FALSE,transient=FALSE))
  stopifnot(!result$ok,tail(calls,1)=="one",!result$fallback)
  ask()
  ready(transient)
  ready(success)
  ask(retry=TRUE)
  ready(success)
  stopifnot(!result$fallback,result$remaining==0L,tail(calls,1)=="one")

  ask()
  previous_request <- ready
  reject(ask("m1"))
  client$cancel()
  ask()
  previous_request(transient)
  stopifnot(stopped,is.null(result),tail(calls,1)=="one")
  current <- FALSE
  ready(transient)
  stopifnot(is.null(result),tail(calls,1)=="one")
  current <- TRUE
  settings$profiles[[2]]$primary <- "m2"
  settings <- ai_settings(runtime,settings)
  client$send(settings,"standard",NULL,receive)
  token <- result$confirm
  stopifnot(!is.null(token),grepl("connection tests",result$message))
  client$send(settings,"standard",NULL,receive,confirm=token)
  ready(success)
  stopifnot(result$ok)
  client$send(settings,"standard",NULL,receive)
  ready(list(ok=TRUE,message=list(content="O"),finish_reason="length"))
  stopifnot(!result$ok)
  ask("standard")
  stopifnot(!is.null(result$confirm),identical(settings,read()))
  ask()
  stopifnot(!is.null(result$confirm))
  client$cancel()

  # Skipping confirmation on a question covers its fallback but grants no consent.
  client <- ai_client(runtime,transport=mock)
  calls <- character()
  ask("m2",confirm_external=FALSE)
  stopifnot(is.null(result),identical(calls,"two"))
  ready(success)
  ask(confirm_external=FALSE)
  stopifnot(is.null(result),tail(calls,1)=="one")
  ready(transient)
  ready(success)
  stopifnot(result$fallback,identical(calls,c("two","one","two")))
  before <- calls
  client$send(settings,"",NULL,receive,confirm_external=FALSE)
  stopifnot(!is.null(result$confirm),grepl("connection tests",result$message),identical(calls,before))
  client$cancel()
  for (flag in list(NULL,TRUE,"false",0,NA,c(FALSE,FALSE))) {
    ask(confirm_external=flag)
    stopifnot(!is.null(result$confirm),identical(calls,before))
    client$cancel()
  }

  # A synthetic lookup never runs the real read tools, even for a valid tool name.
  probe <- function(selection="m1",...) {
    result <<- NULL
    client$send(settings,selection,NULL,receive,search=TRUE,...)
  }
  lookup <- list(id="sample",type="function",
    `function`=list(name="list_cultures",arguments=json(list(search="DEMO-1"))))
  request <- function(...) ready(list(ok=TRUE,message=list(tool_calls=list(...))))
  reply <- function(text,reason="stop") ready(list(ok=TRUE,message=list(content=text),finish_reason=reason))
  code <- function() decode(sent[[3]]$content)$code
  unexpected <- lookup
  unexpected[["function"]]$name <- "get_culture_history"
  malformed <- lookup
  malformed[["function"]]$arguments <- "{"
  wrong <- lookup
  wrong[["function"]]$arguments <- json(list(search="other"))
  for (batch in list(list(unexpected),list(malformed),list(wrong),list(lookup,lookup))) {
    probe()
    do.call(request,batch)
    stopifnot(identical(result$ok,FALSE),!client$busy(),length(sent)==1L)
  }
  probe()
  reply("Some private text")
  stopifnot(!result$ok,!grepl("private",result$error))
  probe()
  request(lookup)
  reply("Wrong code")
  stopifnot(!result$ok)
  probe()
  request(lookup)
  reply(code(),"length")
  stopifnot(!result$ok)
  probe()
  request(lookup)
  request(lookup)
  stopifnot(!result$ok,!client$busy())
  probe()
  request(lookup)
  client$cancel()
  reply(code())
  stopifnot(is.null(result),!client$busy())

  # If the second leg fails transiently, restart with a fresh prompt on the fallback.
  client <- ai_client(runtime,transport=mock)
  probe("quick",confirm_external=FALSE)
  token <- result$confirm
  stopifnot(!is.null(token),grepl("search tests",result$message))
  probe("quick",confirm=token)
  request(lookup)
  stopifnot(length(sent)==3L,sent[[3]]$tool_call_id=="sample")
  ready(transient)
  stopifnot(length(sent)==1L,tail(calls,1)=="two")
  request(lookup)
  reply(code())
  stopifnot(result$ok,result$fallback,result$used=="Second",!file.exists(db))
  ask("quick")
  stopifnot(!is.null(result$confirm))
  client$cancel()

  local$allowed_models <- list("one")
  cloud$allowed_models <- list("other")
  configure(local,cloud)
  restricted <- ai_runtime(config,db)
  stopifnot(identical(ai_public_settings(restricted,settings)$connections[[1]]$allowed_models,list("one")))
  reject(ai_settings(restricted,settings))
  client <- ai_client(restricted,transport=function(endpoint,model,messages,tools,done,...) {
    stopifnot(is.null(model))
    ready <<- done
    function() NULL
  })
  client$list_models("local",receive)
  ready(list(ok=TRUE,models=list("one","two","cloud-model")))
  stopifnot(identical(result$models,list("one")))
  reject(probe("m2"))
  reject(probe("quick"))
  local$allowed_models <- "one"
  configure(local,cloud)
  stopifnot(is.null(suppressMessages(ai_runtime(config,db))))
  cat("PASS: AI configuration, shared preferences, external consent, fallback clock and cancellation.\n")
}
test_ai_settings()
