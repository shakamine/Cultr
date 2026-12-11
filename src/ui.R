library(shiny)
source("src/form_ui.R", local=TRUE)
source("src/branch_ui.R", local=TRUE)
source("src/lifecycle_ui.R", local=TRUE)

display_zone <- function() {
  zone <- Sys.getenv("CULTR_TZ", "America/New_York")
  if (!zone %in% OlsonNames()) stop("CULTR_TZ must be an IANA time zone.")
  zone
}
local_time <- function(x, zone, compact = FALSE) {
  if (is.null(x)) return("Unknown")
  format(as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
         if (compact) "%b %d, %H:%M %Z" else "%Y-%m-%d %H:%M:%S %Z", tz = zone)
}
local_input_time <- function(zone) {
  sub("([+-][0-9]{2})([0-9]{2})$", "\\1:\\2", format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z", tz = zone))
}
elapsed_time <- function(row, zone) {
  if (row$start_precision == "unknown") return("Unknown")
  if (row$start_precision == "date") {
    days <- as.integer(as.Date(format(Sys.time(), "%Y-%m-%d", tz = zone)) - as.Date(row$started_on))
    return(paste(days, "calendar days"))
  }
  hours <- as.numeric(difftime(Sys.time(), as.POSIXct(row$started_at, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), units = "hours"))
  if (abs(hours) < 48) sprintf("%.1f h", hours) else sprintf("%.1f days", hours / 24)
}

app_page <- function() {
  fluidPage(lang = "en", title = "Cultr | Current cultures",
    tags$head(tags$meta(name = "viewport", content = "width=device-width, initial-scale=1, interactive-widget=resizes-content"),
      tags$style(HTML(paste(readLines("src/style.css"), collapse = "\n"))),
      tags$script(HTML(paste(readLines("src/forms.js"), collapse="\n"))),
      tags$script(HTML("$(document).on('shiny:connected', async function() {
        try {
          const response = await fetch('session-ticket', {method:'POST', cache:'no-store', mode:'same-origin'});
          if (!response.ok) throw Error();
          const body = await response.json();
          Shiny.setInputValue('page_key', body.ticket, {priority:'event'});
        } catch {
          document.getElementById('current_table').textContent = 'Could not verify this browser connection. Reload to try again.';
        }
      });
      document.addEventListener('click', function(e) {
        const stock = e.target.closest('[data-thaw-id]');
        if (stock) Shiny.setInputValue('pick_stock', stock.dataset.thawId, {priority:'event'});
        const correction = e.target.closest('[data-correct-id]');
        if (correction) Shiny.setInputValue('pick_correction', correction.dataset.correctId, {priority:'event'});
        const source = e.target.closest('[data-source-id]');
        if (source) Shiny.setInputValue('read_source', source.dataset.sourceId, {priority:'event'});
        const b = e.target.closest('[data-culture-id]');
        if (b) Shiny.setInputValue('pick_group', b.dataset.cultureId, {priority:'event'});
      });"))),
    tags$header(class = "mast", div(class = "mast-inner", tags$span(class = "brand", "Cultr"),
      tags$span(class = "mast-section", "Culture log"))),
    tags$main(class = "workspace",
      div(class = "toolbar", div(uiOutput("inventory_title")),
          div(class = "actions",
              actionButton("masters", "Reference data"),
              uiOutput("remaining_action", inline=TRUE),
              conditionalPanel("input.inventory === 'frozen'",
                actionButton("external_thaw","Thaw external vials",class="btn-primary")),
              conditionalPanel("input.inventory !== 'frozen'",
                actionButton("new_group", "Register group", class = "btn-primary")))),
      tags$section(class = "panel-box", `aria-label` = "Active groups",
        div(class = "search-row",
          selectInput("inventory", "Inventory", c("Active cultures" = "active", "Frozen stock" = "frozen", "Ended cultures" = "ended"), selectize = FALSE),
          conditionalPanel("input.inventory !== 'frozen'", class="culture-search",
            textInput("search", "Find a culture", placeholder = "Group, cell line, clone or location"),
            tags$button(type="button",id="clear-search",`aria-label`="Clear culture search",title="Clear search","×"))),
        uiOutput("current_table"), uiOutput("culture_pages")),
      uiOutput("details"))
  )
}

title_for <- c(register_cell_line = "Register cell line", register_vessel = "Register vessel",
               register_group = "Register group", observe = "Record observation", feed = "Record feed", passage="Passage", split_group="Split group", identify="Identify vessel", treat="Treat", seed_more="Record additional seeding", lifecycle_titles)
form_footer <- function(steps=FALSE) tagList(modalButton("Cancel"),
  if (steps) tags$button(type="button", class="btn btn-primary step-next",
                        `data-passage-step`="seeding", "Next: seeding"),
  actionButton("preview", "Preview changes", class = "btn-primary"))
record_modal <- function(title, ..., wide=FALSE, steps=FALSE) {
  showModal(modalDialog(div(class="record-form field-grid", ...), title=title,
    size=if (wide) "l" else "m", fade=FALSE, footer=form_footer(steps)))
}
info <- function(message, error = FALSE) showNotification(message, type = if (error) "error" else "message",
                                                          duration = if (error) 10 else 4)
blank <- function(x) is.null(x) || (length(x) == 1L && (is.na(x) || (is.character(x) && !nzchar(trimws(x)))))
field_pairs <- function(x) tags$dl(class = "pairs", lapply(names(x), function(name) {
  value <- x[[name]]
  tagList(tags$dt(gsub("_", " ", name, fixed = TRUE)), tags$dd(if (blank(value)) "Unknown" else as.character(value)))
}))
data_table <- function(headers, rows) {
  # Mobile cards repeat column names next to the corresponding cells.
  rows <- lapply(rows, function(row) {
    row$children <- Map(function(cell, name) htmltools::tagAppendAttributes(cell, `data-column`=name),
                        row$children, headers)
    row
  })
  div(class="table-scroll", tags$table(class="record-table",
    tags$thead(tags$tr(lapply(headers, function(h) tags$th(scope="col",h)))), tags$tbody(rows)))
}
page_controls <- function(prefix, offset, has_next) {
  if (!offset && !has_next) return(NULL)
  div(class = "pager-bar",
      if (offset > 0) actionButton(paste0(prefix, "_prev"), "Previous"),
      if (has_next) actionButton(paste0(prefix, "_next"), "Next"))
}

mount_workspace <- function(input, output, session, db, zone) {
  ctx <- list(channel = "shiny", client = substr(session$request$HTTP_USER_AGENT %||% "Shiny browser", 1, 200))
  call <- function(name, args = object()) dispatch_tool(db, name, args, ctx)
  db_version <- reactivePoll(900, session, function() change_version(db), function() change_version(db))
  last_save <- reactiveVal(NULL)
  version <- function() { last_save(); db_version() }
  selected_id <- reactiveVal(NULL)
  page <- reactiveVal(0L)
  history_page <- reactiveVal(0L)
  form <- reactiveVal(NULL)
  pending <- reactiveVal(NULL)
  observeEvent(input$performed_day, {
    choices <- quarter_hours(input$performed_day, zone)
    updateSelectInput(session,"performed_slot",choices=choices,
                      selected=time_slot(choices, isolate(input$performed_slot), zone))
  })
  observeEvent(input$search, {page(0L); history_page(0L)}, ignoreInit = TRUE)
  observeEvent(page(), history_page(0L), ignoreInit = TRUE)
  observeEvent(input$groups_next, page(page() + 20L), ignoreInit = TRUE)
  observeEvent(input$groups_prev, page(max(0L, page() - 20L)), ignoreInit = TRUE)
  observeEvent(input$history_next, history_page(history_page() + 20L), ignoreInit = TRUE)
  observeEvent(input$history_prev, history_page(max(0L, history_page() - 20L)), ignoreInit = TRUE)
  observeEvent(input$pick_group, {selected_id(input$pick_group); history_page(0L)})
  inventory <- reactive(input$inventory %||% "active")
  output$remaining_action <- renderUI({
    if (inventory() != "active") return(NULL)
    version()
    if (length(call("get_reference_data",list(limit=1L))$suspensions))
      actionButton("action_seed_more",title_for[["seed_more"]],
                   title="Record another destination from an earlier passage.")
  })
  output$inventory_title <- renderUI(tags$h1(switch(inventory(), frozen = "Frozen stock", ended = "Ended cultures", "Current cultures")))
  observeEvent(input$inventory, {page(0L); history_page(0L); selected_id(NULL)}, ignoreInit = TRUE)
  stocks <- reactive({
    version()
    call("get_reference_data", list(limit=21L, offset=page()))$frozen_stocks
  })
  groups <- reactive({
    if (inventory() == "frozen") return(list())
    version()
    a <- list(limit = 21L, offset = page(), status = inventory())
    if (!blank(input$search)) a$search <- substr(input$search, 1, 120)
    call("list_cultures", a)$cultures
  })
  visible <- reactive(head(groups(), 20L))
  selected <- reactive({
    rows <- visible()
    if (!length(rows)) return(NULL)
    matches <- Filter(function(r) identical(r$id, selected_id()), rows)
    if (length(matches)) matches[[1L]] else rows[[1L]]
  })
  history <- reactive({
    row <- selected()
    if (is.null(row)) return(list(events=list(),parents=list()))
    version()
    call("get_culture_history", list(group_id = row$id, limit = 21L, offset = history_page()))
  })
  output$current_table <- renderUI({
    invalidateLater(60000, session)
    if (inventory() == "frozen") {
      if (!length(stocks())) return(p(class = "empty", "No frozen stock on this page."))
      return(data_table(c("Stock / cell line", "Remaining / frozen", "Location", "Source culture", "Action"),
        lapply(head(stocks(),20L), function(s) tags$tr(
          tags$td(s$label, tags$small(paste(s$cell_line, if (s$identified) "· identified vial" else "· vial group"))),
          tags$td(paste(s$remaining_vials, "/", s$initial_vials)), tags$td(s$storage_location),
          tags$td(tags$button(type="button", class="group-link", `data-source-id`=s$source_group_id, s$source_label)),
          tags$td(if (s$remaining_vials) tags$button(type="button", class="btn btn-default", `data-thaw-id`=s$id, "Thaw")
                  else "Exhausted")))))
    }
    rows <- visible()
    if (!length(rows)) return(p(class = "empty", if (inventory() == "ended") "No matching ended cultures." else if (blank(input$search))
      "No active cultures. Add a cell line and vessel under Reference data, then register a group."
      else "No cultures match this search."))
    data_table(c("Group / cell line", "Passage", "Quantity", "Conditions / location", "Time since start", "Last observation"),
      lapply(rows, function(r) tags$tr(class = if (r$id == selected()$id) "chosen" else "",
        tags$td(tags$button(type = "button", class = "group-link", `data-culture-id` = r$id, r$label),
                tags$small(paste(c(r$cell_line, r$clone), collapse = " / ")),
                if (r$status=="ended") tags$small(paste("Record",substr(r$id,1,8)))),
        tags$td(r$passage %||% "Unknown"), tags$td(paste(r$quantity, "×", r$vessel), tags$small(r$quantity_unit)),
        tags$td(paste(c(r$medium, r$treatment), collapse = " · "), tags$small(r$location)),
        tags$td(elapsed_time(r, zone)), tags$td(if (is.null(r$last_observed_at)) "No observation" else
          tagList(paste0(r$last_confluence_pct, "% · ", gsub("_", " ", r$last_scope)),
                  tags$small(local_time(r$last_observed_at, zone, TRUE)))))))
  })
  output$culture_pages <- renderUI(page_controls("groups", page(), length(if (inventory() == "frozen") stocks() else groups()) > 20L))
  output$details <- renderUI({
    r <- selected()
    if (is.null(r)) return(NULL)
    events <- history()$events
    tags$section(class = "panel-box detail",`data-group-id`=r$id,
      div(class = "detail-head", div(tags$h2(r$label), tags$p(paste(c(r$cell_line, r$clone, r$vessel), collapse = " · "))),
          if (r$status == "active") div(class = "actions culture-actions",
            actionButton("observe", "Observe", class="btn-primary"), actionButton("feed", "Feed"),
            actionButton("action_passage","Passage"),
            tags$details(class="more-actions", tags$summary(class="btn btn-default","More actions"),
              div(class="actions",
                if (r$quantity>1) actionButton("action_split_group","Split"),
                if (is.null(r$unit_id)) actionButton("action_identify", "Identify",
                  title=paste("Track one", r$quantity_unit, "by its physical label.")),
                actionButton("action_treat","Treat"),
                lapply(c("freeze","harvest_cells","harvest_supernatant","end"),
                  function(k) actionButton(paste0("action_",k),title_for[[k]])))))),
      if (!is.null(r$unit_id)) p(paste("Identified as",r$unit_label,"from",local_time(r$identified_at,zone))),
      if (length(history()$parents)) div(class="search-row",tags$strong("Source history"),lapply(history()$parents,function(parent)
        tags$button(type="button",class="group-link",`data-source-id`=parent$id,
          paste(parent$label,"·",parent$relation,"·",substr(parent$id,1,8))))),
      tags$h3("History"),
      data_table(c("Performed", "Operation", "Record", "Scope / quantity", "Entry"),
        lapply(head(events, 20L), function(e) tags$tr(
          tags$td(local_time(e$occurred_at, zone)), tags$td(switch(e$kind, observe = "Observation", feed = "Feed",
                                                                  register_group = "Group registered",title_for[[e$kind]])),
          tags$td(switch(e$kind, observe = paste0(e$confluence_pct, "% confluence · ", e$method, " (", e$value_basis, ")"),
                         feed = e$medium, register_group = r$vessel, if (e$kind %in% lifecycle_kinds) lifecycle_summary(e$kind,e$details,r$quantity_unit) else branch_summary(e$kind,e$details$changes)), tags$small(e$note),
            if (e$group_id == r$id && e$kind != "correct") tags$button(type="button", class="group-link", `data-correct-id`=e$id,"Correct")),
          tags$td(if (e$kind == "observe") paste(gsub("_", " ", e$scope),
                    if (!is.null(e$sampled_quantity)) paste0(" · ", e$sampled_quantity, " sampled"))
                  else if(e$kind %in% branch_kinds) "Group operation" else paste(e$target_quantity, r$quantity_unit)),
          tags$td(if (e$channel == "mcp") "MCP" else "Shiny", tags$small(e$performed_by))))),
      page_controls("history", history_page(), length(events) > 20L))
  })

  source_page <- reactiveVal(0L)
  source_id <- reactiveVal(NULL)
  observeEvent(input$read_source, {
    source_id(input$read_source); source_page(0L)
    showModal(modalDialog(title="Source group history",uiOutput("source_records"),footer=modalButton("Close"),fade=FALSE))
  })
  observeEvent(input$source_next,source_page(source_page()+20L))
  observeEvent(input$source_prev,source_page(max(0L,source_page()-20L)))
  output$source_records <- renderUI({
    req(source_id()); version()
    h <- call("get_culture_history",list(group_id=source_id(),offset=source_page(),limit=21L))
    tagList(data_table(c("Performed","Operation","Record"),lapply(head(h$events,20L),function(e)
      tags$tr(tags$td(local_time(e$occurred_at,zone)),tags$td(title_for[[e$kind]]),
              tags$td(if(e$kind=="observe") paste0(e$confluence_pct,"% · ",e$scope) else if (e$kind %in% lifecycle_kinds) lifecycle_summary(e$kind,e$details) else e$note)))),
      lapply(h$parents,function(parent) tags$button(type="button",class="group-link",`data-source-id`=parent$id,
        paste("Earlier source",parent$label,"·",substr(parent$id,1,8)))),page_controls("source",source_page(),length(h$events)>20L))
  })

  # Each query stays within the service page limit. Master pickers include older entries.
  all_masters <- function() {
    result <- list(cell_lines = list(), vessels = list(), suspensions=list())
    offset <- 0L
    repeat {
      batch <- call("get_reference_data", list(limit = 100L, offset = offset))
      for (k in names(result)) result[[k]] <- c(result[[k]], batch[[k]])
      if (max(lengths(batch[names(result)])) < 100L) return(result)
      offset <- offset + 100L
    }
  }
  observeEvent(input$masters, {
    m <- all_masters()
    showModal(modalDialog(title = "Reference data", fade = FALSE, footer = modalButton("Close"),
      tags$h3("Cell lines"), if (length(m$cell_lines)) tags$ul(lapply(m$cell_lines, function(x)
        tags$li(paste(c(x$name, x$clone), collapse = " / ")))) else p("No cell lines registered."),
      actionButton("add_line", "Register cell line"), tags$h3("Vessels"),
      if (length(m$vessels)) tags$ul(lapply(m$vessels, function(x) tags$li(paste(x$name, "·", x$unit))))
      else p("No vessels registered."), actionButton("add_vessel", "Register vessel")))
  })
  begin_form <- function(kind, row = NULL) {pending(NULL); form(list(kind = kind, group = row))}
  observeEvent(input$add_line, {
    begin_form("register_cell_line")
    record_modal("Register cell line", textInput("line_name", "Cell line name"),
      textInput("clone", "Clone (optional)"), textInput("source", "Source (optional)"),
      textAreaInput("note", "Note (optional)"))
  })
  observeEvent(input$add_vessel, {
    begin_form("register_vessel")
    record_modal("Register vessel", div(class="vessel-scope wide-field", field_grid(
      textInput("vessel_name", "Vessel name"),
      selectInput("unit", "Culture unit", c("Dish" = "dish", "Well" = "well", "Flask" = "flask"), selectize=FALSE),
      numericInput("area_cm2", tagList("Culture area per ", unit_text("dish"), " (cm², optional)"), NA, min=0),
      textInput("area_source", "Area source (required with area)"))))
  })
  observeEvent(input$new_group, {
    m <- all_masters()
    if (!length(m$cell_lines) || !length(m$vessels)) {info("Register a cell line and vessel under Reference data first."); return()}
    choices <- function(rows, label) stats::setNames(vapply(rows, `[[`, "", "id"), vapply(rows, label, ""))
    begin_form("register_group")
    unit <- m$vessels[[1]]$unit
    record_modal("Register group", div(class="vessel-scope wide-field", field_grid(
      textInput("label", "Group label"),
      selectInput("cell_line_id", "Cell line", choices(m$cell_lines, function(x) paste(c(x$name, x$clone), collapse = " / "))),
      vessel_picker("vessel_id",m$vessels), vessel_quantity("quantity", unit, 5L),
      selectInput("precision", "Culture start", c("Unknown" = "unknown", "Date only" = "date", "Exact time" = "second")),
      numericInput("passage", "Passage (optional)", NA, min = 0, step = 1),
      conditionalPanel("input.precision === 'date'",dateInput("started_on", "Start date",value=format(Sys.time(),"%Y-%m-%d",tz=zone))),
      conditionalPanel("input.precision === 'second'", textInput("started_at", "Start time with UTC offset", placeholder = local_input_time(zone))),
      extra_fields("Seeding and identification",
        numericInput("seed_live_per_unit",tagList("Initial live cells per ",unit_text(unit)),NA,min=0),
        textInput("unit_label","Physical label (single vessel)"), textInput("passage_source","Passage source")),
      extra_fields("Culture conditions", textInput("medium","Medium"),textInput("treatment","Treatment"),textInput("location","Location")),
      record_notes())))
  })
  event_form <- function(kind) {
    r <- req(selected())
    begin_form(kind, r)
    record_modal(paste(title_for[[kind]], "·", r$label),
      performed_input(zone),
      if (kind == "observe") tagList(
        confluence_slider("confluence_pct", "Confluence (%)"),
        selectInput("scope", "Observation scope", c("Representative" = "representative", "Group estimate" = "group_estimate",if(!is.null(r$unit_id)) c("Individual"="individual")),selectize=FALSE),
        numericInput("sampled_quantity", "Vessels observed (optional)", 1, min = 1, max = r$quantity),
        textInput("method", "Method", "Visual estimate"),
        selectInput("value_basis", "Value basis", c("Estimate" = "estimate", "Measured" = "measured")))
      else textInput("medium", "Medium used", r$medium %||% ""),
      record_notes())
  }
  observeEvent(input$observe, event_form("observe"))
  observeEvent(input$feed, event_form("feed"))

  for (action in c("freeze","harvest_cells","harvest_supernatant","end")) local({
    kind <- action
    observeEvent(input[[paste0("action_",kind)]], {
      row <- req(selected())
      begin_form(kind, row)
      record_modal(paste(title_for[[kind]], "·", row$label), lifecycle_inputs(kind, row, zone))
    }, ignoreInit = TRUE)
  })
  thaw_form <- function(stock=NULL) {
    m <- all_masters()
    if (!length(m$cell_lines) || !length(m$vessels)) {
      info("Register a cell line and destination vessel under Reference data first.")
      return()
    }
    external <- is.null(stock)
    begin_form("thaw")
    form(list(kind="thaw", stock_id=stock$id, external=external))
    record_modal(if (external) "Thaw external vials" else paste("Thaw ·", stock$label),
      if (external) tagList(
        textInput("external_source","External vial label, lot or source"),
        selectInput("cell_line_id","Cell line", stats::setNames(vapply(m$cell_lines,`[[`,"","id"),
          vapply(m$cell_lines,function(l) paste(c(l$name,l$clone),collapse=" / "), ""))),
        numericInput("passage", "Passage on vial (optional)", NA, min=0, step=1)),
      numericInput("vials", if (external) "Vials thawed" else paste0("Vials to thaw (",stock$remaining_vials," available)"),
                   1L, min=1L, max=stock$remaining_vials %||% NA, step=1L),
      performed_input(zone),
      tags$section(class="vessel-scope inset-section wide-field", tags$h3("Seeding destination"),
        field_grid(textInput("label","New culture label"), vessel_picker("vessel_id",m$vessels,"Seed into"),
                   vessel_quantity("quantity",m$vessels[[1]]$unit))),
      extra_fields("Culture conditions",textInput("medium","Medium"),textInput("treatment","Treatment"),
                   textInput("location","Culture location")), record_notes())
  }
  observeEvent(input$external_thaw, thaw_form())
  observeEvent(input$pick_stock, {
    matches <- Filter(function(stock) stock$id == input$pick_stock, stocks())
    req(length(matches), matches[[1]]$remaining_vials > 0)
    thaw_form(matches[[1]])
  })
  observeEvent(input$pick_correction, {
    row <- req(selected())
    matches <- Filter(function(e) e$id == input$pick_correction && e$group_id == row$id, history()$events)
    req(length(matches))
    event <- matches[[1]]
    begin_form("correct", row)
    form(list(kind = "correct", group = row, event_id = event$id))
    fields <- c(if (event$kind == "observe") c("Confluence (%)" = "confluence_pct"), "Event note" = "note")
    record_modal(paste("Correct record ·", row$label),
      p(paste(title_for[[event$kind]], "·", local_time(event$occurred_at, zone))),
      selectInput("field", "Field to correct", fields, selectize = FALSE),
      if (event$kind == "observe") conditionalPanel("input.field === 'confluence_pct'",
        confluence_slider("replacement_pct", "Corrected confluence (%)", event$confluence_pct)),
      conditionalPanel("input.field === 'note'", textAreaInput("replacement_note", "Corrected note", event$note %||% "")),
      textInput("reason", "Reason for correction"), textInput("performed_by", "Corrected by (optional)"))
  })

  dest_ids <- reactiveVal(integer())
  next_row <- reactiveVal(1L)
  pool_options <- reactiveVal(list())
  branch_form <- function(kind) {
    row <- if (kind != "seed_more") req(selected())
    m <- all_masters()
    if (kind == "seed_more" && !length(m$suspensions)) {
      info("No earlier passage is available for additional seeding.")
      return()
    }
    if (kind == "passage") {
      parents <- list()
      repeat {
        batch <- call("list_cultures",list(limit=100L,offset=length(parents)))$cultures
        parents <- c(parents,batch)
        if (length(batch)<100L) break
      }
      pool_options(Filter(function(x) x$id!=row$id,parents))
    }
    unit <- row$quantity_unit %||% "vessel"
    matching <- Filter(function(v) identical(v$name,row$vessel), m$vessels)
    source_vessel <- if (length(matching)) matching[[1]]$id
    begin_form(kind,row)
    form(list(kind=kind,group=row,vessels=m$vessels,source_unit=unit,source_vessel=source_vessel))
    ids <- seq_len(if (kind == "split_group") 2L else 1L)
    dest_ids(ids)
    next_row(length(ids)+1L)
    title <- paste(c(title_for[[kind]], row$label), collapse=" · ")
    if (kind == "passage") {
      collect <- tags$section(id="collection_section",class="collection-section",
        tags$h3("Collection and count"),
        field_grid(performed_input(zone),
          numericInput("harvested", paste("Harvested",unit_name(unit,TRUE)),1,min=1,max=row$quantity,step=1),
          wide_field(radioButtons("count_mode","Counter reading (cells/mL)",
            c("Uncounted"="", "Live"="live","Total"="total"),selected="",inline=TRUE)),
          conditionalPanel("input.count_mode === 'live' || input.count_mode === 'total'", class="wide-field",
            field_grid(numericInput("concentration","Concentration (cells/mL)",NA,min=0),
                       numericInput("viability_pct","Viability (%)",NA,min=0,max=100))),
          extra_fields("Counting details",
            wide_field(numericInput("volume_ml","Cell suspension in tube (mL, optional)",NA,min=0,step="any"),
              tags$small(class="field-hint","Total after resuspension, before counting or seeding.")),
            wide_field(numericInput("consumed_ul",counting_volume_label,NA,min=0,step="any"),
              tags$small(class="field-hint","Amount used up by the count.")),
            conditionalPanel("input.count_mode === 'live' || input.count_mode === 'total'",class="wide-field",
              field_grid(numericInput("uncorrected_dilution","Unapplied dilution factor",1,min=1),
                textInput("instrument","Counter or method"),
                wide_field(textInput("counted_at","Count time, if different (with UTC offset)"))))),
          if (length(pool_options())) extra_fields("Pool additional groups",
            wide_field(selectizeInput("extra_parents","Other groups collected into this suspension",
              choices=stats::setNames(vapply(pool_options(),`[[`,"","id"),vapply(pool_options(),`[[`,"","label")),multiple=TRUE)),
            wide_field(uiOutput("pool_counts"))))
      )
      record_modal(title, div(class="passage-sheet wide-field", `data-stage`="collection",
        div(class="passage-steps",role="group",`aria-label`="Passage form sections",
          tags$button(type="button",`data-passage-step`="collection",`aria-controls`="collection_section",
                      `aria-pressed`="true","Collection & count"),
          tags$button(type="button",`data-passage-step`="seeding",`aria-controls`="seeding_section",
                      `aria-pressed`="false","Seeding")),
        div(class="passage-columns", collect,destination_editor(kind,m$vessels,unit,source_vessel,row))),
        record_notes(), wide=TRUE, steps=TRUE)
    } else {
      record_modal(title, performed_input(zone),
        if (kind=="seed_more") selectInput("suspension_id","Suspension from an earlier passage",stats::setNames(
          vapply(m$suspensions,`[[`,"","id"),vapply(m$suspensions,function(x)
            paste(x$source,local_time(x$collected_at,zone,TRUE),substr(x$id,1,8),sep=" · "), ""))),
        if (kind=="identify") tagList(
          textInput("label",paste("Label on the",unit)),
          wide_field(tags$small(class="field-hint",
            paste0("Use the ID written on this ",unit," to track it individually from the selected time. ",
                   "Earlier observations stay with the source group.")))),
        if (kind=="treat") textInput("treatment","New treatment"),
        if (kind %in% c("split_group","seed_more"))
          wide_field(destination_editor(kind,m$vessels,unit,source_vessel)),
        record_notes())
    }
  }
  output$pool_counts <- renderUI(field_grid(lapply(input$extra_parents,function(id) {
    match <- Filter(function(r) r$id==id,pool_options())
    if (length(match)) numericInput(paste0("harvest_",id),paste("Harvested from",match[[1]]$label),1L,min=1,max=match[[1]]$quantity)
  })))
  observeEvent(input$add_output, {
    f <- req(form())
    if (length(dest_ids()) >= 50L) {info("Up to 50 destinations per operation."); return()}
    i <- next_row()
    next_row(i+1L)
    dest_ids(c(dest_ids(),i))
    appendTab("destination_tabs", destination_tab(i,f$kind,f$vessels,f$source_unit,f$source_vessel), select=TRUE)
  })
  observeEvent(input$remove_output, {
    ids <- dest_ids()
    minimum <- if (form()$kind=="split_group") 2L else 1L
    i <- as.integer(req(input$destination_tabs))
    if (!i %in% ids || length(ids) <= minimum) return()
    remaining <- setdiff(ids,i)
    dest_ids(remaining)
    removeTab("destination_tabs",target=as.character(i))
    updateTabsetPanel(session,"destination_tabs",selected=as.character(tail(remaining,1L)))
  })
  for (action in branch_kinds) local({
    kind <- action
    observeEvent(input[[paste0("action_",kind)]],branch_form(kind),ignoreInit=TRUE)
  })

  observeEvent(input$preview, {
    f <- req(form())
    req(is.null(pending()))
    keys <- setdiff(names(operation_schemas[[f$kind]]$properties), c("kind", "group_id"))
    op <- list(kind = f$kind)
    if (!is.null(f$group)) op$group_id <- f$group$id
    if (f$kind == "thaw" && !isTRUE(f$external)) {
      op$stock_id <- f$stock_id
      keys <- setdiff(keys, c("external_source","cell_line_id","passage"))
    }
    if (f$kind == "correct") {
      op$event_id <- f$event_id
      keys <- setdiff(keys, if (identical(input$field,"note")) "replacement_pct" else "replacement_note")
    }
    keys <- setdiff(keys, c("stock_id", "event_id"))
    if (f$kind %in% c("split_group","passage","seed_more")) {
      fields <- if(f$kind=="split_group") split_destination$properties else destination$properties
      op$outputs <- lapply(dest_ids(),function(i) {
        prefix <- paste0("dest_",i,"_")
        vals <- lapply(names(fields), function(k) {
          if (k == "dose") k <- if (identical(input[[paste0(prefix,"mode")]],"live_cells")) "cells" else "ratio"
          input[[paste0(prefix,k)]]
        })
        Filter(function(x) !blank(x), stats::setNames(vals,names(fields)))
      })
    }
    if (f$kind=="passage" && length(pool_options()) && length(input$extra_parents))
      op$additional_pooled_sources <- lapply(input$extra_parents,function(id) list(group_id=id,harvested=input[[paste0("harvest_",id)]]))
    for (key in setdiff(keys,c("outputs","additional_pooled_sources","occurred_at","consumed_ml"))) {
      if (f$kind=="passage" && blank(input$count_mode) && key %in% c("concentration","uncorrected_dilution","viability_pct","instrument","counted_at")) next
      if (key == "started_at" && input$precision != "second") next
      if (key == "started_on" && input$precision != "date") next
      input_key <- if (key == "name") switch(f$kind, register_cell_line = "line_name", register_vessel = "vessel_name") else key
      value <- input[[input_key]]
      if (!blank(value)) op[[key]] <- if (key=="started_on") as.character(value) else value
    }
    tryCatch({
      if (f$kind=="observe" && is.null(op$confluence_pct))
        invalid("confluence_pct","Choose a confluence value on the slider.")
      if ("occurred_at" %in% keys) op$occurred_at <- performed_value(input,zone)
      if (f$kind == "passage" && !blank(input$consumed_ul))
        op$consumed_ml <- microliters_to_ml(input$consumed_ul)
      draft <- call("preview_operation", list(operation = op))
      pending(list(id = draft$draft_id, key = new_id(db), label = op$label))
      values <- draft$operation[setdiff(names(draft$operation), c("kind", "group_id", "cell_line_id", "vessel_id"))]
      if (f$kind == "register_group" || isTRUE(f$external)) {
        m <- all_masters()
        line <- Filter(function(x) x$id == op$cell_line_id, m$cell_lines)[[1]]
        vessel <- Filter(function(x) x$id == op$vessel_id, m$vessels)[[1]]
        values <- c(list(cell_line = paste(c(line$name, line$clone), collapse = " / "), vessel = vessel$name), values)
      }
      if (!is.null(values$occurred_at)) {
        values$performed_at <- local_time(values$occurred_at,zone)
        values$occurred_at <- NULL
      }
      entered <- field_pairs(values[setdiff(names(values),c("outputs","additional_pooled_sources","suspension_id","stock_id","event_id","consumed_ml"))])
      show_review(paste("Preview ·", title_for[[f$kind]]),
        if (!is.null(f$group)) p(paste(f$group$label, "· revision", draft$expected_revision)),
        if (f$kind %in% lifecycle_kinds) lifecycle_summary(f$kind, draft, f$group$quantity_unit),
        if(f$kind %in% branch_kinds) branch_summary(f$kind,draft$changes),
        if (f$kind %in% c(branch_kinds,lifecycle_kinds))
          tags$details(class="extra-fields", tags$summary("Entered values"), entered) else entered,
        lapply(draft$warnings,function(w) p(class="record-warning",w)),
        if (f$kind == "observe") p("One observation will be added to this group."))
    }, cultr_error = function(e) {
      field <- if (identical(e$field, "consumed_ml")) counting_volume_label else e$field
      info(paste(field, e$message, sep=" — "), TRUE)
    })
  })
  resume_editing <- function() {
    pending(NULL)
    removeUI(selector="#record-review", immediate=TRUE)
    session$sendCustomMessage("cultr-focus","preview")
  }
  observeEvent(input$edit_record, resume_editing())
  observeEvent(input$commit, {
    draft <- req(pending())
    tryCatch({
      saved <- call("commit_operation", list(draft_id = draft$id, request_id = draft$key))
      last_save(saved$request_id)
      if (saved$kind %in% c("thaw","register_group")) updateSelectInput(session,"inventory",selected="active")
      if (saved$kind == "register_group") {
        selected_id(saved$entity_id); page(0L); history_page(0L)
        updateTextInput(session, "search", value = draft$label)
      }
      if (length(saved$children)) {
        first <- saved$children[[1]]; selected_id(first$group_id); page(0L); history_page(0L)
        updateTextInput(session,"search",value=first$label)
      }
      pending(NULL); removeModal(); info("Record saved.")
    }, cultr_error = function(e) {resume_editing(); info(e$message, TRUE)})
  })
}
