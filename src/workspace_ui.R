# The inventory selection anchors a page of results. The detail view can
# follow a related group outside that page without changing the filters.
inventory_name <- function(status) {
  switch(status,ended="Ended cultures",frozen="Frozen stock","Current cultures")
}

group_tabs <- function(id,view) {
  tabs <- c(history="History",lineage="Lineage",compare="Compare")
  tags$nav(class="group-tabs",`aria-label`="Group views",
    lapply(names(tabs),function(key)
      tags$button(type="button",id=paste0("group_",key),`data-group-tab`=key,
        `data-lineage-id`=if (key=="lineage") id,`data-compare-id`=if (key=="compare") id,
        `aria-controls`=paste0(key,"_page"),`aria-current`=if (view==key) "page",
        if (key!="history") culture_icon(key,inline=TRUE) else icon("clock-rotate-left",class="operation-icon"),
        tabs[[key]])))
}

group_rail <- function(rows,id,status) {
  if (!length(rows)) return(NULL)
  tags$nav(class="panel-box group-list",`aria-label`=inventory_name(status),
    tags$h3(inventory_name(status)),
    div(class="rail-rows",lapply(rows,function(r) {
      tags$button(type="button",`data-rail-id`=r$id,`aria-current`=if (id==r$id) "true",
        tags$strong(r$label),tags$span(class="card-passage",short_passage(r)),
        tags$small(paste(c(r$cell_line,r$clone),collapse=" / ")),
        tags$small(if (status=="active") paste(r$quantity,"×",r$vessel) else substr(r$id,1,8)))
    })))
}

mount_group_views <- function(input,output,session,db,zone,version,visible,selected_id,
                              source_cursor,open_history,inventory=function() "active",
                              history_order=reactiveVal("asc")) {
  view <- reactiveVal("inventory")
  focus <- reactiveVal(NULL)
  trail <- reactiveVal(list())
  from_plans <- reactiveVal(FALSE)
  output$group_view <- renderText(view())
  outputOptions(output,"group_view",suspendWhenHidden=FALSE)
  in_list <- function(id) any(vapply(visible(),function(row) identical(row$id,id),TRUE))
  navigate <- function(to,tab=FALSE) {
    if (to %in% c("inventory","plans")) {
      focus(NULL)
      trail(list())
      from_plans(FALSE)
      view("inventory")
    }
    session$sendCustomMessage("cultr-lineage-nav",list(to=to,id=focus(),tab=tab))
  }
  mount_reference(input,output,db,version,view,navigate)
  removed <- function() {
    if (is.null(focus())) return()
    if (identical(selected_id(),focus())) selected_id(NULL)
    navigate(if (from_plans()) "plans" else "inventory")
    info("This group is no longer available.")
  }
  read_focus <- function(expr) {
    tryCatch(expr,cultr_error=function(e) {
      if (!identical(e$code,"NOT_FOUND") || !identical(e$field,"group_id")) stop(e)
      removed()
      req(FALSE)
    })
  }

  output$group_nav <- renderUI({
    req(focus())
    previous <- if (length(trail())) tail(trail(),1L)[[1L]]$id
    label <- if (length(previous)) {
      version()
      query(db,"SELECT label FROM culture_groups WHERE id=?",previous)$label
    }
    div(class="group-nav",
      tags$button(type="button",id="back_to_cultures",class="group-link",
        paste("←",if (from_plans()) "Plans" else inventory_name(inventory()))),
      if (length(label)) tags$button(type="button",id="previous_group",class="group-link",
        paste("Previous ·",label),title=paste("Return to",label,substr(previous,1,8))))
  })
  output$group_rail <- renderUI({
    id <- focus()
    if (is.null(id)) return(NULL)
    if (!from_plans()) group_rail(visible(),id,inventory())
  })
  outputOptions(output,"group_rail",suspendWhenHidden=FALSE)
  output$group_tabs <- renderUI(group_tabs(req(focus()),view()))
  # Reuse hides the tabs based on their current view. Keep that view up to date.
  outputOptions(output,"group_tabs",suspendWhenHidden=FALSE)

  open <- function(id,to="history",plans=FALSE) {
    req(scalar_text(id))
    if (!nrow(query(db,"SELECT 1 FROM culture_groups WHERE id=?",id)))
      return(info("This group is no longer available.",TRUE))
    if (!plans && in_list(id)) selected_id(id)
    from_plans(plans)
    trail(list())
    if (!identical(id,focus())) {
      updateRadioButtons(session,"lineage_mode",selected="timeline")
      updateRadioButtons(session,"lineage_scope",selected="ancestors")
      updateCheckboxInput(session,"lineage_since_thaw",value=FALSE)
      updateCheckboxInput(session,"lineage_observe",value=FALSE)
      updateCheckboxInput(session,"lineage_feed",value=TRUE)
    }
    focus(id)
    view(to)
    navigate(to)
  }
  observeEvent(input$pick_group,{
    id <- input$pick_group
    req(in_list(id))
    open(id)
  })
  observeEvent(input$plan_group,open(input$plan_group,plans=TRUE))
  open_view <- function(pick,to) {
    req(is.list(pick),scalar_text(pick$id))
    if (isTRUE(pick$source)) {
      req(identical(source_cursor()$id,pick$id))
      removeModal()
    } else req(in_list(pick$id))
    open(pick$id,to)
  }
  observeEvent(input$open_lineage,open_view(input$open_lineage,"lineage"))
  observeEvent(input$open_compare,open_view(input$open_compare,"compare"))
  observeEvent(input$group_home,navigate("inventory"))
  observeEvent(input$group_return,navigate(if (from_plans()) "plans" else "inventory"))
  observeEvent(input$group_tab,{
    to <- input$group_tab
    req(focus(),to %in% c("history","lineage","compare"))
    read_focus(require_group(db,focus()))
    view(to)
    navigate(to,tab=TRUE)
  })
  # A deliberate change in the left list keeps the tab and view settings.
  # Only following relationships adds a step to the previous-group link.
  observeEvent(input$rail_pick,{
    id <- input$rail_pick
    req(focus(),in_list(id),id!=focus())
    selected_id(id)
    trail(list())
    focus(id)
    navigate(view())
  })
  follow <- function(id,row=FALSE,full_history=FALSE) {
    req(scalar_text(id))
    if (is.null(focus())) return(open(id))
    if (identical(id,focus())) return()
    if (!nrow(query(db,"SELECT 1 FROM culture_groups WHERE id=?",id)))
      return(info("This group is no longer available.",TRUE))
    # Full history in the shared header must not replace the chart's focus.
    if (full_history && view() %in% c("compare","lineage"))
      return(open_history(list(id=id,order=history_order(),reuse_target=if (view()=="compare") focus())))
    step <- list(id=focus(),order=history_order())
    trail(tail(c(trail(),list(step)),100L))
    focus(id)
    navigate(if (row) "row" else view())
  }
  observeEvent(input$previous_group,{
    req(focus(),length(trail())>0)
    previous <- tail(trail(),1L)[[1L]]
    focus(previous$id)
    history_order(previous$order)
    trail(head(trail(),-1L))
    navigate(view())
  })
  compare_context <- mount_compare(input,session,db,zone,version,view,focus,read_focus,open_history)
  data <- reactive({
    req(view()=="lineage",focus(),input$lineage_scope %in% c("ancestors","family"))
    version()
    read_focus(lineage_data(db,focus(),input$lineage_scope,isTRUE(input$lineage_observe),
                            isTRUE(input$lineage_feed),since_thaw=isTRUE(input$lineage_since_thaw)))
  })
  output$lineage_view <- renderUI({
    lineage_view(data(),focus(),zone,input$lineage_mode %||% "timeline")
  })
  observeEvent(input$lineage_pick,{
    id <- input$lineage_pick
    req(view()=="lineage",scalar_text(id),id %in% vapply(data()$groups,`[[`,"","id"))
    follow(id,row=TRUE)
  })
  list(focus=focus,open=open,follow=follow,removed=removed,compare=compare_context,lineage=function(id) {
    req(view()=="lineage",identical(id,focus()))
    list(id=id,events=lineage_detail_records(data(),id))
  })
}
