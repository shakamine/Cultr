export_button <- function(group=NULL) {
  tags$button(type="button",class="btn btn-default export-open",
    id=if (is.null(group)) "compare_export", 'data-export-id'=group$id,
    tags$svg(width="15",height="15",viewBox="0 0 20 20",fill="none",stroke="currentColor",
      "stroke-width"="1.8","stroke-linecap"="round","stroke-linejoin"="round",
      "aria-hidden"="true",tags$path(d="M10 2v10m-4-4 4 4 4-4M3 12v5h14v-5")),
    tags$span("Export"))
}

export_dialog <- function() {
  button <- function(id,label,primary=FALSE,...)
    tags$button(id=paste0("export-",id),type="button",
      class=if (primary) "btn btn-primary" else "btn btn-default",label,...)
  fields <- c(notes="Notes",treatment="Treatment details",corrections="Correction history",
              operator="Performed by",storage="Storage location",plans="Linked plans")
  format_choice <- function(value,name)
    tags$label(tags$input(type="radio",name="export-format",value=value,
                          checked=if (value=="json") "checked"), name)
  tags$dialog(id="export-dialog",'aria-labelledby'="export-title",
    tags$header(tags$h2(id="export-title",tabindex="-1","Export records"),
                help_button("download"),
                tags$button(type="button",id="export-close",'aria-label'="Close","×")),
    div(class="ex-content",
      div(id="export-settings",
        div(class="ex-row",tags$h3("Groups"),button("add","Add groups",
          'aria-expanded'="false",'aria-controls'="export-picker")),
        div(id="export-selected"),
        div(id="export-picker",hidden="hidden",
          tags$input(type="search",id="export-search",placeholder="Find groups",'aria-label'="Find groups"),
          div(id="export-options")),
        div(class="ex-row ex-scope",
          tags$label("History scope",tags$select(id="export-scope",
            tags$option(value="current","Current episode"),
            tags$option(value="previous","Previous N passages"),
            tags$option(value="ancestors","All ancestors"))),
          tags$label(id="export-depth",hidden="hidden","Passages",
            tags$input(type="number",id="export-passages",value=1,min=1,step=1,required="required"))),
        tags$details(id="export-optional",
          tags$summary("Optional fields",tags$span(id="export-field-summary")),
          div(class="ex-fields",lapply(names(fields),function(key)
            tags$label(tags$input(type="checkbox",'data-export-field'=key,
              checked=if (export_defaults()[[key]]) "checked"),fields[[key]])))),
        tags$fieldset(tags$legend("File format"),div(class="ex-formats",
          format_choice("json","JSON"), format_choice("markdown","Markdown")))),
      div(id="export-preview",hidden="hidden",
        div(class="ex-stats",div(tags$small("Groups"),tags$strong(id="export-group-count")),
            div(tags$small("Records"),tags$strong(id="export-record-count")),
            div(tags$small("Period"),tags$strong(id="export-period"))),
        review_grid(review_card("Included groups",NULL,tags$ul(id="export-group-list")),
                    review_card("Events by type",NULL,tags$ul(id="export-breakdown"))),
        tags$p(id="export-description")),
      div(role="alert",id="export-error",hidden="hidden")),
    tags$footer(tags$span(id="export-message",role="status"),
      button("cancel","Cancel"),button("next","Preview",TRUE),
      button("back","Back",hidden="hidden"),
      downloadButton("export_file","Download",class="btn-primary",hidden="hidden")))
}

export_choices <- function(db) {
  records(query(db,"SELECT g.id,g.label,g.status,l.name AS cell_line,l.clone,ep.passage
    FROM culture_groups g JOIN group_episodes ep ON ep.group_id=g.id
    JOIN cell_lines l ON l.id=ep.cell_line_id ORDER BY g.status,g.label COLLATE NOCASE,g.id"))
}

mount_export <- function(input,output,session,db,zone) {
  # Only this session can download its preview. Drop the snapshot when the
  # dialog closes or the user returns to settings.
  ready <- reactiveVal(NULL)
  observeEvent(input$export_request,{
    request <- input$export_request
    ready(NULL)
    req(is.list(request),scalar_text(request$action),scalar_text(request$token))
    if (request$action=="discard") return()
    reply <- function(...) session$sendCustomMessage("cultr-export",list(token=request$token,...))
    tryCatch({
      if (request$action=="open") {
        reply(choices=export_choices(db))
        return()
      }
      req(request$action=="preview")
      ids <- request$ids
      if (!is.list(ids) || !all(vapply(ids,scalar_text,TRUE))) invalid("groups","Check the selected groups.")
      format <- request$format
      if (!scalar_text(format) || !format %in% c("json","markdown")) invalid("format","Choose JSON or Markdown.")
      snapshot <- export_snapshot(db,vapply(ids,identity,""),request$scope,request$passages,request$fields,zone)
      preview <- export_summary(snapshot,display=TRUE)
      stamp <- gsub("[-:]","",snapshot$exported_at)
      name <- paste0("Cultr-",stamp,if (format=="json") ".json" else ".md")
      ready(list(name=name,snapshot=snapshot,format=format))
      reply(preview=preview)
    },cultr_error=function(e) {
      # Opening Export refreshes the group list. Users cannot edit IDs here.
      if (identical(e$field,"groups"))
        reply(error="A selected group is unavailable. Reopen Export and choose your groups again.")
      else reply(error=e$message)
    },
      error=function(e) {
        message("Export failed: ",conditionMessage(e))
        reply(error="Could not prepare this export. Check your selection and try again.")
      })
  })
  output$export_file <- downloadHandler(
    filename=function() req(ready())$name,
    content=function(file) {
      item <- req(ready())
      data <- export_text(item$snapshot,item$format)
      writeBin(charToRaw(enc2utf8(data)),file)
    })
  outputOptions(output,"export_file",suspendWhenHidden=FALSE)
}
