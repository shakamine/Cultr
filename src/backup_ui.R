# Backup controls are mounted only after the browser ticket has been consumed.
backup_button <- function(id,label,primary=FALSE,...) {
  tags$button(id=paste0("backup_",id),type="button",
    class=if (primary) "btn btn-primary" else "btn btn-default",label,...)
}

backup_page <- function() {
  stat <- function(id,label) div(tags$dt(label),tags$dd(id=paste0("backup_",id),"—"))
  number <- function(id,value,label) tags$input(id=paste0("backup_",id),type="number",
    value=value,min=1,step=1,required="required",class="form-control",'aria-label'=label)
  tagList(
    tags$section(id="backup_page",hidden="hidden",'aria-labelledby'="backup_title",
      div(class="toolbar",tags$h1(id="backup_title",tabindex="-1","Backup & restore"),
          backup_button("back","Back to Cultures")),
      div(id="backup_problem",hidden="hidden",role="alert",tags$span(id="backup_reason"),
          backup_button("retry","Retry now")),
      div(id="backup_message",role="status",tabindex="-1"),
      tags$dl(class="backup-stats panel-box",'aria-label'="Backup status",
        stat("last","Last successful backup"),stat("next","Next eligible backup"),stat("size","Storage used for backups")),
      div(class="backup-tools",
        tags$section(class="panel-box",
          div(class="section-head",tags$h2("Automatic backup"),
            tags$label(class="backup-switch",tags$input(id="backup_enabled",type="checkbox",checked="checked"),
              tags$span(id="backup_enabled_text","Enabled"))),
          div(class="backup-settings",
            div(tags$label('for'="backup_interval","Every"),
              div(class="backup-period",number("interval",7,"Interval"),
                tags$select(id="backup_unit",class="form-control",'aria-label'="Interval unit",
                  tags$option(value="days","Days"),tags$option(value="weeks","Weeks")))),
            div(tags$label('for'="backup_keep","Keep latest"),number("keep",10,"Keep latest")),
            backup_button("save","Save settings")),
          tags$p("Checks for changes when you open Cultr. Manual and safety backups are kept until deleted.")),
        tags$section(class="panel-box",
          tags$h2("Manual backup"),
          div(class="backup-manual",
            div(tags$label('for'="backup_note","Note ",tags$small("(optional)")),
                tags$input(id="backup_note",type="text",class="form-control",
                           placeholder="e.g. Before data cleanup",maxlength=500)),
            backup_button("now","Back up now",TRUE)))),
      tags$section(class="panel-box backup-list",
        div(class="section-head",tags$h2("Backup history ",tags$span(id="backup_count")),
            fileInput("backup_upload",NULL,accept=".sqlite",buttonLabel="Restore from file")),
        div(id="backup_history")),
      tags$section(class="panel-box backup-reset",
        div(tags$h2("Reset current data"),
          tags$p("Replace the entire database for everyone. Existing backups and backup settings stay in place.")),
        div(class="actions",backup_button("reset_demo","Load demo data"),
            backup_button("reset_empty","Start empty"))),
      tags$dialog(id="backup_dialog",'aria-labelledby'="backup_action",
        tags$h2(id="backup_action"),div(id="backup_comparison"),
        tags$p(id="backup_notice"),
        tags$footer(backup_button("cancel","Cancel"),backup_button("confirm","Confirm",TRUE)))),
    tags$dialog(id="backup_reload",'aria-labelledby'="backup_reload_title",
      tags$h2(id="backup_reload_title","Database restored"),
      tags$p("Another tab replaced the current data. Reload to continue. Unsaved input will be lost."),
      backup_button("reload_now","Reload Cultr",TRUE)))
}

# One synchronous Shiny worker serves both channels. Keep the backup store
# outside the application database, opening it on the first browser visit.
backup_runtime <- function() {
  state <- new.env(parent=emptyenv())
  state$restoring <- FALSE
  state$clients <- list()
  state
}

require_current_session <- function(session) {
  current <- session$userData$backup_current
  if (!is.null(current)) req(current())
}

backup_finish_restore <- function(runtime,initiator,reset=NULL) {
  clients <- runtime$clients
  runtime$clients <- list()
  for (client in clients) {
    try(client$sendCustomMessage("cultr-restored",list(reload=identical(client$token,initiator$token),reset=reset)),
        silent=TRUE)
    try(client$close(),silent=TRUE)
  }
}

backup_view <- function(store,zone) {
  rows <- backup_history(store)
  state <- backup_status(store)
  due <- backup_next(state)
  stamp <- function(x) if (!is.null(x)) local_time(x,zone)
  items <- lapply(rows,function(r) list(id=r$id,kind=r$kind,created=stamp(r$created_at),
                                       note=r$note,size=r$size))
  list(settings=state[c("enabled","interval","unit","keep")],last=stamp(state$last_success),
       due=if (!is.null(due)) stamp(utc_now(due)),items=unname(items),error=store$error)
}

backup_upload_path <- function(upload) {
  if (!is.data.frame(upload) || nrow(upload)!=1L || !scalar_text(upload$datapath) ||
      !scalar_text(upload$name) || !grepl("[.]sqlite$",upload$name,ignore.case=TRUE))
    invalid("backup","Choose a Cultr .sqlite backup.")
  path <- normalizePath(upload$datapath,winslash="/",mustWork=TRUE)
  if (!startsWith(path,paste0(normalizePath(tempdir(),winslash="/"),"/")))
    invalid("backup","Select the file again.")
  path
}

# A hosted app can have a working Shiny connection but no usable HTTP
# download route. Send small text frames on that same session as a fallback.
backup_send_parts <- function(session,path) {
  stream <- file(path,"rb")
  on.exit(close(stream))
  repeat {
    part <- readBin(stream,"raw",n=192L*1024L)
    if (!length(part)) break
    session$sendCustomMessage("cultr-backup-part",jsonlite::base64_enc(part))
  }
}

mount_backups <- function(input,session,db,zone,runtime) {
  if (is.null(runtime$store)) runtime$store <- backup_store(db)
  store <- runtime$store
  token <- session$token
  runtime$clients[[token]] <- session
  session$onSessionEnded(function() runtime$clients[[token]] <- NULL)
  session$userData$backup_current <- function()
    !runtime$restoring && !is.null(runtime$clients[[token]])
  pending <- NULL
  send <- function(...) session$sendCustomMessage("cultr-backup",list(...))
  notify <- function(changed=TRUE) {
    for (client in runtime$clients) {
      if (!client$isClosed())
        client$sendCustomMessage("cultr-backup-state",list(error=store$error %||% "",
          refresh=changed && !identical(client$token,token)))
    }
  }
  created <- backup_visit(store)
  notify(!is.null(created))

  # The browser can confirm only the exact preview held by this session.
  offer <- function(kind,title,id=NULL,preview=NULL) {
    key <- new_id(db)
    pending <<- list(key=key,kind=kind,title=title,id=id,preview=preview)
    describe <- function(x) {
      x$latest <- if (is.null(x$latest)) "None" else local_time(x$latest,zone)
      x
    }
    send(offer=list(kind=kind,title=title,key=key,reset=preview$reset,demo_day=preview$demo_day,
                    current=if (!is.null(preview)) describe(preview$current),
                    target=if (!is.null(preview)) describe(preview$target)))
  }
  run <- function(expr) {
    require_current_session(session)
    tryCatch(force(expr),
      error=function(e) {
        if (inherits(e,"cultr_error")) msg <- e$message else {
          message("Backup action failed: ",conditionMessage(e))
          msg <- "Could not complete this backup action. Check the file and available storage."
        }
        notify(FALSE)
        send(error=msg)
      })
  }
  observeEvent(input$backup_upload, {
    run({
      pending <<- NULL
      upload <- input$backup_upload
      path <- backup_upload_path(upload)
      offer("restore",basename(upload$name),preview=backup_preview(store,path))
    })
  })
  observeEvent(input$backup_request, {
    run({
      a <- input$backup_request
      if (!is_object(a) || !scalar_text(a$op)) invalid("backup","Invalid backup action.")
      if (a$op=="view") {
        send(view=backup_view(store,zone))
        return()
      }
      if (a$op=="cancel") {
        pending <<- NULL
        return()
      }
      if (a$op=="reset") {
        pending <<- NULL
        preview <- backup_preview(store,reset=a$target)
        title <- if (preview$reset=="demo") "Reset to demo data" else "Reset to empty"
        offer("reset",title,preview=preview)
        return()
      }
      if (a$op %in% c("download","restore","delete")) {
        id <- a$id
        if (!scalar_text(id)) invalid("backup","Select a backup.")
        path <- backup_path(store,id)
        row <- backup_catalog(store,function(catalog)
          records(query(catalog,"SELECT kind,created_at,note,CAST(size AS REAL) AS size FROM history WHERE id=?",id))[[1]])
        if (a$op=="download") {
          if (!isTRUE(file.size(path)==row$size))
            invalid("backup","This backup is incomplete. Choose another backup.")
          name <- paste0("Cultr-",gsub("[-:]","",row$created_at),"-",substr(id,1,6),".sqlite")
          download <- list(id=id,name=name,size=row$size)
          if (isTRUE(a$via_session)) {
            backup_send_parts(session,path)
          } else {
            download$url <- session$registerDownload(paste0("backup_",id),name,
              "application/octet-stream",function(file) {
                require_current_session(session)
                if (!file.copy(backup_path(store,id),file,overwrite=TRUE)) stop("Download failed.")
              })
          }
          send(download=download)
        } else {
          type <- switch(row$kind,manual="Manual",automatic="Automatic",
                         before_restore="Before restore",before_reset="Before reset")
          title <- paste(c(type,local_time(row$created_at,zone),row$note),collapse=" · ")
          offer(a$op,title,id,if (a$op=="restore") backup_preview(store,path))
        }
        return()
      }
      message <- switch(a$op,
        save={
          backup_configure(store,a$enabled,a$interval,a$unit,a$keep)
          "Backup settings saved."
        },
        create={
          backup_create(store,"manual",checked_text(a$note,"note",500L))
          "Manual backup saved."
        },
        retry={
          backup_create(store,"automatic")
          "Backup saved."
        },
        confirm={
          choice <- pending
          pending <<- NULL
          if (is.null(choice) || !identical(a$key,choice$key))
            invalid("backup","The preview expired. Review your choice again.")
          if (choice$kind=="reset") {
            # Issue a new, single-use key for the same comparison. Repeating
            # the first confirmation can never authorize the replacement.
            offer("reset_final",choice$title,preview=choice$preview)
            return()
          }
          if (choice$kind %in% c("restore","reset_final")) {
            runtime$restoring <- TRUE
            tryCatch({
              backup_restore(store,choice$preview)
              backup_finish_restore(runtime,session,choice$preview$reset)
            },finally=runtime$restoring <- FALSE)
            return()
          }
          backup_delete(store,choice$id)
          "Backup deleted."
        },
        invalid("backup","Unknown backup action."))
      notify()
      send(view=backup_view(store,zone),message=message)
    })
  })
}
