archive_dialog <- function(rows,zone) {
  title <- help_title("Archive ended cultures","archive")
  if (!nrow(rows)) return(modalDialog(title=title,fade=FALSE,easyClose=TRUE,
    p("No ended cultures are available to archive."),footer=modalButton("Close")))
  table <- data_table(c("Group","Cell line","Ended","New label"),lapply(records(rows),function(r) {
    tags$tr(`data-ended`=r$ended,`data-reservations`=r$reservations,
      tags$td(tags$label(tags$input(type="checkbox",value=r$id),tags$span(r$label,
        if (nzchar(r$previous)) tags$small(tags$br(),paste("Previously",r$previous))))),
      tags$td(paste(c(r$cell_line,r$clone),collapse=" / ")),
      tags$td(date_with_weekday(r$ended)),tags$td(r$proposed))
  }))
  modalDialog(title=title,size="l",fade=FALSE,easyClose=TRUE,
    div(id="archive_panel",
      div(class="archive-tools",
        tags$label("Group or cell line",tags$input(id="archive_filter",class="form-control",
          type="search",placeholder="Filter by name",autocomplete="off")),
        calendar_input("archive_cutoff","Ended on or before",as.Date(Sys.time(),tz=zone)),
        tags$button(id="archive_select",type="button",class="btn btn-default","Select")),
      table,p(id="archive_empty",class="empty",hidden=NA,"No matching cultures.")),
    footer=tagList(
      div(class="archive-count",
        tags$span(id="archive_summary",role="status","0 groups selected · 0 labels available for reuse"),
        tags$button(type="button",class="group-link",id="archive_clear",hidden=NA,"Clear selection")),
      modalButton("Cancel"),
      tags$button(id="archive_submit",type="button",class="btn btn-primary",disabled=NA,"Archive")))
}

mount_archive <- function(input,session,db,zone,refresh) {
  preview <- reactiveVal(NULL)
  observeEvent(input$archive_open,{
    req(input$inventory=="ended")
    rows <- archive_candidates(db,zone)
    preview(rows)
    showModal(archive_dialog(rows,zone))
  })
  observeEvent(input$archive_ids,{
    require_current_session(session)
    rows <- req(preview())
    tryCatch({
      n <- commit_archive(db,rows,unlist(input$archive_ids),input$operator_name,zone)
      preview(NULL)
      removeModal()
      refresh()
      info(paste("Archived",n,ngettext(n,"group.","groups.")))
    },cultr_error=record_error)
  })
}
