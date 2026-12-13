group_views <- function(group) {
  tags$span(class="group-views",lineage_button(group),
    tags$button(type="button",class="btn btn-default compare-open",`data-compare-id`=group$id,
                title=paste("Compare observations for",group$label),"Compare"))
}

compare_page <- function() {
  tagList(
    div(class="toolbar",
      div(class="cm-heading",tags$h1("Compare"),tags$strong(id="cm-name"),tags$span(id="cm-identity")),
      div(class="actions",
        export_button(),
        actionButton("compare_close","Cultures"),
        actionButton("compare_lineage","Lineage"),
        actionButton("compare_history","History",class="btn-primary"))),
    div(id="cm-work", `aria-label`="Observation comparison"))
}

# Record IDs come from the chart. Resolve them within the current comparison,
# including inherited points that belong to an earlier group.
mount_compare <- function(input,session,db,zone,version,view,focus) {
  snapshot <- reactive({
    req(view()=="compare",focus())
    version()
    compare_data(db,focus(),zone)
  })
  observe({
    session$sendCustomMessage("cultr-compare",json(snapshot()))
  })
  event_at <- function(id) {
    req(scalar_text(id))
    events <- snapshot()$events
    i <- match(id,vapply(events,`[[`,"","id"))
    req(!is.na(i))
    events[[i]]
  }
  observeEvent(input$compare_record,{
    e <- event_at(input$compare_record)
    g <- group_snapshot(db,e$group_id)
    target <- edit_target(db,e$id,g)
    values <- list(Group=paste(g$label,"·",substr(g$id,1,8)),Performed=local_time(target$occurred_at,zone))
    if (e$kind=="observe") {
      values <- c(values,list(Confluence=paste0(target$confluence_pct,"%"),
        Basis=target$value_basis,Method=target$method,Scope=gsub("_"," ",target$scope),
        Sampled=target$sampled_quantity,Quantity=target$target_quantity))
    } else if (e$kind=="treat") values$Treatment <- target$treatment
    else if (e$kind=="feed") values["Medium"] <- list(target$medium)
    else {
      detail <- decode(target$detail_json)
      values$Destinations <- paste(vapply(detail$children,function(child)
        paste(child$label,"×",child$quantity %||% 1L),""),collapse=", ")
    }
    if (!is.null(target$performed_by)) values$Performed_by <- target$performed_by
    if (!is.null(target$note)) values$Note <- target$note
    showModal(modalDialog(title=help_title(lineage_kind(e$kind),"chart"),fade=FALSE,easyClose=TRUE,
      field_pairs(values),footer=div(class="compare-record",
        modalButton("Close"),tags$button(type="button",class="btn btn-primary",
          `data-correct-id`=e$id,"Edit record"))))
  })
  # Keep the viewed group distinct from the owner, just as History does.
  # Editing a shared reading must not offer a passage change on its parent.
  function(id) list(id=focus(),events=list(event_at(id)))
}
