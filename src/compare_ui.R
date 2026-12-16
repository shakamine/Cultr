group_views <- function(group) {
  tags$span(class="group-views",lineage_button(group),
    tags$button(type="button",class="btn btn-default compare-open",`data-compare-id`=group$id,
                title=paste("Compare confluence and cell density for",group$label),
                culture_icon("compare",inline=TRUE),"Compare"))
}

compare_page <- function() {
  tagList(
    div(class="toolbar",
      div(class="cm-heading",tags$h1("Compare"),tags$strong(id="cm-name"),tags$span(id="cm-identity")),
      div(class="actions",
        export_button(),
        actionButton("compare_close","Cultures"),
        actionButton("compare_lineage",tagList(culture_icon("lineage",inline=TRUE),"Lineage")),
        actionButton("compare_history","History",class="btn-primary"))),
    div(id="cm-work", `aria-label`="Culture comparison"))
}

# Record IDs come from the chart. Resolve them within the current comparison,
# including inherited points that belong to an earlier group.
mount_compare <- function(input,session,db,zone,version,view,focus,read_focus,reuse) {
  snapshot <- reactive({
    req(view()=="compare",focus())
    version()
    read_focus(compare_data(db,focus(),zone))
  })
  observe({
    session$sendCustomMessage("cultr-compare",snapshot())
  })
  observeEvent(input$compare_reuse,{
    id <- input$compare_reuse
    req(scalar_text(id),id!=focus(),id %in% vapply(snapshot()$groups,`[[`,"","id"))
    reuse(id,focus())
  })
  event_at <- function(id) {
    req(scalar_text(id))
    data <- snapshot()
    for (event in data$events) if (event$id==id) return(event)
    # Opening a point uses its unique key. Editing uses the source event ID,
    # shared by the passage and all of its destination seed points.
    for (group in data$groups) for (point in group$density) {
      if (point$key==id || point$id==id) return(point)
    }
    req(FALSE)
  }
  observeEvent(input$compare_record,{
    e <- event_at(input$compare_record)
    g <- group_snapshot(db,e$group_id)
    target <- edit_target(db,e$id,g)
    values <- list(Group=paste(g$label,"·",substr(g$id,1,8)),Performed=local_time(target$occurred_at,zone))
    if (!is.null(e$density)) {
      counts <- if (!is.null(e$estimated_cells))
        list(`Estimated cells/cm²`=e$density,`Estimated cells`=e$estimated_cells) else
        list(`Live cells/cm²`=e$density,`Live cells`=e$live_cells)
      values <- c(list(Group=e$group_label,Date=e$time_label),counts,
        list(Vessels=paste(e$quantity,unit_name(e$unit,e$quantity!=1)),
             `Area per vessel`=paste(e$area_cm2,"cm²")))
      if (e$kind=="seeding") {
        values$Basis <- e$basis_label
        if (e$event_kind=="passage") values$Source <- paste("Passage from",g$label)
      }
    } else if (e$kind=="observe") {
      values <- c(values,list(Confluence=paste0(target$confluence_pct,"%"),
        Basis=target$value_basis,Scope=gsub("_"," ",target$scope),
        Sampled=target$sampled_quantity,Quantity=target$target_quantity))
    } else if (e$kind=="treat") values$Treatment <- target$treatment
    else if (e$kind=="feed") values["Medium"] <- list(target$medium)
    else {
      values$Destinations <- paste(vapply(target$detail$children,function(child)
        paste(child$label,"×",child$quantity %||% 1L),""),collapse=", ")
    }
    if (!is.null(target$performed_by)) values$Performed_by <- target$performed_by
    if (!is.null(target$note)) values$Note <- target$note
    title <- if (e$kind=="seeding") "Seeding" else lineage_kind(e$kind)
    showModal(modalDialog(title=help_title(title,"chart"),fade=FALSE,easyClose=TRUE,
      field_pairs(values),footer=div(class="compare-record",
        modalButton("Close"),tags$button(type="button",class="btn btn-primary",
          `data-correct-id`=e$id,"Edit record"))))
  })
  # Keep the viewed group distinct from the owner, just as History does.
  # Editing a shared reading must not offer a passage change on its parent.
  function(id) {
    event <- event_at(id)
    if (!is.null(event$event_kind)) event$kind <- event$event_kind
    list(id=focus(),events=list(event))
  }
}
