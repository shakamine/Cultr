# Server configuration only. Never derive paths or retention from a request.
ai_log_runtime <- function(directory=Sys.getenv("CULTR_AI_LOG_DIR"),
                           days=Sys.getenv("CULTR_AI_LOG_DAYS","30")) {
  if (!nzchar(trimws(directory))) return(NULL)
  directory <- path.expand(directory)
  valid <- dir.exists(directory) && file.access(directory,2)==0L &&
    grepl("^[1-9][0-9]*$",days) && is.finite(suppressWarnings(as.integer(days)))
  if (valid) {
    directory <- normalizePath(directory,winslash="/")
    public <- normalizePath(c("www","src/assets"),winslash="/",mustWork=FALSE)
    valid <- !any(startsWith(paste0(tolower(directory),"/"),paste0(tolower(public),"/")))
  }
  if (!valid) {
    message("Ask Cultr logging disabled. Check CULTR_AI_LOG_DIR and CULTR_AI_LOG_DAYS.")
    return(NULL)
  }
  days <- as.integer(days)
  expire <- function(today=as.Date(Sys.time(),tz="UTC")) {
    files <- list.files(directory,pattern="^cultr-ask-[0-9]{4}-[0-9]{2}-[0-9]{2}\\.jsonl$")
    dates <- as.Date(substr(files,11,20),format="%Y-%m-%d")
    paths <- file.path(directory,files[!is.na(dates) & dates<=today-days])
    for (path in paths) {
      if (utils::file_test("-f",path) && !utils::file_test("-L",path) && !suppressWarnings(file.remove(path)))
        message("Could not expire an Ask Cultr log file.")
    }
  }
  write <- function(entry) {
    # One UTF-8 JSON line per exchange, even for multiline questions or replies.
    path <- file.path(directory,paste0("cultr-ask-",substr(entry$recorded_at,1,10),".jsonl"))
    if (utils::file_test("-L",path)) stop("Invalid log file.")
    con <- file(path,open="ab")
    on.exit(close(con))
    writeLines(enc2utf8(json(entry)),con,useBytes=TRUE)
  }
  list(expire=expire,write=write)
}

# A single worker timer also expires logs while Ask Cultr is idle.
ai_log_schedule <- function(log) {
  next_run <- NULL
  clean <- function() {
    tryCatch(log$expire(),error=function(e) message("Could not expire Ask Cultr logs."))
    next_run <<- later::later(clean,86400)
  }
  clean()
  shiny::onStop(function() next_run())
}

# Each search records its own size and the budget left after the whole round.
ai_log_search <- function(call,result,model,round,remaining) {
  list(model=model,round=round,tool=call$name,arguments=call$args,count=result$count,
       chars=nchar(result$content),remaining_chars=remaining,
       reduced=result$reduced,next_offset=result$next_offset,
       error_type=result$error_type,error=if (result$incomplete) result$error,field=result$field)
}

# Record the selected model before dispatch so canceled calls remain visible.
ai_log_attempt <- function(job,model,effort,fallback,reason) {
  if (!is.null(reason)) {
    change <- list(from=job$entry$model,to=model,reason=reason)
    job$entry$switches <- c(job$entry$switches,list(change))
  }
  job$entry$model <- model
  job$entry$fallback <- fallback
  index <- length(job$entry$requests)+1L
  started <- proc.time()[["elapsed"]]
  job$entry$requests[[index]] <- list(model=model,effort=if (nzchar(effort)) effort else "default")
  function(result) {
    job$entry$requests[[index]]$elapsed_ms <- ai_elapsed_ms(started)
    job$entry$requests[[index]]$usage <- result$usage
  }
}
