reference_page <- function() {
  tab <- function(key,title,label,placeholder,add_id,register) {
    tabPanel(title,value=key,
      div(class="reference-tools",
          div(class="culture-search",search_control(paste0(key,"_search"),label,placeholder)),
          actionButton(add_id,register,class="btn-primary")),
      uiOutput(paste0(key,"_results")))
  }
  tagList(
    actionButton("reference_close","Current cultures",class="group-link"),
    div(class="toolbar",tags$h1("Reference data")),
    tags$section(class="panel-box",`aria-label`="Reference data",
      tabsetPanel(id="reference_tabs",
        tab("lines","Cell lines","Find a cell line","Name, clone or source","add_line","Register cell line"),
        tab("vessels","Vessels","Find a vessel","Name, unit or area source","add_vessel","Register vessel"))))
}

reference_row_ui <- function(row,kind) {
  area <- if (!is.null(row$area_cm2)) paste(row$area_cm2,"cm²")
  detail <- paste(c(row$clone,row$unit,area),collapse=" · ")
  div(class="reference-row",
    div(tags$strong(row$name),if (nzchar(detail)) tags$span(" · ",detail)),
    tags$small(row$source %||% row$area_source),
    tags$button(type="button",class="group-link",`data-reference-id`=row$id,`data-kind`=kind,
      `aria-label`=paste("Edit",row$name,detail),"Edit"))
}

mount_reference <- function(input,output,db,version,view,navigate) {
  previous <- reactiveVal("inventory")
  open <- function(from) {
    previous(from)
    view("reference")
    navigate("reference")
  }
  observeEvent(input$masters,open(view()))
  observeEvent(input$reference_from_plans,open("plans"))
  observeEvent(input$reference_close, {
    target <- previous()
    if (target!="plans") view(target)
    navigate(target)
  })

  # Each tab keeps its search and page across edits. Only render the visible
  # slice, preserving the same order as the registration pickers.
  tab <- function(key,kind,load_rows,fields,empty) {
    offset <- reactiveVal(0L)
    size <- 20L
    search <- reactive(input[[paste0(key,"_search")]])
    rows <- reactive({
      req(view()=="reference",input$reference_tabs==key)
      version()
      load_rows(db)
    })
    matches <- reactive({
      if (blank(search())) return(rows())
      term <- label_keys(search())
      Filter(function(r) any(grepl(term,tolower(unlist(r[fields])),fixed=TRUE)),rows())
    })
    # A rename can remove the last match on the last page.
    start <- reactive(min(offset(),max(0L,(length(matches())-1L) %/% size * size)))
    observeEvent(search(),offset(0L),ignoreInit=TRUE,priority=20)
    observeEvent(input[[paste0(key,"_prev")]],offset(max(0L,start()-size)),ignoreInit=TRUE)
    observeEvent(input[[paste0(key,"_next")]],offset(start()+size),ignoreInit=TRUE)
    output[[paste0(key,"_results")]] <- renderUI({
      n <- length(matches())
      if (!n) return(p(class="empty",if (blank(search())) empty else "No matches."))
      first <- start()+1L
      last <- min(start()+size,n)
      tagList(
        div(class="pager-bar",
          tags$span(role="status",paste0(first,"–",last," of ",n)),
          if (first>1L) actionButton(paste0(key,"_prev"),"Previous"),
          if (last<n) actionButton(paste0(key,"_next"),"Next")),
        lapply(matches()[first:last],reference_row_ui,kind))
    })
  }
  tab("lines","edit_cell_line",reference_cell_lines,c("name","clone","source"),"No cell lines registered.")
  tab("vessels","edit_vessel",reference_vessels,c("name","unit","area_source"),"No vessels registered.")
}
