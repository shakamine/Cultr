library(shiny)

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
    tags$head(tags$meta(name = "viewport", content = "width=device-width, initial-scale=1"),
      tags$style(HTML(paste(readLines("src/style.css"), collapse = "\n"))),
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
        const b = e.target.closest('[data-culture-id]');
        if (b) Shiny.setInputValue('pick_group', b.dataset.cultureId, {priority:'event'});
      });"))),
    tags$header(class = "mast", div(class = "mast-inner", tags$span(class = "brand", "Cultr"),
      tags$span(class = "mast-section", "Culture log"))),
    tags$main(class = "workspace",
      div(class = "toolbar", div(tags$h1("Current cultures")),
          div(class = "actions",
              actionButton("masters", "Reference data"), actionButton("new_group", "Register group", class = "btn-primary"))),
      tags$section(class = "panel-box", `aria-label` = "Active groups",
        div(class = "search-row", textInput("search", "Find a culture", placeholder = "Group, cell line, clone or location")),
        uiOutput("current_table"), uiOutput("culture_pages")),
      uiOutput("details"))
  )
}

title_for <- c(register_cell_line = "Register cell line", register_vessel = "Register vessel",
               register_group = "Register group", observe = "Record observation", feed = "Record feed")
form_footer <- function() tagList(modalButton("Cancel"), actionButton("preview", "Preview changes", class = "btn-primary"))
record_modal <- function(title, ...) showModal(modalDialog(..., title = title, size = "m", fade = FALSE,
                                                          footer = form_footer()))
info <- function(message, error = FALSE) showNotification(message, type = if (error) "error" else "message",
                                                          duration = if (error) 10 else 4)
blank <- function(x) is.null(x) || (length(x) == 1L && (is.na(x) || (is.character(x) && !nzchar(trimws(x)))))
field_pairs <- function(x) tags$dl(class = "pairs", lapply(names(x), function(name)
  tagList(tags$dt(gsub("_", " ", name, fixed = TRUE)), tags$dd(as.character(x[[name]] %||% "Unknown")))))
data_table <- function(headers, rows) div(class = "table-scroll", tags$table(class = "record-table",
  tags$thead(tags$tr(lapply(headers, tags$th))), tags$tbody(rows)))
page_controls <- function(prefix, offset, has_next) {
  if (!offset && !has_next) return(NULL)
  div(class = "pager-bar",
      if (offset > 0) actionButton(paste0(prefix, "_prev"), "Previous"),
      if (has_next) actionButton(paste0(prefix, "_next"), "Next"))
}

mount_workspace <- function(input, output, session, db, zone) {
  ctx <- list(channel = "shiny", client = substr(session$request$HTTP_USER_AGENT %||% "Shiny browser", 1, 200))
  call <- function(name, args = object()) dispatch_tool(db, name, args, ctx)
  version <- reactivePoll(900, session, function() change_version(db), function() change_version(db))
  selected_id <- reactiveVal(NULL)
  page <- reactiveVal(0L)
  history_page <- reactiveVal(0L)
  form <- reactiveVal(NULL)
  pending <- reactiveVal(NULL)
  observeEvent(input$search, {page(0L); history_page(0L)}, ignoreInit = TRUE)
  observeEvent(page(), history_page(0L), ignoreInit = TRUE)
  observeEvent(input$groups_next, page(page() + 20L), ignoreInit = TRUE)
  observeEvent(input$groups_prev, page(max(0L, page() - 20L)), ignoreInit = TRUE)
  observeEvent(input$history_next, history_page(history_page() + 20L), ignoreInit = TRUE)
  observeEvent(input$history_prev, history_page(max(0L, history_page() - 20L)), ignoreInit = TRUE)
  observeEvent(input$pick_group, {selected_id(input$pick_group); history_page(0L)})
  groups <- reactive({
    version()
    a <- list(limit = 21L, offset = page())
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
    if (is.null(row)) return(list())
    version()
    call("get_culture_history", list(group_id = row$id, limit = 21L, offset = history_page()))$events
  })
  output$current_table <- renderUI({
    invalidateLater(60000, session)
    rows <- visible()
    if (!length(rows)) return(p(class = "empty", if (blank(input$search))
      "No active cultures. Add a cell line and vessel under Reference data, then register a group."
      else "No cultures match this search."))
    data_table(c("Group / cell line", "Passage", "Quantity", "Conditions / location", "Time since start", "Last observation"),
      lapply(rows, function(r) tags$tr(class = if (r$id == selected()$id) "chosen" else "",
        tags$td(tags$button(type = "button", class = "group-link", `data-culture-id` = r$id, r$label),
                tags$small(paste(c(r$cell_line, r$clone), collapse = " / "))),
        tags$td(r$passage %||% "Unknown"), tags$td(paste(r$quantity, "×", r$vessel), tags$small(r$quantity_unit)),
        tags$td(paste(c(r$medium, r$treatment), collapse = " · "), tags$small(r$location)),
        tags$td(elapsed_time(r, zone)), tags$td(if (is.null(r$last_observed_at)) "No observation" else
          tagList(paste0(r$last_confluence_pct, "% · ", gsub("_", " ", r$last_scope)),
                  tags$small(local_time(r$last_observed_at, zone, TRUE)))))))
  })
  output$culture_pages <- renderUI(page_controls("groups", page(), length(groups()) > 20L))
  output$details <- renderUI({
    r <- selected()
    if (is.null(r)) return(NULL)
    events <- history()
    tags$section(class = "panel-box detail",
      div(class = "detail-head", div(tags$h2(r$label), tags$p(paste(c(r$cell_line, r$clone, r$vessel), collapse = " · "))),
          div(class = "actions", actionButton("feed", "Feed"), actionButton("observe", "Observe", class = "btn-primary"))),
      tags$h3("History"),
      data_table(c("Performed", "Operation", "Record", "Scope / quantity", "Entry"),
        lapply(head(events, 20L), function(e) tags$tr(
          tags$td(local_time(e$occurred_at, zone)), tags$td(switch(e$kind, observe = "Observation", feed = "Feed",
                                                                  register_group = "Group registered")),
          tags$td(switch(e$kind, observe = paste0(e$confluence_pct, "% confluence · ", e$method, " (", e$value_basis, ")"),
                         feed = e$medium, register_group = r$vessel), tags$small(e$note)),
          tags$td(if (e$kind == "observe") paste(gsub("_", " ", e$scope),
                    if (!is.null(e$sampled_quantity)) paste0(" · ", e$sampled_quantity, " sampled"))
                  else paste(e$target_quantity, r$quantity_unit)),
          tags$td(if (e$channel == "mcp") "MCP" else "Shiny", tags$small(e$performed_by))))),
      page_controls("history", history_page(), length(events) > 20L))
  })

  # Each query stays within the service page limit. Master pickers include older entries.
  all_masters <- function() {
    result <- list(cell_lines = list(), vessels = list())
    offset <- 0L
    repeat {
      batch <- call("get_reference_data", list(limit = 100L, offset = offset))
      for (k in names(result)) result[[k]] <- c(result[[k]], batch[[k]])
      if (max(length(batch$cell_lines), length(batch$vessels)) < 100L) return(result)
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
    record_modal("Register vessel", textInput("vessel_name", "Vessel name"),
      selectInput("unit", "Culture unit", c("Dish" = "dish", "Well" = "well", "Flask" = "flask")),
      numericInput("area_cm2", "Culture area per unit (cm², optional)", NA, min = 0),
      textInput("area_source", "Area source (required with area)"))
  })
  observeEvent(input$new_group, {
    m <- all_masters()
    if (!length(m$cell_lines) || !length(m$vessels)) {info("Register a cell line and vessel under Reference data first."); return()}
    choices <- function(rows, label) stats::setNames(vapply(rows, `[[`, "", "id"), vapply(rows, label, ""))
    begin_form("register_group")
    record_modal("Register group", textInput("label", "Group label"),
      selectInput("cell_line_id", "Cell line", choices(m$cell_lines, function(x) paste(c(x$name, x$clone), collapse = " / "))),
      selectInput("vessel_id", "Vessel", choices(m$vessels, function(x) x$name)),
      numericInput("quantity", "Unidentified vessels or occupied wells", 5L, min = 1L, step = 1L),
      selectInput("precision", "Culture start", c("Unknown" = "unknown", "Date only" = "date", "Exact time" = "second")),
      conditionalPanel("input.precision === 'date'", textInput("started_on", "Start date", placeholder = "YYYY-MM-DD")),
      conditionalPanel("input.precision === 'second'", textInput("started_at", "Start time with UTC offset", placeholder = local_input_time(zone))),
      numericInput("passage", "Passage (optional)", NA, min = 0, step = 1),
      textInput("passage_source", "Passage source (optional)"),
      textInput("medium", "Medium (optional)"), textInput("treatment", "Treatment (optional)"),
      textInput("location", "Location (optional)"), textInput("performed_by", "Performed by (optional)"),
      textAreaInput("note", "Registration note (optional)"))
  })
  event_form <- function(kind) {
    r <- req(selected())
    begin_form(kind, r)
    record_modal(paste(title_for[[kind]], "·", r$label),
      textInput("occurred_at", "Performed at (with UTC offset)", local_input_time(zone)),
      if (kind == "observe") tagList(
        numericInput("confluence_pct", "Confluence (%)", NA, min = 0, max = 100),
        selectInput("scope", "Observation scope", c("Representative" = "representative", "Group estimate" = "group_estimate")),
        numericInput("sampled_quantity", "Vessels observed (optional)", 1, min = 1, max = r$quantity),
        textInput("method", "Method", "Visual estimate"),
        selectInput("value_basis", "Value basis", c("Estimate" = "estimate", "Measured" = "measured")))
      else textInput("medium", "Medium used", r$medium %||% ""),
      textInput("performed_by", "Performed by (optional)"), textAreaInput("note", "Note (optional)"))
  }
  observeEvent(input$observe, event_form("observe"))
  observeEvent(input$feed, event_form("feed"))

  observeEvent(input$preview, {
    f <- req(form())
    keys <- setdiff(names(operation_schemas[[f$kind]]$properties), c("kind", "group_id"))
    op <- list(kind = f$kind)
    if (!is.null(f$group)) op$group_id <- f$group$id
    for (key in keys) {
      if (key == "started_at" && input$precision != "second") next
      if (key == "started_on" && input$precision != "date") next
      input_key <- if (key == "name") switch(f$kind, register_cell_line = "line_name", register_vessel = "vessel_name") else key
      value <- input[[input_key]]
      if (!blank(value)) op[[key]] <- value
    }
    tryCatch({
      draft <- call("preview_operation", list(operation = op))
      pending(list(id = draft$draft_id, key = new_id(db), label = op$label))
      values <- draft$operation[setdiff(names(draft$operation), c("kind", "group_id", "cell_line_id", "vessel_id"))]
      if (f$kind == "register_group") {
        m <- all_masters()
        line <- Filter(function(x) x$id == op$cell_line_id, m$cell_lines)[[1]]
        vessel <- Filter(function(x) x$id == op$vessel_id, m$vessels)[[1]]
        values <- c(list(cell_line = paste(c(line$name, line$clone), collapse = " / "), vessel = vessel$name), values)
      }
      showModal(modalDialog(title = paste("Preview ·", title_for[[f$kind]]), fade = FALSE,
        if (!is.null(f$group)) p(paste(f$group$label, "· revision", draft$expected_revision)),
        field_pairs(values), if (f$kind == "observe") p("One observation will be added to this group."),
        footer = tagList(modalButton("Cancel"), actionButton("commit", "Save record", class = "btn-primary"))))
    }, cultr_error = function(e) info(paste(e$field, e$message, sep = " — "), TRUE))
  })
  observeEvent(input$commit, {
    draft <- req(pending())
    tryCatch({
      saved <- call("commit_operation", list(draft_id = draft$id, request_id = draft$key))
      if (saved$kind == "register_group") {
        selected_id(saved$entity_id); page(0L); history_page(0L)
        updateTextInput(session, "search", value = draft$label)
      }
      pending(NULL); removeModal(); info("Record saved.")
    }, cultr_error = function(e) {pending(NULL); removeModal(); info(e$message, TRUE)})
  })
}
