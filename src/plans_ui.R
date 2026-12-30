plans_nav <- function() {
  tags$nav(class="workspace-nav",`aria-label`="Workspace",
    tags$button(type="button",id="tab_cultures",`aria-current`="page",
                `aria-controls`="culture_workspace",culture_icon("dish",inline=TRUE),"Cultures"),
    tags$button(type="button",id="tab_plans",`aria-controls`="plans_view",culture_icon("plan",inline=TRUE),"Plans"),
    tags$button(type="button",id="plans_count",`aria-controls`="plans_view",hidden="hidden",
                title="Show pending items for today and earlier dates"))
}
plans_page <- function() {
  tagList(lapply(c("plan","grid_entry","clock",setdiff(names(plan_kinds),"task")),function(kind)
      tags$template(id=paste0("plan-icon-",kind),culture_icon(kind,inline=TRUE))),
    tags$section(id="plans_view",hidden="hidden",`aria-label`="Plans"),
    tags$dialog(id="plan_dialog",`aria-label`="Schedule",
      div(id="plan_error",role="alert",hidden="hidden"),div(id="plan_content")),
    div(id="plan_notice",role="status",hidden="hidden"))
}
plan_group_button <- function(id="",class="btn btn-default") {
  tags$button(type="button",class=class,
              `data-schedule`=id,culture_icon("plan",inline=TRUE),"Schedule")
}

plan_next <- function(id) {
  div(class="plan-strip",`data-plan-group`=id,
      div(class="plan-upcoming"),
      plan_group_button(id,"plan-schedule"))
}

# Launch the usual form against the exact ID, independently of inventory filters.
plan_record_group <- function(db,item,group=NULL) {
  if (item$status!="pending") invalid("schedule","Record now is only available for pending items. Reopen the item in Plans.")
  if (item$kind=="task") invalid("schedule","Use Complete task in Plans to finish this task.")
  if (!is.null(item$planned_id))
    invalid("schedule","Link this planned group to an active group before recording the operation.")
  if (item$kind %in% c("thaw","register_group")) {
    if (!is.null(item$group_id))
      invalid("schedule","Link an existing record or clear the group before recording a new group.")
    return(NULL)
  }
  if (is.null(item$group_id)) invalid("schedule","This item is unassigned. Choose Assign group in Plans to select an active group.")
  if (is.null(group)) {
    active <- list_cultures(db,list(group_id=plan_id_value(item$group_id)))$cultures
    if (length(active)) group <- active[[1]]
  }
  if (!identical(group$id,item$group_id) || !identical(group$status,"active"))
    invalid("schedule","Check that the scheduled group is still active.")
  if (item$kind=="split_group" && group$quantity<2L)
    invalid("schedule",sprintf("“%s” has only one vessel. Choose a group with at least two vessels to split.",group$label))
  group
}

# Preserve the visible list order and validate each proposed link.
plan_observation_queue <- function(db,items,today) {
  if (!is.list(items) || length(items)<2L || !is.null(names(items)))
    invalid("schedule","Choose at least two pending observations on the same date.")
  queue <- lapply(items,function(ref) {
    if (!is_object(ref)) invalid("schedule","Choose a pending observation.")
    item <- plan_item(db,ref$id)
    plan_validate_revision(item,ref$revision)
    if (item$kind!="observe" || item$status!="pending" || is.null(item$day) || item$day>today ||
        !identical(item$group_status,"active") || item$needs_review==1L)
      invalid("schedule","Check the pending observations for today or an earlier date.")
    item
  })
  if (length(unique(vapply(queue,`[[`,"","day")))>1L)
    invalid("schedule","Choose observations on the same date.")
  if (anyDuplicated(vapply(queue,`[[`,"","group_id")))
    invalid("schedule","Choose one observation per group.")
  queue
}

# A pooled passage can belong to a different group from the scheduled item.
# Resolve the event itself and use the same corrected values as History.
plan_performed_record <- function(db,a,zone) {
  item <- plan_item(db,a$id)
  plan_validate_revision(item,a$revision)
  if (item$status!="completed" || item$kind=="task" || is.null(item$event_id))
    invalid("schedule","This item has no linked record. Reopen the item in Plans.")
  e <- read_history_record(db,item$event_id)
  content <- tagList(
    div(class="plan-focus",paste(history_operation(e),e$owner_label,sep=" · ")),
    tags$time(class="plan-status",datetime=e$occurred_at,
      paste("Performed",local_time(e$occurred_at,zone,disambiguate=TRUE))),
    div(class="plan-amount-summary",history_headline(e,e,zone)),
    if (!blank(e$note)) div(class="plan-notes",e$note),
    history_body(e,e,zone))
  list(html=as.character(content),wide=e$kind %in% branch_kinds)
}

mount_plans <- function(input,session,db,zone,version,plan_revision,start_record) {
  observe({
    version()
    revision <- plan_revision()
    data <- DBI::dbWithTransaction(db,plan_snapshot(db,zone))
    data$version <- revision
    session$sendCustomMessage("cultr-plans",data)
  })
  # A minute change only needs the lab clock, independent of the ledger size.
  observe({
    at <- Sys.time()
    invalidateLater(60000L - as.integer(format(at,"%S"))*1000L,session)
    session$sendCustomMessage("cultr-plan-clock",
      list(today=format(at,"%Y-%m-%d",tz=zone),now=format(at,"%H:%M",tz=zone)))
  })
  observeEvent(input$plan_request,{
    require_current_session(session)
    reply <- tryCatch({
      a <- input$plan_request
      if (!is_object(a) || !scalar_text(a$op)) invalid("schedule","Invalid request.")
      result <- switch(a$op,
        batch_preview=with_preview(db,plan_batch(db,a,preview=TRUE)),
        shift_preview=plan_shift_preview(db,a,zone),
        view_record=DBI::dbWithTransaction(db,plan_performed_record(db,a,zone)),
        log=list(entries=plan_log(db,a$id)),
        candidates=list(events=plan_link_candidates(db,a$id)),
        observations={
          queue <- plan_observation_queue(db,a$items,format(Sys.time(),"%Y-%m-%d",tz=zone))
          start_record(queue)
          list()
        },
        record={
          item <- plan_item(db,a$id)
          plan_validate_revision(item,a$revision)
          start_record(list(item))
          list()
        },
        plan_write(db,a,zone))
      list(ok=TRUE,result=result)
    },cultr_error=function(e) list(ok=FALSE,error=e$message),
      error=function(e) {
        message("Plan request failed: ",conditionMessage(e))
        list(ok=FALSE,error="Could not process this change. Check the item and try again.")
      })
    reply$version <- plan_version(db)
    plan_revision(reply$version)
    session$sendCustomMessage("cultr-plan-result",reply)
  })
}
