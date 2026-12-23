# Only server configuration can supply a URL, a credential or a trust boundary.
# Shared inference preferences survive a culture DB restore.
ai_efforts <- c("none","minimal","low","medium","high","xhigh","max")
ai_default_timeout <- 90L

ai_text <- function(value,field,max=80L,optional=FALSE) {
  if (optional && (is.null(value) || identical(value,""))) return("")
  if (!scalar_text(value) || !nzchar(trimws(value)) || nchar(value)>max ||
      grepl(single_line_separators,value))
    invalid("ai",sprintf("Enter %s on one line (up to %d characters).",field,max))
  trimws(value)
}

ai_id <- function(x) {
  if (!scalar_text(x) || !grepl("^[a-zA-Z0-9][a-zA-Z0-9._-]{0,79}$",x))
    invalid("ai","Invalid AI settings ID. Reopen AI settings.")
  x
}

ai_values <- function(rows,key) vapply(rows,`[[`,"",key,USE.NAMES=FALSE)

ai_model_allowed <- function(endpoint,model)
  is.null(endpoint$allowed_models) || model %in% endpoint$allowed_models

ai_connections <- function(path) {
  entries <- decode(paste(readLines(path,encoding="UTF-8",warn=FALSE),collapse="\n"))$connections
  if (!is.list(entries) || !length(entries) || !is.null(names(entries)))
    invalid("ai","Provide a list of AI connections.")
  endpoints <- lapply(entries,function(x) {
    if (!is_object(x) || length(setdiff(names(x),c("id","label","external","base_url","key_env","allowed_models"))) ||
        !is.logical(x$external) || length(x$external)!=1L || is.na(x$external))
      invalid("ai","Check the server connection fields.")
    url <- sub("/+$","",ai_text(x$base_url,"a base URL",2048L))
    if (!grepl("^https?://[^/?#@[:space:]]+(/[^?#[:space:]]*)?$",url))
      invalid("ai","Use an HTTP or HTTPS base URL without credentials, query or fragment.")
    key <- NULL
    if (!is.null(x$key_env)) {
      if (!scalar_text(x$key_env) || !grepl("^[a-zA-Z_][a-zA-Z0-9_]*$",x$key_env))
        invalid("ai","Check the API key environment variable name.")
      key <- Sys.getenv(x$key_env)
      if (!nzchar(trimws(key)) || grepl("[[:cntrl:]]",key)) invalid("ai","Check the server API key.")
    }
    allowed <- NULL
    if ("allowed_models" %in% names(x)) {
      ids <- x$allowed_models
      if (!is.list(ids) || !length(ids) || !is.null(names(ids)))
        invalid("ai","Provide a nonempty list of allowed model IDs.")
      allowed <- vapply(ids,ai_text,"",field="an allowed model ID",max=160L)
      if (anyDuplicated(allowed)) invalid("ai","Use distinct allowed model IDs.")
    }
    list(id=ai_id(x$id),label=ai_text(x$label,"a connection name"),external=x$external,
         base_url=url,api_key=key,allowed_models=allowed)
  })
  names(endpoints) <- ai_values(endpoints,"id")
  if (anyDuplicated(names(endpoints)) || anyDuplicated(tolower(ai_values(endpoints,"label"))))
    invalid("ai","Use distinct connection IDs and names.")
  endpoints
}

ai_runtime <- function(path=Sys.getenv("CULTR_AI_CONFIG"),db_path=database_path()) {
  if (!nzchar(path)) return(NULL)
  # A broken optional configuration must not take down the logbook or print secrets.
  tryCatch({
    endpoints <- ai_connections(path.expand(path))
    list(endpoints=endpoints,path=paste0(path.expand(db_path),".ai.sqlite"))
  },error=function(e) {
    message("AI disabled. Check CULTR_AI_CONFIG, connection fields and API key environment variables.")
    NULL
  })
}

ai_defaults <- function() {
  profiles <- lapply(c("Quick","Standard","Deep"),function(name)
    list(id=tolower(name),label=name,primary="",fallback=""))
  list(models=list(),profiles=profiles,default="",minutes=15L,timeout_seconds=ai_default_timeout,revision=0L)
}

ai_validate_settings <- function(x,connections) {
  if (!is.list(x$models) || !is.null(names(x$models)) ||
      !is.list(x$profiles) || !is.null(names(x$profiles)))
    invalid("ai","Reopen AI settings and check the model and profile lists.")
  models <- lapply(x$models,function(m) {
    if (!is_object(m) || !scalar_text(m$connection) || !m$connection %in% names(connections))
      invalid("ai","Choose an available connection for each model.")
    model <- ai_text(m$model,"a model ID",160L)
    if (!ai_model_allowed(connections[[m$connection]],model))
      invalid("ai","This model is not allowed on the selected connection.")
    effort <- m[["effort"]] %||% ""
    if (!scalar_text(effort) || !effort %in% c("",ai_efforts))
      invalid("ai","Choose a listed reasoning effort or Default.")
    list(id=ai_id(m$id),label=ai_text(m$label,"a model name"),connection=m$connection,
         model=model,effort=effort)
  })
  ids <- ai_values(models,"id")
  profiles <- lapply(x$profiles,function(p) {
    if (!is_object(p)) invalid("ai","Check the profile settings.")
    primary <- ai_text(p$primary,"a primary model",optional=TRUE)
    fallback <- ai_text(p$fallback,"a fallback model",optional=TRUE)
    if (!all(c(primary,fallback) %in% c("",ids))) invalid("ai","Choose an available model.")
    if (nzchar(fallback) && (!nzchar(primary) || fallback==primary))
      invalid("ai","Choose a primary model and a different fallback.")
    list(id=ai_id(p$id),label=ai_text(p$label,"a profile name"),primary=primary,fallback=fallback)
  })
  pids <- ai_values(profiles,"id")
  if (anyDuplicated(c(ids,pids))) invalid("ai","Duplicate ID. Reopen AI settings.")
  if (anyDuplicated(tolower(ai_values(models,"label"))) ||
      anyDuplicated(tolower(ai_values(profiles,"label"))))
    invalid("ai","Give each model and each profile a distinct name.")
  default <- ai_text(x$default,"a default profile",optional=TRUE)
  if (nzchar(default) && !default %in% pids[nzchar(ai_values(profiles,"primary"))])
    invalid("ai","Select a configured default profile or leave it blank.")
  minutes <- x$minutes
  if (!is.numeric(minutes) || length(minutes)!=1L || !is.finite(minutes) ||
      minutes!=floor(minutes) || minutes<1 || minutes>1440)
    invalid("ai","Enter a whole number of minutes from 1 to 1440.")
  timeout <- x[["timeout_seconds"]] %||% ai_default_timeout
  if (!is.numeric(timeout) || length(timeout)!=1L || !is.finite(timeout) ||
      timeout!=floor(timeout) || timeout<10 || timeout>600)
    invalid("ai","Enter a question timeout of 10 to 600 whole seconds.")
  list(models=models,profiles=profiles,default=default,minutes=as.integer(minutes),
       timeout_seconds=as.integer(timeout))
}

ai_check_revision <- function(current,revision) {
  if (!is.numeric(revision) || !isTRUE(revision==current))
    invalid("ai","AI settings changed. Reopen AI settings before continuing.")
}

ai_settings <- function(runtime,save=NULL) {
  db <- DBI::dbConnect(RSQLite::SQLite(),runtime$path)
  on.exit(DBI::dbDisconnect(db))
  execute(db,"CREATE TABLE IF NOT EXISTS preferences (id INTEGER PRIMARY KEY CHECK(id=1), data TEXT NOT NULL)")
  read <- function() {
    row <- query(db,"SELECT data FROM preferences WHERE id=1")
    if (!nrow(row)) return(ai_defaults())
    stored <- decode(row$data)
    stored$timeout_seconds <- stored$timeout_seconds %||% ai_default_timeout
    stored
  }
  if (is.null(save)) return(read())
  value <- ai_validate_settings(save,runtime$endpoints)
  write_transaction(db,{
    current <- read()
    ai_check_revision(current$revision,save$revision)
    value$revision <- current$revision+1L
    execute(db,"INSERT OR REPLACE INTO preferences VALUES (1,?)",json(value))
    value
  })
}

ai_public_settings <- function(runtime,settings) {
  settings$connections <- unname(lapply(runtime$endpoints,function(endpoint) {
    connection <- endpoint[c("id","label","external")]
    if (!is.null(endpoint$allowed_models)) connection$allowed_models <- as.list(endpoint$allowed_models)
    connection
  }))
  settings
}
