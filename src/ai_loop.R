# Only this subset of an assistant message may be replayed to a model.
ai_read_call <- function(call) {
  malformed <- function() invalid("ai","The model returned an invalid search request. Try another model.")
  if (!is_object(call) || !identical(call[["type"]],"function")) malformed()
  id <- call[["id"]]
  fn <- call[["function"]]
  if (!scalar_text(id) || !nzchar(trimws(id)) || nchar(id)>200L ||
      grepl("[[:cntrl:]]",id) || !is_object(fn)) malformed()
  name <- fn[["name"]]
  text <- fn[["arguments"]]
  if (!ai_tool_allowed(name) && !identical(name,"request_form"))
    invalid("ai","The requested action was blocked. Ask Cultr can read records and Help or prepare a form. Only you can save.")
  if (!scalar_text(text) || nchar(text)>4096L) malformed()
  args <- tryCatch(decode(text),error=function(e) malformed())
  if (!is_object(args)) malformed()
  # Compare parsed arguments, independent of whitespace and object key order.
  ordered <- function(x) if (is_object(x)) x[order(names(x))] else x
  args <- ordered(args)
  if (is_object(args[["fields"]])) args$fields <- ordered(args$fields)
  list(id=id,name=name,args=args,key=paste(name,json(args)),
       wire=list(id=id,type="function",`function`=list(name=name,arguments=text)))
}

# Open only for one batch. No connection or read transaction spans an HTTP call.
ai_read_batch <- function(path,calls,remaining) {
  db <- NULL
  if (any(ai_values(calls,"name")!="get_cultr_help")) {
    db <- DBI::dbConnect(RSQLite::SQLite(),path.expand(path),flags=RSQLite::SQLITE_RO)
    on.exit(DBI::dbDisconnect(db))
    check_database_format(db)
  }
  results <- vector("list",length(calls))
  for (i in seq_along(calls)) {
    call <- calls[[i]]
    # Leave room for a valid error object for every outstanding tool call.
    budget <- remaining-32L*(length(calls)-i)
    results[[i]] <- ai_tool_result(db,call$name,call$args,min(8000L,budget))
    remaining <- remaining-nchar(results[[i]]$content)
  }
  list(results=results,remaining=remaining)
}

# A later read may fix an invalid field or request a smaller page. It must
# still cover the failed request, not just another group or another domain.
ai_pending_reads <- function(pending,calls,results) {
  failed <- vapply(results,`[[`,TRUE,"incomplete")
  for (call in calls[!failed]) {
    pending <- Filter(function(old) {
      if (call$name!=old$name) return(TRUE)
      keys <- setdiff(names(old$args),c("limit",old$field))
      if (is.null(old$field) && !setequal(keys,setdiff(names(call$args),"limit"))) return(TRUE)
      !identical(old$args[keys],call$args[keys])
    },pending)
  }
  # A successful sibling in the same batch is not a retry.
  for (i in which(failed)) {
    pending[[length(pending)+1L]] <- list(name=calls[[i]]$name,args=calls[[i]]$args,field=results[[i]]$field)
  }
  pending
}

# Keep row numbers and column names for this question, not the record contents.
ai_track_pages <- function(pages,calls,results) {
  for (i in seq_along(calls)) {
    result <- results[[i]]
    page <- result$page_key
    if (is.null(page)) next
    offset <- calls[[i]]$args$offset %||% 0L
    page$read <- offset+seq_len(result$count)
    if (result$reduced) page$omitted <- seq.int(offset+result$count+1L,result$end_offset)
    pages[[length(pages)+1L]] <- page
  }
  pages
}

# Pages can arrive out of order. A wider read covers a narrower one, never the reverse.
ai_unchecked_pages <- function(pages) {
  for (page in pages) {
    if (!length(page$omitted)) next
    missing <- page$omitted
    for (other in pages) {
      if (identical(page$query,other$query) && all(page$fields %in% other$fields))
        missing <- setdiff(missing,other$read)
    }
    if (length(missing)) return(TRUE)
  }
  FALSE
}

# A broad search may return many candidates for an answer about one group.
# Narrow the verified references, never resolve a model-supplied label to an ID.
ai_answer_references <- function(refs,answer) {
  if (length(refs)<=1L) return(refs)
  text <- paste0(" ",tolower(answer)," ")
  tokens <- strsplit(text,"[^a-z0-9_-]+")[[1L]]
  cited <- ai_values(refs,"group_id") %in% tokens
  labels <- tolower(ai_values(refs,"label"))
  matches <- lapply(unique(labels),function(label) {
    pos <- gregexpr(label,text,fixed=TRUE)[[1L]]
    if (pos[1L]<0L) return(NULL)
    after <- pos+nchar(label)
    beside <- paste0(substring(text,pos-1L,pos-1L),substring(text,after,after))
    ok <- !grepl("[a-z0-9_-]",beside)
    if (any(ok)) data.frame(label=label,start=pos[ok],end=after[ok])
  })
  hits <- do.call(rbind,matches)
  if (is.null(hits)) return(head(refs[cited],8L))
  # At the same start, consider "H11 [abcd1234]" before "H11". An occurrence
  # contained in an earlier match adds no new label. Keep separate mentions.
  hits <- hits[order(hits$start,-hits$end),]
  distinct <- !duplicated(cummax(hits$end))
  # Full IDs take priority and disambiguate reused labels before the link limit.
  other <- setdiff(hits$label[distinct],labels[cited])
  head(c(refs[cited],refs[labels %in% other]),8L)
}

ai_elapsed_ms <- function(started) round((proc.time()[["elapsed"]]-started)*1000)

# One question per session. Only the final answer, its context and verified
# group and Help references leave this controller for the browser.
ai_assistant <- function(client,settings,reply,path=database_path(),zone=display_zone(),
                         current=function() TRUE,rounds=5L,calls=12L,chars=24000L,log=NULL,
                         prepare_form=NULL) {
  active <- NULL
  busy <- function() !is.null(active)
  finish <- function(status="canceled",answer=NULL,detail=NULL) {
    if (!busy()) return()
    job <- active
    active <<- NULL
    if (is.function(job$timer)) job$timer()
    client$cancel()
    job$elapsed_ms <- ai_elapsed_ms(job$started)
    # A declined external request has not been sent to the model.
    if (!is.null(job$entry$model)) {
      entry <- c(job$entry,list(recorded_at=utc_now(),elapsed_ms=job$elapsed_ms,
                               status=status,answer=answer,message=detail))
      tryCatch(suppressWarnings(log$write(entry)),error=function(e)
        message("Could not write an Ask Cultr log. Check the server log directory."))
    }
  }
  cancel <- function() finish()
  emit <- function(type,...) if (current()) reply(list(type=type,...))
  fail <- function(e) {
    detail <- if (inherits(e,"cultr_error")) e$message else
      "Could not finish the search. Check the connection and try again."
    finish("error",detail=detail)
    emit("error",message=detail)
  }
  ask <- function(a) {
    s <- settings()
    ai_check_revision(s$revision,a$revision)
    page <- ai_context_page(a$page)
    question <- a$question
    messages <- ai_context(question,page,a$history,zone,unsaved_form=a[["unsaved_form"]])
    job <- new.env(parent=emptyenv())
    active <<- job
    on_attempt <- if (!is.null(log)) function(model,effort,fallback,reason) {
      if (is.null(job$entry)) job$entry <- list(
        cultr_version=cultr_version,
        chat_id=if (ai_context_id(a$chat_id)) a$chat_id,
        started_at=utc_now(),question=question,searches=list())
      ai_log_attempt(job,model,effort,fallback,reason)
    }
    seen <- character()
    references <- list()
    help_topics <- character()
    pending <- list()
    pages <- list()
    unchecked <- function() length(pending)>0L || ai_unchecked_pages(pages)
    remaining <- chars
    steps <- 0L
    problem <- NULL
    final <- FALSE
    tools <- ai_tools()
    # Waiting for the user to approve external access costs no search time.
    start <- function(token=NULL) {
      job$started <- proc.time()[["elapsed"]]
      job$timer <- later::later(function() {
        if (identical(active,job)) {
          finish("timeout")
          emit("error",message="Search timed out. Try a narrower question or increase Question timeout in AI settings.")
        }
      },s$timeout_seconds)
      request(token)
    }
    request <- function(token=NULL) {
      client$send(s,a$selection,messages,tools=if (!final) tools,confirm=token,
                  confirm_external=a[["confirm_external"]],on_attempt=on_attempt,done=function(r) {
        if (identical(active,job)) tryCatch(receive(r),error=fail)
      })
    }
    summarize <- function(reason) {
      final <<- TRUE
      problem <<- reason
      messages <<- c(messages,list(list(role="user",content=paste(reason,
        "Give a short answer from verified results only. Explain what remains unchecked."))))
      request()
    }
    receive <- function(r) {
      if (!is.null(r$confirm)) {
        job$timer()
        job$timer <- NULL
        job$confirm <- function(token) {
          if (!identical(token,r$confirm)) invalid("ai","The confirmation expired. Ask the question again.")
          ai_check_revision(settings()$revision,s$revision)
          job$confirm <- NULL
          start(token)
        }
        return(emit("confirm",token=r$confirm,message=r$message))
      }
      if (!isTRUE(r$ok)) invalid("ai",r$error)
      batch <- r$message$tool_calls
      proposal <- NULL
      batch <- lapply(batch,ai_read_call)
      if ("request_form" %in% ai_values(batch,"name")) {
        if (unchecked()) invalid("ai","Some records remain unchecked. Specify the group or narrow the search.")
        if (length(batch)!=1L || final || is.null(prepare_form) ||
            isTRUE(r$finish_reason %in% c("length","content_filter")))
          invalid("ai","Ask for one form at a time after checking the target.")
        args <- validate_fields(batch[[1]]$args,ai_form_tool$inputSchema)
        if (!is.null(args$day)) calendar_date(args$day,"Date")
        # Plans can carry a filter (group_ids) as well as the current form's group_id.
        target <- page[["group_id"]]
        filtered <- page[["group_ids"]]
        if (is.null(target) && identical(page$name,"plans") && length(filtered)==1L)
          target <- filtered[[1]]
        if (!is.null(args$group_id) && !args$group_id %in% c(target,ai_values(references,"group_id")))
          invalid("ai","I could not verify the selected group. Specify its label.")
        if (identical(args$source,"current_group")) {
          if (is.null(target) || (!is.null(args$group_id) && args$group_id!=target))
            invalid("ai","Select the source group or specify its label.")
          args$group_id <- target
        } else if (!args$operation %in% plan_starts && is.null(args$group_label) && is.null(args$group_id)) {
          if (is.null(target) && length(filtered)>1L) invalid("ai","Several groups are selected. Specify the group label.")
          args$group_id <- target
        }
        # A model may omit the origin. Show even a sole stock before leaving a group's page.
        if (identical(args$source,"stock") && !is.null(target) &&
            is.null(args$group_id) && is.null(args$group_label) && is.null(args$stock_label))
          args$intent <- "offer"
        proposal <- prepare_form(args)
      }
      if (!length(batch) || !is.null(proposal)) {
        # A failed read never proves that the group has no records.
        if (length(pending) && length(pending)==length(seen))
          invalid("ai","Search failed. Cultr could not verify the answer. Try a narrower question.")
        answer <- proposal$title %||% r$message$content
        if (!scalar_text(answer) || !nzchar(trimws(answer))) invalid("ai","The model returned no answer.")
        warnings <- c(problem,
          if (unchecked()) "Some requested information could not be checked.",
          if (identical(r$finish_reason,"length")) "The model reached its output limit.",
          if (identical(r$finish_reason,"content_filter")) "The provider filtered part of the answer.")
        if (nchar(answer)>6000L) {
          answer <- paste0(substr(answer,1L,5999L),"…")
          warnings <- c(warnings,"The answer was shortened.")
        }
        partial <- length(warnings)>0L
        detail <- if (partial) paste(warnings,collapse=" ")
        finish(if (partial) "partial" else "answer",answer,detail)
        return(emit("answer",answer=answer,question=question,page=page,elapsed_ms=job$elapsed_ms,
          references=if (is.null(proposal)) ai_answer_references(references,answer),proposal=proposal,
          help_topics=as.list(help_topics),
          partial=partial,message=detail,selection=r$selection,used=r$used,
          fallback=r$fallback,remaining=r$remaining))
      }
      if (final) invalid("ai",problem)
      if (length(seen)+length(batch)>calls)
        return(summarize("Search limit reached. Additional queries were not run."))
      if (remaining<32L*length(batch))
        return(summarize("Result limit reached. Further records were not checked."))
      if (anyDuplicated(ai_values(batch,"id"))) invalid("ai","The model returned duplicate search IDs.")
      keys <- ai_values(batch,"key")
      if (anyDuplicated(c(seen,keys)))
        return(summarize("The model repeated a search. No further queries were run."))
      seen <<- c(seen,keys)
      steps <<- steps+1L
      read <- ai_read_batch(path,batch,remaining)
      remaining <<- read$remaining
      results <- read$results
      if (!is.null(job$entry)) {
        searches <- Map(ai_log_search,batch,results,job$entry$model,steps,remaining)
        job$entry$searches <- c(job$entry$searches,searches)
      }
      pending <<- ai_pending_reads(pending,batch,results)
      pages <<- ai_track_pages(pages,batch,results)
      assistant <- list(role="assistant",content=NULL,tool_calls=lapply(batch,`[[`,"wire"))
      replies <- Map(function(call,result) list(role="tool",tool_call_id=call$id,
                                                content=result$content),batch,results)
      messages <<- c(messages,list(assistant),replies)
      for (result in results) {
        if (!is.null(result$help_id)) help_topics <<- union(help_topics,result$help_id)
        refs <- c(result$references,references)
        references <<- refs[!duplicated(ai_values(refs,"group_id"))]
      }
      if (remaining<256L) return(summarize("Result limit reached. Further records were not checked."))
      if (steps>=rounds || length(seen)>=calls)
        return(summarize("Search limit reached. Further matches were not checked."))
      request()
    }
    start()
  }
  handle <- function(a) {
    if (!is_object(a) || !scalar_text(a$op)) return(emit("error",message="Choose a question action."))
    if (a$op=="cancel") {
      cancel()
      return(emit("canceled"))
    }
    if (a$op=="ask" && !busy() && !client$busy()) return(tryCatch(ask(a),error=fail))
    if (a$op=="confirm" && is.function(active$confirm))
      return(tryCatch(active$confirm(a$token),error=fail))
    emit("error",message=if (busy() || client$busy()) "Wait for the current request or cancel it first."
         else "The request expired. Ask the question again.")
  }
  list(handle=handle,cancel=cancel,busy=busy)
}
