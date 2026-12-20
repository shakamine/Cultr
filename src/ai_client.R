# One client per browser session. The model choice may be a shared profile
# or a single model. A manual choice never borrows a profile's fallback.
ai_route <- function(settings,selection,connections) {
  if (identical(selection,"")) selection <- settings$default
  if (!scalar_text(selection) || !nzchar(selection)) invalid("ai","Choose a profile or model.")
  model <- function(id) {
    i <- match(id,ai_values(settings$models,"id"))
    if (is.na(i)) invalid("ai","Choose a configured model.")
    m <- settings$models[[i]]
    if (!m$connection %in% connections) invalid("ai","The model's connection is unavailable.")
    m
  }
  i <- match(selection,ai_values(settings$profiles,"id"))
  profile <- if (!is.na(i)) settings$profiles[[i]]
  primary <- model(profile$primary %||% selection)
  fallback <- if (!is.null(profile) && nzchar(profile$fallback)) model(profile$fallback)
  list(selection=selection,primary=primary,fallback=fallback,
       key=paste(settings$revision,selection,sep="/"),minutes=settings$minutes)
}

ai_client <- function(runtime,current=function() TRUE,transport=ai_http,now=function() as.numeric(Sys.time())) {
  endpoints <- runtime$endpoints
  active <- NULL
  pending <- NULL
  approved <- character()
  until <- list()

  cancel <- function() {
    pending <<- NULL
    request <- active
    active <<- NULL
    if (is.function(request$stop)) request$stop()
    invisible(NULL)
  }
  start <- function() {
    if (!is.null(active)) invalid("ai","Wait for the current request or cancel it first.")
    active <<- new.env(parent=emptyenv())
    active
  }
  # The ticket also guards against a late response after Cancel or Restore.
  call <- function(endpoint,model=NULL,messages=NULL,tools=NULL,done) {
    ticket <- start()
    ticket$stop <- tryCatch(transport(endpoint,model,messages,tools,done=function(result) {
      if (!identical(active,ticket)) return()
      active <<- NULL
      if (current()) done(result)
    }),error=function(e) {
      active <<- NULL
      invalid("ai","Could not start the request. Check the server connection.")
    })
    invisible(NULL)
  }
  list_models <- function(connection,done) {
    if (!scalar_text(connection) || !connection %in% names(endpoints))
      invalid("ai","Choose an available connection.")
    call(endpoints[[connection]],done=done)
  }
  send <- function(settings,selection,messages,done,tools=NULL,retry=FALSE,confirm=NULL,
                   confirm_external=TRUE,on_attempt=NULL) {
    route <- ai_route(settings,selection,names(endpoints))
    key <- route$key
    # A connection test can never authorize a later question about the logbook.
    test <- is.null(messages)
    if (test) messages <- list(list(role="user",content="Reply with OK."))
    consent <- paste(if (test) "test" else "question",key)
    # Consent covers the entire route, even when only its fallback is external.
    # Tests always require separate consent. A settings edit invalidates both.
    needs_consent <- test || !isFALSE(confirm_external)
    destinations <- unique(c(route$primary$connection,route$fallback$connection))
    external <- Filter(function(x) x$external,endpoints[destinations])
    if (needs_consent && length(external) && !consent %in% approved) {
      if (!identical(pending$consent,consent) || !identical(pending$token,confirm)) {
        pending <<- list(consent=consent,token=digest::digest(runif(4)))
        return(done(list(confirm=pending$token,message=sprintf(
          "Allow %s to reach %s outside your local environment for this session?",
          if (test) "connection tests" else "questions and relevant records",
          paste(ai_values(external,"label"),collapse=", ")))))
      }
      approved <<- c(approved,consent)
      pending <<- NULL
    }
    expires <- function() until[[key]] %||% 0
    if (retry) until[[key]] <<- NULL
    attempt <- function(fallback,primary_failure=NULL) {
      target <- if (fallback) route$fallback else route$primary
      if (!is.null(on_attempt)) on_attempt(target$model,fallback,primary_failure$error)
      call(endpoints[[target$connection]],target$model,messages,tools,done=function(result) {
        if (!fallback && isTRUE(result$transient) && !is.null(route$fallback))
          return(attempt(TRUE,primary_failure=result))
        if (!is.null(primary_failure) && result$ok) until[[key]] <<- now()+route$minutes*60
        result$selection <- route$selection
        result$used <- target$label
        result$fallback <- fallback
        result$remaining <- max(0,ceiling((expires()-now())/60))
        done(result)
      })
    }
    attempt(expires()>now())
  }
  list(list_models=list_models,send=send,cancel=cancel,
       busy=function() !is.null(active) || !is.null(pending))
}

mount_ai <- function(input,session,runtime,backups) {
  session$userData$ai_enabled <- TRUE
  current <- function() !session$isClosed() && session$userData$backup_current()
  client <- ai_client(runtime,current)
  assistant <- ai_assistant(client,function() ai_settings(runtime),
    function(result) session$sendCustomMessage("cultr-answer",result),current=current,log=runtime$log)
  session$onSessionEnded(function() {
    assistant$cancel()
    client$cancel()
  })
  observeEvent(input$ai_question,{
    require_current_session(session)
    assistant$handle(input$ai_question)
  })
  send <- function(type,...) session$sendCustomMessage("cultr-ai",list(type=type,...))
  fail <- function(message) send("error",message=message)
  observeEvent(input$ai_action,{
    require_current_session(session)
    a <- input$ai_action
    tryCatch({
      if (!is_object(a) || !scalar_text(a$op)) invalid("ai","Choose an AI settings action.")
      if (assistant$busy() && a$op %in% c("test","list","cancel"))
        invalid("ai","Wait for the current question or cancel it first.")
      switch(a$op,
        load=send("settings",settings=ai_public_settings(runtime,ai_settings(runtime))),
        save={
          settings <- ai_settings(runtime,a)
          send("saved",settings=ai_public_settings(runtime,settings))
          for (other in backups$clients) {
            if (!other$isClosed() && !identical(other$token,session$token))
              other$sendCustomMessage("cultr-ai",list(type="changed"))
          }
        },
        list=client$list_models(a$connection,function(r) {
          if (!r$ok) return(fail(r$error))
          send("models",connection=a$connection,models=unname(as.list(r$models)))
        }),
        test={
          settings <- ai_settings(runtime)
          ai_check_revision(settings$revision,a$revision)
          # Never forward browser text or logbook records in a connection test.
          client$send(settings,a$selection,messages=NULL,
            retry=isTRUE(a$retry),confirm=a$confirm,done=function(r) {
              if (!is.null(r$confirm)) return(send("confirm",message=r$message,token=r$confirm))
              message <- if (r$ok) paste0("Connected to ",r$used,if (r$fallback) " (fallback)." else ".")
                         else paste0(r$used,": ",r$error)
              send("result",ok=r$ok,message=message,selection=r$selection,
                   fallback=r$fallback,remaining=r$remaining)
            })
        },
        cancel={client$cancel();send("canceled")},
        invalid("ai","Unknown AI settings action."))
    },error=function(e) fail(if (inherits(e,"cultr_error")) e$message else
      "Could not access AI settings. Check the server configuration and storage permissions."))
  })
}
