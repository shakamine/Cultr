history_plan_controls <- function() {
  tagList(
    tags$button(type="button",class="btn btn-default history-plan-toggle",`aria-pressed`="false",
      culture_icon("plan",inline=TRUE),"Reuse in Plans"),
    div(class="history-plan-actions",
      div(class="history-selection",
        tags$span(class="history-selection-count",role="status","0 selected"),
        tags$button(type="button",class="group-link history-show-selected",hidden=NA,"Show selected")),
      div(class="history-plan-buttons",
        tags$button(type="button",class="btn btn-primary history-create-schedule",disabled=NA,"Create schedule"),
        tags$button(type="button",class="group-link history-plan-close","Cancel"))))
}

history_plan_checkbox <- function(e,zone) {
  if (is.null(e$voided) && e$kind %in% history_plan_kinds)
    tags$input(type="checkbox",class="history-select",value=e$id,
      `aria-label`=paste("Select",history_kind(e$kind),local_time(e$occurred_at,zone),substr(e$id,1,8)))
}

history_plan_settings <- function(context,start) {
  choices <- list("Unassigned"="")
  if (length(context$active)) choices[["Active cultures"]] <-
    stats::setNames(names(context$active),unname(context$active))
  if (nrow(context$planned)) choices[["Planned groups"]] <-
    stats::setNames(paste0("planned:",context$planned$id),
                    paste(context$planned$display_label,substr(context$planned$id,1,8),sep=" · "))
  offsets <- history_plan_offsets(context)
  div(class="history-plan-settings",
    calendar_input("history_plan_start","First selected item · Day 0",start),
    tags$ol(class="history-offsets",`aria-label`="Draft dates",
      lapply(seq_along(context$events),function(i) {
        event <- context$events[[i]]
        day <- as.character(as.Date(start)+offsets[i])
        tags$li(`data-offset`=offsets[i],tags$strong(paste("Day",offsets[i])),
          tags$span(if (event$kind=="note") "Task" else history_kind(event$kind)),
          tags$time(datetime=day,date_with_weekday(day)))
      })),
    div(class="history-plan-options",
      checkboxInput("history_plan_amounts","Include quantities",TRUE),
      checkboxInput("history_plan_time","Include time",FALSE),
      checkboxInput("history_plan_notes","Include notes",FALSE)),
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
      selection(list(group=group,source=source,ids=ids,context=context))
      showModal(modalDialog(title=help_title("Reuse in Plans","plan-from-history"),fade=FALSE,
        history_plan_settings(context,format(Sys.time(),"%Y-%m-%d",tz=zone)),
        footer=tagList(actionButton("history_plan_cancel","Cancel"),
          actionButton("history_plan_open","Open new schedule",class="btn-primary"))))
    },cultr_error=function(e) info(e$message,TRUE))
  })
  observeEvent(input$history_plan_cancel,{
    pick <- req(selection())
    selection(NULL)
    if (is.null(pick$source)) removeModal()
    else if (!is.null(pick$source$reuse_target)) open_history(pick$source,"Reuse in Plans")
    else open_history(pick$source)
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
      selection(NULL)
      removeModal()
      session$sendCustomMessage("cultr-history-planned",list(id=pick$group,source=!is.null(pick$source)))
      session$sendCustomMessage("cultr-plan-from-history",rows)
    },cultr_error=function(e) info(e$message,TRUE))
  })
}
