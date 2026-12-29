history_plan_controls <- function() {
  tagList(
    tags$button(type="button",class="btn btn-default history-plan-toggle",`aria-pressed`="false",
      culture_icon("plan",inline=TRUE),"Reuse in Plans"),
    div(class="history-plan-actions",
      div(class="history-selection",
        tags$span(class="history-selection-count",role="status","0 selected"),
        tags$button(type="button",class="group-link history-select-matches",hidden=NA),
        tags$button(type="button",class="group-link history-show-selected",hidden=NA,"Show selected")),
      div(class="history-plan-buttons",
        tags$button(type="button",class="btn btn-primary history-create-schedule",disabled=NA,"Preview"),
        tags$button(type="button",class="group-link history-plan-close","Cancel"))))
}

history_plan_checkbox <- function(e,zone) {
  if (history_plan_eligible(e))
    tags$input(type="checkbox",class="history-select",value=e$id,
      `data-branch`=if (history_plan_branch(e) || e$kind %in% plan_starts) "true",
      `data-reuse-day`=if (e$kind=="register_group") substr(history_plan_local(e,zone),1,10),
      `aria-label`=paste("Select",history_operation(e),local_time(e$occurred_at,zone),substr(e$id,1,8)))
}

history_plan_options <- function(prefix,options=NULL) {
  tags$details(class="history-copy",tags$summary("Copy options"),
    div(class="history-plan-options",
      checkboxInput(paste0(prefix,"amounts"),"Quantities and treatments",options$amounts %||% TRUE),
      checkboxInput(paste0(prefix,"time"),"Time",isTRUE(options$time)),
      checkboxInput(paste0(prefix,"notes"),"Notes",isTRUE(options$notes))))
}

history_plan_shortcut <- function(prefix) {
  step <- function(n,label,arrow) tags$button(type="button",class="group-link",
    `data-day-step`=n,`aria-label`=label,arrow)
  div(class="history-plan-shortcut",hidden=NA,
    div(class="history-plan-target","Target",tags$strong(),
      tags$button(type="button",class="group-link history-plan-change","Change")),
    div(class="history-plan-start",
      tags$label(`for`=paste0(prefix,"-start"),"Plan start"),
      step(-1,"Previous day","‹"),
      tags$input(id=paste0(prefix,"-start"),type="date",class="form-control",required=NA,
                 min="0001-01-01",max="9999-12-31"),
      tags$span(class="history-plan-weekday",`aria-live`="polite"),
      step(1,"Next day","›")),
    history_plan_options(paste0(prefix,"-copy-")))
}

history_plan_settings <- function(context,start,options=NULL) {
  choices <- list("Unassigned"="")
  if (length(context$active)) choices[["Active cultures"]] <-
    stats::setNames(names(context$active),unname(context$active))
  if (nrow(context$planned)) choices[["Planned groups"]] <-
    stats::setNames(paste0("planned:",context$planned$id),
                    paste(context$planned$display_label,substr(context$planned$id,1,8),sep=" · "))
  offsets <- history_plan_offsets(context)
  div(class="history-plan-settings",
    calendar_input("history_plan_start","Plan start",start),
    if (any(vapply(context$events,function(e) e$kind=="register_group" && is.null(e$registered_start),TRUE)))
      div(class="record-warning","Culture start unknown. Using the registration date. Check the order in Edit details."),
    tags$ol(class="history-offsets",`aria-label`="Draft dates",
      lapply(seq_along(context$events),function(i) {
        event <- context$events[[i]]
        day <- as.character(as.Date(start)+offsets[i])
        tags$li(`data-offset`=offsets[i],tags$strong(paste0("Day +",offsets[i])),
          tags$span(if (event$kind=="note") "Task" else history_kind(event$kind)),
          tags$time(datetime=day,date_with_weekday(day)))
      })),
    history_plan_options("history_plan_",options),
    lapply(names(context$branches),function(id) {
      branch <- context$branches[[id]]
      div(class="history-plan-branch",`data-child`=branch$child,`data-position`=branch$position,
        tags$strong(paste("Passage ·",branch$label)),
        checkboxInput(paste0("history_all_",id),"Include all destinations",FALSE))
    }),
    tags$h4("Group assignment"),
    lapply(names(context$defaults),function(id) {
      selected <- context$defaults[[id]]
      options <- choices
      if (selected %in% names(context$destination_names)) options[["New in this plan"]] <-
        stats::setNames(selected,context$destination_names[[selected]])
      selectInput(paste0("history_target_",id),context$labels[[id]],options,
                  selected=selected,selectize=FALSE,width="100%")
    }))
}

mount_history_plan <- function(input,session,db,zone,selected,source_cursor,open_history) {
  selection <- reactiveVal(NULL)
  open_draft <- function(group,source,rows,context) {
    if (!is.null(source) || !is.null(selection())) removeModal()
    selection(NULL)
    for (j in seq_along(rows)) {
      event <- context$events[[j]]
      rows[[j]]$original_label <- context$labels[[event$group_id]]
      rows[[j]]$original_day <- substr(event$local,1,10)
      rows[[j]]$original_group <- event$group_id
    }
    session$sendCustomMessage("cultr-plan-from-history",
      list(rows=rows,id=group,source=!is.null(source),reference=source$reuse_target))
  }
  observeEvent(input$history_plan_pick,{
    require_current_session(session)
    pick <- input$history_plan_pick
    source <- if (isTRUE(pick$source)) req(source_cursor())
    group <- if (is.null(source)) req(selected())$id else source$id
    req(identical(pick$group_id,group))
    tryCatch({
      ids <- unname(unlist(pick$ids))
      context <- DBI::dbWithTransaction(db,history_plan_context(db,group,ids,zone))
      # From Compare, reuse earlier operations on the active reference.
      # Follow-ups of a copied Passage still belong to its draft destination.
      target <- source$reuse_target
      if (!is.null(target)) {
        direct <- !startsWith(context$defaults,"draft:")
        context$defaults[direct] <- if (target %in% names(context$active)) target else ""
      }
      options <- pick$options
      if (!is.null(options) && history_plan_direct(context,pick$target)) {
        rows <- history_plan_rows(context,options$start,include_quantities=isTRUE(options$amounts),
          include_time=isTRUE(options$time),include_notes=isTRUE(options$notes))
        return(open_draft(group,source,rows,context))
      }
      selection(list(group=group,source=source,ids=ids,context=context))
      showModal(modalDialog(title=help_title("Reuse in Plans","plan-from-history"),fade=FALSE,
        history_plan_settings(context,options$start %||% format(Sys.time(),"%Y-%m-%d",tz=zone),options),
        footer=tagList(actionButton("history_plan_cancel","Cancel"),
          actionButton("history_plan_open","Preview",class="btn-primary"))))
    },cultr_error=function(e) info(e$message,TRUE))
  })
  observeEvent(input$history_plan_cancel,{
    pick <- req(selection())
    selection(NULL)
    if (is.null(pick$source)) removeModal()
    else open_history(pick$source,reuse=!is.null(pick$source$reuse_target))
  })
  observeEvent(input$history_plan_open,{
    require_current_session(session)
    pick <- req(selection())
    tryCatch({
      # Re-read the selected IDs, including newly corrected values. Never
      # accept a withdrawn record or guess a target by displayed name.
      current <- DBI::dbWithTransaction(db,history_plan_context(db,pick$group,pick$ids,zone))
      assignments <- pick$context$defaults
      for (id in names(assignments)) assignments[[id]] <- input[[paste0("history_target_",id)]] %||% ""
      all <- Filter(function(id) isTRUE(input[[paste0("history_all_",id)]]),names(pick$context$branches))
      rows <- history_plan_rows(current,as.character(input$history_plan_start),assignments,
        isTRUE(input$history_plan_amounts),isTRUE(input$history_plan_time),isTRUE(input$history_plan_notes),all)
      open_draft(pick$group,pick$source,rows,current)
    },cultr_error=function(e) info(e$message,TRUE))
  })
}
