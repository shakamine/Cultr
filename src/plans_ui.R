plans_nav <- function() {
  tags$nav(class="workspace-nav",`aria-label`="Workspace",
    tags$button(type="button",id="tab_cultures",`aria-current`="page",
                `aria-controls`="culture_workspace","Cultures"),
    tags$button(type="button",id="tab_plans",`aria-controls`="plans_view","Plans",
                tags$span(id="plans_count",hidden="hidden")))
}
plans_page <- function() {
  tagList(tags$section(id="plans_view",hidden="hidden",`aria-label`="Plans"),
    tags$dialog(id="plan_dialog",`aria-label`="Schedule",
      div(id="plan_error",role="alert",hidden="hidden"),div(id="plan_content")),
    div(id="plan_notice",role="status",hidden="hidden"))
}
plan_next <- function(id) {
  div(class="plan-strip",`data-plan-group`=id,
      div(class="plan-upcoming"),
      tags$button(type="button",class="plan-schedule",`data-schedule`=id,"+ Schedule"))
}

# Launch the usual form against the exact ID, independently of inventory filters.
plan_record_group <- function(db,item) {
  if (item$status!="pending" || item$kind=="task" || !is.null(item$planned_id))
    invalid("schedule","Choose a pending operation with an actual target.")
  if (item$kind %in% c("thaw","register_group") && !is.null(item$group_id))
    invalid("schedule","Link an existing record or clear the group before recording a new group.")
  if (item$kind %in% c("thaw","register_group")) return(NULL)
  if (is.null(item$group_id)) invalid("schedule","Choose an active group first.")
  plan_group(db,item$group_id)
  g <- group_snapshot(db,item$group_id)
  if (item$kind=="split_group" && g$quantity<2L)
    invalid("schedule","Split requires at least two vessels.")
  v <- query(db,"SELECT name,unit FROM vessels WHERE id=?",g$vessel_id)
  g$vessel <- v$name
  g$quantity_unit <- v$unit
  g$medium <- g$current_medium
  g
}

mount_plans <- function(input,session,db,zone,version,start_record) {
  # Plan-only changes have a separate revision to avoid resetting the inventory
  # and open History entries in other sessions.
  last <- reactiveVal(plan_version(db))
  session$userData$plan_revision <- last
  observe({
    invalidateLater(1100,session)
    last(plan_version(db))
  })
  observe({
    version()
    last()
    data <- DBI::dbWithTransaction(db,plan_snapshot(db,zone))
    session$sendCustomMessage("cultr-plans",json(data))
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
      a <- decode(input$plan_request)
      if (!is_object(a) || !scalar_text(a$op)) invalid("schedule","Invalid request.")
      result <- switch(a$op,
        shift_preview=DBI::dbWithTransaction(db,plan_shift_preview(db,a,zone)),
        log=list(entries=plan_log(db,a$id)),
        candidates=list(events=plan_link_candidates(db,a$id)),
        record={
          item <- plan_item(db,a$id)
          plan_validate_revision(item,a$revision)
          start_record(item)
          list()
        },
        plan_write(db,a,zone))
      list(ok=TRUE,result=result)
    },cultr_error=function(e) list(ok=FALSE,error=e$message),
      error=function(e) {
        message("Plan request failed: ",conditionMessage(e))
        list(ok=FALSE,error="Could not process this change. Check the item and try again.")
      })
    last(plan_version(db))
    session$sendCustomMessage("cultr-plan-result",json(reply))
  })
}
