library(shiny)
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
              actionButton("action_seed_more","Seed from suspension"), actionButton("masters", "Reference data"), actionButton("new_group", "Register group", class = "btn-primary"))),
      tags$section(class = "panel-box", `aria-label` = "Active groups",
        div(class = "search-row",
          selectInput("inventory", "Inventory", c("Active cultures" = "active", "Frozen stock" = "frozen", "Ended cultures" = "ended"), selectize = FALSE),
          conditionalPanel("input.inventory !== 'frozen'", textInput("search", "Find a culture", placeholder = "Group, cell line, clone or location"))),
        uiOutput("current_table"), uiOutput("culture_pages")),
      uiOutput("details"))
  )
}

title_for <- c(register_cell_line = "Register cell line", register_vessel = "Register vessel",
               register_group = "Register group", observe = "Record observation", feed = "Record feed", passage="Passage", split_group="Split group", identify="Identify vessel", treat="Treat", seed_more="Seed from suspension", lifecycle_titles)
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
  inventory <- reactive(input$inventory %||% "active")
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
                tags$small(paste(c(r$cell_line, r$clone), collapse = " / "))),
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
    tags$section(class = "panel-box detail",
      div(class = "detail-head", div(tags$h2(r$label), tags$p(paste(c(r$cell_line, r$clone, r$vessel), collapse = " · "))),
          if (r$status == "active") div(class = "actions", actionButton("action_passage","Passage"), if (r$quantity>1) actionButton("action_split_group","Split"),
            if (is.null(r$unit_id)) actionButton("action_identify","Identify"), actionButton("action_treat","Treat"),
            lapply(c("freeze","harvest_cells","harvest_supernatant","end"), function(k) actionButton(paste0("action_",k),title_for[[k]])), actionButton("feed", "Feed"), actionButton("observe", "Observe", class = "btn-primary"))),
      if (!is.null(r$unit_id)) p(paste("Identified as",r$unit_label,"from",local_time(r$identified_at,zone))),
      if (length(history()$parents)) div(class="search-row",tags$strong("Source history"),lapply(history()$parents,function(parent)
        tags$button(type="button",class="group-link",`data-source-id`=parent$id,paste(parent$label,"·",parent$relation)))),
      tags$h3("History"),
      data_table(c("Performed", "Operation", "Record", "Scope / quantity", "Entry"),
        lapply(head(events, 20L), function(e) tags$tr(
          tags$td(local_time(e$occurred_at, zone)), tags$td(switch(e$kind, observe = "Observation", feed = "Feed",
                                                                  register_group = "Group registered",title_for[[e$kind]])),
          tags$td(switch(e$kind, observe = paste0(e$confluence_pct, "% confluence · ", e$method, " (", e$value_basis, ")"),
                         feed = e$medium, register_group = r$vessel, if (e$kind %in% lifecycle_kinds) lifecycle_summary(e$kind,e$details) else branch_summary(e$kind,e$details$changes)), tags$small(e$note),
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
        paste("Earlier source",parent$label))),page_controls("source",source_page(),length(h$events)>20L))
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
      numericInput("seed_live_per_unit","Initial live cells per unit (optional)",NA,min=0),
      textInput("unit_label","Physical unit label (single vessel, optional)"),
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
        selectInput("scope", "Observation scope", c("Representative" = "representative", "Group estimate" = "group_estimate",if(!is.null(r$unit_id)) c("Individual"="individual")),selectize=FALSE),
        numericInput("sampled_quantity", "Vessels observed (optional)", 1, min = 1, max = r$quantity),
        textInput("method", "Method", "Visual estimate"),
        selectInput("value_basis", "Value basis", c("Estimate" = "estimate", "Measured" = "measured")))
      else textInput("medium", "Medium used", r$medium %||% ""),
      textInput("performed_by", "Performed by (optional)"), textAreaInput("note", "Note (optional)"))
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
  observeEvent(input$pick_stock, {
    matches <- Filter(function(stock) stock$id == input$pick_stock, stocks())
    req(length(matches), matches[[1]]$remaining_vials > 0)
    stock <- matches[[1]]
    begin_form("thaw")
    form(list(kind = "thaw", stock_id = stock$id))
    vessels <- all_masters()$vessels
    record_modal(paste("Thaw ·", stock$label), p(paste(stock$remaining_vials, "vials available")),
      textInput("occurred_at", "Performed at (with UTC offset)", local_input_time(zone)),
      numericInput("vials", "Vials to thaw", 1L, min = 1L, max = stock$remaining_vials, step = 1L),
      textInput("label", "New culture label"),
      selectInput("vessel_id", "Destination vessel", stats::setNames(vapply(vessels, `[[`, "", "id"), vapply(vessels, `[[`, "", "name"))),
      numericInput("quantity", "Occupied destination vessels", 1L, min = 1L, step = 1L),
      textInput("medium", "Medium (optional)"), textInput("treatment", "Treatment (optional)"),
      textInput("location", "Culture location (optional)"), textInput("performed_by", "Performed by (optional)"),
      textAreaInput("note", "Note (optional)"))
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
        numericInput("replacement_pct", "Corrected confluence (%)", event$confluence_pct, min = 0, max = 100)),
      conditionalPanel("input.field === 'note'", textAreaInput("replacement_note", "Corrected note", event$note %||% "")),
      textInput("reason", "Reason for correction"), textInput("performed_by", "Corrected by (optional)"))
  })

  dest_count <- reactiveVal(0L)
  vessel_options <- reactiveVal(character())
  pool_options <- reactiveVal(list())
  branch_form <- function(kind) {
    r <- if (kind!="seed_more") req(selected())
    begin_form(kind,r)
    m <- all_masters()
    vessels <- stats::setNames(vapply(m$vessels,`[[`,"","id"),vapply(m$vessels,`[[`,"","name"))
    vessel_options(vessels)
    if (kind=="seed_more" && !length(m$suspensions)) {info("No suspension has a remaining balance."); return()}
    if (kind=="passage") {
      parents <- list()
      repeat {
        batch <- call("list_cultures",list(limit=100L,offset=length(parents)))$cultures
        parents <- c(parents,batch)
        if (length(batch)<100L) break
      }
      pool_options(Filter(function(x) x$id!=r$id,parents))
    }
    k <- if (kind=="split_group") 2L else 1L
    dest_count(k)
    record_modal(paste(title_for[[kind]],r$label %||% "",sep=" · "),
      textInput("occurred_at","Performed at (with UTC offset)",local_input_time(zone)),
      if (kind=="seed_more") selectInput("suspension_id","Reference suspension",stats::setNames(
        vapply(m$suspensions,`[[`,"","id"),vapply(m$suspensions,function(x)
          paste(x$source,local_time(x$collected_at,zone),substr(x$id,1,8),sep=" · "), ""))),
      if (kind=="identify") textInput("label","Physical unit label (also the new group label)"),
      if (kind=="treat") textInput("treatment","New treatment"),
      if (kind=="passage") tagList(
        numericInput("harvested","Vessels actually harvested from selected group",1,min=1,max=r$quantity,step=1),
        if (length(pool_options())) selectizeInput("extra_parents","Additional groups physically pooled (optional)",
          choices=stats::setNames(vapply(pool_options(),`[[`,"","id"),vapply(pool_options(),`[[`,"","label")),multiple=TRUE),
        uiOutput("pool_counts"), numericInput("volume_ml","Full reference volume (mL)",NA,min=0),
        numericInput("consumed_ml","Sampling volume already consumed (mL, optional)",NA,min=0),
        selectInput("count_mode","Counter input",c("Uncounted"="", "Live cells/mL"="live","Total cells/mL"="total"),selectize=FALSE),
        conditionalPanel("input.count_mode !== ''",numericInput("concentration","Displayed concentration (cells/mL)",NA,min=0),
          numericInput("viability_pct","Viability (%, optional)",NA,min=0,max=100),
          numericInput("uncorrected_dilution","Outstanding dilution factor",1,min=1),
          textInput("instrument","Counter / method (optional)"),textInput("counted_at","Counted at (defaults to operation time)"))),
      if (kind %in% c("split_group","seed_more","passage")) tagList(
        div(id="destination_rows",lapply(seq_len(k),destination_inputs,kind=kind,vessels=vessels)),
        actionButton("add_output","Add destination")),
      textInput("performed_by","Performed by (optional)"),textAreaInput("note","Note (optional)"))
  }
  output$pool_counts <- renderUI(lapply(input$extra_parents,function(id) {
    match <- Filter(function(r) r$id==id,pool_options())
    if (length(match)) numericInput(paste0("harvest_",id),paste("Harvested from",match[[1]]$label),1L,min=1,max=match[[1]]$quantity)
  }))
  observeEvent(input$add_output,{
    k <- dest_count()+1L
    if(k>50L) {info("Up to 50 destinations per operation."); return()}
    dest_count(k)
    insertUI("#destination_rows",where="beforeEnd",ui=destination_inputs(k,form()$kind,vessel_options()))
  })
  for (action in branch_kinds) local({
    kind <- action
    observeEvent(input[[paste0("action_",kind)]],branch_form(kind),ignoreInit=TRUE)
  })

  observeEvent(input$preview, {
    f <- req(form())
    keys <- setdiff(names(operation_schemas[[f$kind]]$properties), c("kind", "group_id"))
    op <- list(kind = f$kind)
    if (!is.null(f$group)) op$group_id <- f$group$id
    if (f$kind == "thaw") op$stock_id <- f$stock_id
    if (f$kind == "correct") {
      op$event_id <- f$event_id
      keys <- setdiff(keys, if (identical(input$field,"note")) "replacement_pct" else "replacement_note")
    }
    keys <- setdiff(keys, c("stock_id", "event_id"))
    if (f$kind %in% c("split_group","passage","seed_more")) {
      fields <- if(f$kind=="split_group") split_destination$properties else destination$properties
      op$outputs <- lapply(seq_len(dest_count()),function(i) {
        vals <- lapply(names(fields), function(k) input[[paste0("dest_",i,"_",k)]])
        Filter(function(x) !blank(x), stats::setNames(vals,names(fields)))
      })
    }
    if (f$kind=="passage" && length(pool_options()) && length(input$extra_parents))
      op$additional_pooled_sources <- lapply(input$extra_parents,function(id) list(group_id=id,harvested=input[[paste0("harvest_",id)]]))
    for (key in setdiff(keys,c("outputs","additional_pooled_sources"))) {
      if (f$kind=="passage" && blank(input$count_mode) && key %in% c("concentration","uncorrected_dilution","viability_pct","instrument","counted_at")) next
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
        field_pairs(values[setdiff(names(values),c("outputs","additional_pooled_sources","suspension_id"))]),
        if (f$kind %in% lifecycle_kinds) lifecycle_summary(f$kind, draft),
        if(f$kind %in% branch_kinds) branch_summary(f$kind,draft$changes),
        lapply(draft$warnings,p), if (f$kind == "observe") p("One observation will be added to this group."),
        footer = tagList(modalButton("Cancel"), actionButton("commit", "Save record", class = "btn-primary"))))
    }, cultr_error = function(e) info(paste(e$field, e$message, sep = " — "), TRUE))
  })
  observeEvent(input$commit, {
    draft <- req(pending())
    tryCatch({
      saved <- call("commit_operation", list(draft_id = draft$id, request_id = draft$key))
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
    }, cultr_error = function(e) {pending(NULL); removeModal(); info(e$message, TRUE)})
  })
}
