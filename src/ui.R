library(shiny)
source("src/help_content.R", local=TRUE)
source("src/help_ui.R", local=TRUE)
source("src/form_ui.R", local=TRUE)
source("src/branch_ui.R", local=TRUE)
source("src/lifecycle_ui.R", local=TRUE)
source("src/history_ui.R", local=TRUE)
source("src/lineage_ui.R", local=TRUE)
source("src/compare_ui.R", local=TRUE)
source("src/export_ui.R", local=TRUE)
source("src/backup_ui.R", local=TRUE)
source("src/culture_grid.R", local=TRUE)
source("src/plans_ui.R", local=TRUE)
source("src/plan_record_ui.R", local=TRUE)

zone_offset_label <- function(zone, at = Sys.time()) {
  offset <- format(at, "%z", tz = zone)
  if (offset == "+0000") return("TZ: UTC")
  minutes <- substr(offset, 4, 5)
  paste0("TZ: UTC", substr(offset, 1, 1), as.integer(substr(offset, 2, 3)),
         if (minutes != "00") paste0(":", minutes))
}
local_time <- function(x, zone, compact = FALSE, show_zone = FALSE) {
  if (is.null(x)) return("Unknown")
  date <- nchar(x)==10L
  pattern <- if (show_zone) "%Y-%m-%d %H:%M %Z" else "%Y-%m-%d %H:%M"
  shown <- format(as.POSIXct(x,format="%Y-%m-%dT%H:%M:%SZ",tz="UTC"),pattern,tz=zone)
  shown[date] <- x[date]
  if (!compact) return(shown)
  paste0(month.abb[as.integer(substr(shown,6,7))]," ",substr(shown,9,10),
         ifelse(date,"",paste0(", ",substr(shown,12,16))))
}
local_input_time <- function(zone) {
  sub("([+-][0-9]{2})([0-9]{2})$", "\\1:\\2", format(Sys.time(), "%Y-%m-%dT%H:%M%z", tz = zone))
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

app_page <- function(zone=display_zone()) {
  styles <- c("style","lineage","culture_grid","compare","compare_chart","export","plans","plans_views",
              "plans_editor","plans_dates","plans_print","plans_amounts","backup","help","tooltips")
  scripts <- c("compare_match","compare_chart","export","compare","plans_views","plans_dates","plans_amounts",
               "plans_editor","plans_templates","plans_print","plan_record","plans","forms","lineage","backup",
               "help","tooltips")
  fluidPage(lang = "en", title = "Cultr | Current cultures",
    tags$head(tags$meta(name = "viewport", content = "width=device-width, initial-scale=1, interactive-widget=resizes-content"),
      lapply(paste0("src/",styles,".css"), shiny::includeCSS),
      lapply(paste0("src/",scripts,".js"), shiny::includeScript),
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
        const reference = e.target.closest('[data-reference-id]');
        if (reference) Shiny.setInputValue('pick_reference', {
          id: reference.dataset.referenceId, kind: reference.dataset.kind
        }, {priority:'event'});
        const correction = e.target.closest('[data-correct-id]');
        const passage = e.target.closest('[data-passage-group]');
        const lineage = e.target.closest('.lineage-summary')?.dataset.selectedId;
        if (passage) Shiny.setInputValue('pick_passage', {
          id: passage.dataset.passageGroup, source: !!passage.closest('#source_records'), lineage
        }, {priority:'event'});
        if (correction) Shiny.setInputValue('pick_correction', {
          id: correction.dataset.correctId, source: !!correction.closest('#source_records'), lineage,
          compare: !!correction.closest('.compare-record')
        }, {priority:'event'});
        const source = e.target.closest('[data-source-id]');
        if (source) Shiny.setInputValue('read_source', {
          id: source.dataset.sourceId, nested: !!source.closest('#source_records')
        }, {priority:'event'});
        const order = e.target.closest('[data-history-order]');
        if (order) Shiny.setInputValue('order_history', {
          order: order.dataset.historyOrder, source: !!order.closest('#source_records')
        }, {priority:'event'});
        const b = e.target.closest('button') || e.target.closest('.culture-card')?.querySelector('[data-culture-id]');
        if (b?.dataset.cultureId) Shiny.setInputValue('pick_group', b.dataset.cultureId, {priority:'event'});
      });"))),
    tags$header(class = "mast", div(class = "mast-inner", tags$span(class = "brand", "Cultr"),
      plans_nav(),
      tags$span(class = "mast-zone shiny-text-output", id = "zone_offset", title = zone, zone_offset_label(zone)),
      tags$details(class="display-options", tags$summary("Options",
        tags$span(id="backup_warning",hidden="hidden",role="img",'aria-label'="Backup failed",title="Backup failed","!")),
        div(class="option-menu",
          tags$label("Cell count format",tags$select(id="cell_format",class="form-control",
            tags$option(value="scientific","5.0E5"),tags$option(value="grouped","500,000"),
            tags$option(value="power","5.0 x 10^5"),tags$option(value="compact","500K / 1M"))),
          tags$button(id="backup_open",type="button","Backup & restore",'aria-controls'="backup_page"))),
      help_button(id="help_open"))),
    tags$main(class = "workspace",
      div(id="culture_workspace",
      conditionalPanel("!output.group_view || output.group_view === 'inventory'", id="inventory_page",
      div(class = "toolbar", div(uiOutput("inventory_title")),
          div(class = "actions",
              actionButton("masters", "Reference data"),
              uiOutput("remaining_action", inline=TRUE),
              conditionalPanel("input.inventory === 'frozen'",
                actionButton("external_thaw","Thaw external vials",class="btn-primary")),
              conditionalPanel("input.inventory !== 'frozen'",
                actionButton("new_group", "Register group", class = "btn-primary")))),
      tags$section(class = "panel-box", `aria-label` = "Active groups",
        div(class = "search-row inventory-filters",
          selectInput("inventory", "Inventory", c("Active cultures" = "active", "Frozen stock" = "frozen", "Ended cultures" = "ended"), selectize = FALSE),
          conditionalPanel("input.inventory !== 'frozen'", class="culture-search",
            textInput("search", "Find a culture", placeholder = "Group, cell line, clone or location"),
            tags$button(type="button",id="clear-search",`aria-label`="Clear culture search",title="Clear search","×")),
          conditionalPanel("input.inventory !== 'frozen'", class="culture-sort",
            selectInput("culture_sort","Sort by",culture_sorts,selectize=FALSE)),
          conditionalPanel("input.inventory === 'active'",class="culture-switch",culture_view_control())),
        uiOutput("current_table"), uiOutput("culture_pages")),
      uiOutput("details")),
      conditionalPanel("output.group_view === 'lineage'", id="lineage_page", lineage_page()),
      conditionalPanel("output.group_view === 'compare'", id="compare_page", compare_page())),
      plans_page(), export_dialog(), backup_page()),
    help_page()
  )
}

title_for <- c(register_cell_line = "Register cell line", register_vessel = "Register vessel",
               edit_cell_line="Edit cell line",edit_vessel="Edit vessel",
               register_group = "Register group", observe = "Record observation", feed = "Record feed", passage="Passage", split_group="Split group", identify="Identify vessel", treat="Treat", seed_more="Record additional seeding", lifecycle_titles)
form_footer <- function(steps=FALSE) tagList(modalButton("Cancel"),
  if (steps) tags$button(type="button", class="btn btn-primary step-next",
                        `data-passage-step`="seeding", "Next: seeding"),
  actionButton("preview", "Preview changes", class = "btn-primary"))
record_modal <- function(title, ..., topic, wide=FALSE, steps=FALSE) {
  showModal(modalDialog(div(class="record-form field-grid", ...), title=help_title(title,topic),
    size=if (wide) "l" else "m", fade=FALSE, footer=form_footer(steps)))
}
info <- function(message, error = FALSE) showNotification(message, type = if (error) "error" else "message",
                                                          duration = if (error) 10 else 4)
blank <- function(x) is.null(x) || (length(x) == 1L && (is.na(x) || (is.character(x) && !nzchar(normalize_text(x)))))
field_pairs <- function(x) tags$dl(class = "pairs", lapply(names(x), function(name) {
  value <- x[[name]]
  count <- name %in% c("seed_live_per_unit","cells_per_vial","concentration") || grepl("^(total|live|dead)_cells(_ml)?$",name)
  tagList(tags$dt(gsub("_", " ", name, fixed = TRUE)), tags$dd(if (blank(value)) "Unknown" else
    if (count) cell_count(value) else as.character(value)))
}))
reference_diff <- function(previous,replacement) {
  changed <- Filter(function(key) json(previous[[key]])!=json(replacement[[key]]),names(previous))
  lapply(changed,function(key) p(paste(gsub("_"," ",key),"·",previous[[key]] %||% "(empty)","→",
                                          replacement[[key]] %||% "(empty)")))
}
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

edit_record_button <- function(event, group_id) {
  if (event$kind=="correct") return(NULL)
  tags$button(type="button", class="group-link", `data-correct-id`=event$id,
    if (event$group_id==group_id) "Edit record" else "Edit linked record")
}

# Build the same operation from a Shiny input object or a plain list of form values.
form_operation <- function(f,input,zone,dest_ids=integer(),pool_ids=character()) {
  kind <- f$kind
  keys <- setdiff(names(operation_schemas[[kind]]$properties),
                  c("kind","group_id","stock_id","event_id","reference_id"))
  op <- list(kind=kind)
  if (!is.null(f$group)) op$group_id <- f$group$id
  if (kind %in% reference_edits) op$reference_id <- f$reference_id
  if (kind=="thaw" && !isTRUE(f$external)) {
    op$stock_id <- f$stock_id
    keys <- setdiff(keys,c("external_source","cell_line_id","passage"))
  }
  if (kind=="correct") {
    op$event_id <- f$event_id
    op$field <- if (isTRUE(f$passage_only)) "passage" else req(input$field)
    if (!isTRUE(f$passage_only) && !op$field %in% f$target$fields)
      invalid("field","Use Edit passage on the group you want to correct.")
    op <- c(op,edit_values(input,zone,f$target,op$field))
    keys <- c("reason","performed_by")
  }
  if (kind=="passage") {
    if (!is.null(f$group[["passage"]])) keys <- setdiff(keys,"destination_passage")
    if (blank(input$count_mode))
      keys <- setdiff(keys,c("concentration","uncorrected_dilution","viability_pct","instrument","counted_at"))
    if (length(pool_ids)) op$additional_pooled_sources <- lapply(pool_ids,function(id)
      list(group_id=id,harvested=input[[paste0("harvest_",id)]]))
    if (!blank(input$consumed_ul)) op$consumed_ml <- microliters_to_ml(input$consumed_ul)
  }
  if (kind=="freeze") {
    keys <- setdiff(keys,names(vial_fields))
    op <- c(op,vial_values(input))
  }
  if (kind %in% c("split_group","passage","seed_more")) {
    fields <- if (kind=="split_group") split_destination$properties else destination$properties
    op$outputs <- lapply(dest_ids,function(i) {
      prefix <- paste0("dest_",i,"_")
      vals <- lapply(names(fields),function(k) {
        if (k=="dose") k <- if (identical(input[[paste0(prefix,"mode")]],"live_cells")) "cells" else "ratio"
        input[[paste0(prefix,k)]]
      })
      Filter(function(x) !blank(x),stats::setNames(vals,names(fields)))
    })
  }
  for (key in setdiff(keys,c("outputs","additional_pooled_sources","occurred_at","consumed_ml"))) {
    if (key=="started_at" && !identical(input$precision,"second")) next
    if (key=="started_on" && !identical(input$precision,"date")) next
    input_key <- if (key=="name") switch(kind,edit_cell_line=,register_cell_line="line_name",
      edit_vessel=,register_vessel="vessel_name") else key
    value <- input[[input_key]]
    if (!blank(value)) op[[key]] <- if (key=="started_on") as.character(value) else value
  }
  if (kind %in% harvest_kinds && !is.null(op$volume_ml)) {
    op$display_volume_unit <- req(input$volume_unit)
    op$volume_ml <- volume_in_ml(op$volume_ml,op$display_volume_unit)
  }
  if (kind=="observe" && is.null(op$confluence_pct))
    invalid("confluence_pct","Choose a confluence value on the slider.")
  if ("occurred_at" %in% keys) op$occurred_at <- performed_value(input,zone)
  op
}

mount_workspace <- function(input, output, session, db, zone) {
  mount_export(input,output,session,db,zone)
  ctx <- list(channel = "shiny", client = substr(session$request$HTTP_USER_AGENT %||% "Shiny browser", 1, 200))
  output$zone_offset <- renderText({
    invalidateLater(60000, session)
    zone_offset_label(zone)
  })
  call <- function(name, args = object()) dispatch_tool(db, name, args, ctx)
  # A local commit and the next poll observe the same revision. Publish it
  # only once so the next poll doesn't reset a newly opened history entry.
  version <- reactiveVal(change_version(db))
  observe({
    invalidateLater(900,session)
    version(change_version(db))
  })
  session$userData$stock_names <- reactive({version(); stock_names(db,zone)})
  selected_id <- reactiveVal(NULL)
  page <- reactiveVal(0L)
  history_page <- reactiveVal(0L)
  history_order <- reactiveVal("asc")
  form <- reactiveVal(NULL)
  pending <- reactiveVal(NULL)
  observeEvent(input$performed_day, {
    choices <- quarter_hours(input$performed_day, zone)
    updateSelectInput(session,"performed_slot",choices=time_choices(choices))
  })
  observeEvent(input$search, {page(0L); history_page(0L)}, ignoreInit = TRUE)
  observeEvent(input$culture_sort, {page(0L); history_page(0L)}, ignoreInit = TRUE)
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
    a <- list(limit = 21L, offset = page(), status = inventory(),sort=input$culture_sort %||% culture_sorts[[1]])
    # A pasted spreadsheet row is a filter. Keep stored fields strictly validated.
    search <- normalize_text(gsub(single_line_separators, " ", input$search %||% ""))
    if (!is.na(search) && nzchar(search)) a$search <- substr(search, 1, 120)
    call("list_cultures", a)$cultures
  })
  visible <- reactive(head(groups(), 20L))
  # Filtering the inventory can leave the selected row unchanged, including
  # when a newly saved group's label arrives in the search box a moment later.
  selected <- reactiveVal(NULL)
  observe({
    rows <- visible()
    matches <- Filter(function(r) identical(r$id, selected_id()), rows)
    selected(if (length(matches)) matches[[1L]] else if (length(rows)) rows[[1L]])
  },priority=10)
  history <- reactive({
    row <- selected()
    if (is.null(row)) return(list(events=list(),parents=list()))
    version()
    call("get_culture_history", list(group_id=row$id,order=history_order(),limit=21L,offset=history_page()))
  })
  output$current_table <- renderUI({
    invalidateLater(60000, session)
    if (inventory() == "frozen") {
      if (!length(stocks())) return(p(class = "empty", "No frozen stock on this page."))
      return(data_table(c("Stock / cell line", "Remaining / frozen", "Location", "Source culture", "Action"),
        lapply(head(stocks(),20L), function(s) tags$tr(
          tags$td(stock_display(s$label,s$id), tags$small(paste(s$cell_line, if (s$identified) "· identified vial" else "· vial group"))),
          tags$td(paste(s$remaining_vials, "/", s$initial_vials),tags$small(vial_description(s))), tags$td(s$storage_location %||% "—"),
          tags$td(tags$button(type="button", class="group-link", `data-source-id`=s$source_group_id, s$source_label)),
          tags$td(if (s$remaining_vials) tags$button(type="button", class="btn btn-default", `data-thaw-id`=s$id, "Thaw")
                  else "Exhausted")))))
    }
    rows <- visible()
    if (!length(rows)) return(p(class = "empty", if (inventory() == "ended") "No matching ended cultures." else if (blank(input$search))
      "No active cultures. Add a cell line and vessel under Reference data, then register a group."
      else "No cultures match this search."))
    if (inventory()=="active" && identical(input$culture_view,"grid"))
      return(culture_grid(rows,selected()$id,zone))
    data_table(c("Group / cell line", "Passage", "Quantity", "Conditions / location", "Time since start", "Last observation","View"),
      lapply(rows, function(r) tags$tr(class = if (r$id == selected()$id) "chosen" else "",
        tags$td(tags$button(type = "button", class = "group-link", `data-culture-id` = r$id, r$label),
                tags$small(paste(c(r$cell_line, r$clone), collapse = " / ")),
                if (r$status=="ended") tags$small(paste("Record",substr(r$id,1,8)))),
        tags$td(r$passage %||% "Unknown"), tags$td(paste(r$quantity, "×", r$vessel), tags$small(r$quantity_unit)),
        tags$td(paste(c(r$medium,initial_treatment_label(r)),collapse=" · "),
                treatment_rows(r,zone),tags$small(r$location)),
        tags$td(elapsed_time(r, zone)), tags$td(if (is.null(r$last_observed_at)) "No observation" else
          tagList(paste0(r$last_confluence_pct, "% · ", gsub("_", " ", r$last_scope)),
                  tags$small(paste(c(local_time(r$last_observed_at, zone, TRUE),
                    if (r$last_observation_group_id!=r$id) paste("From",r$last_observation_group_label)),collapse=" · ")))),
        tags$td(group_views(r)))))
  })
  output$culture_pages <- renderUI(page_controls("groups", page(), length(if (inventory() == "frozen") stocks() else groups()) > 20L))
  output$details <- renderUI({
    r <- selected()
    if (is.null(r)) return(NULL)
    events <- history()$events
    tags$section(class = "panel-box detail",`data-group-id`=r$id,
      div(class = "detail-head", div(tags$h2(r$label),
          tags$p(paste(c(r$cell_line,r$clone,short_passage(r),paste(r$quantity,"×",r$vessel)),collapse=" · "))),
          if (r$status == "active") div(class = "actions culture-actions",
            culture_action("observe","Observe",class="btn-primary"), culture_action("feed","Feed"),
            culture_action("passage"),
            tags$details(class="more-actions", tags$summary(class="btn btn-default","More actions"),
              div(class="actions",
                if (is.null(r$unit_id)) culture_action("split_group","Split",
                  title="Move vessels to new groups or track a single vessel by label."),
                lapply(c("treat","freeze","harvest_cells","harvest_supernatant","end"),culture_action))))),
      if (r$status=="active") plan_next(r$id),
      if (!is.null(r$unit_id)) p(paste("Identified as",r$unit_label,"from",local_time(r$identified_at,zone))),
      if (length(history()$parents)) div(class="search-row",tags$strong("Source history"),lapply(history()$parents,function(parent)
        tags$button(type="button",class="group-link",`data-source-id`=parent$id,
          paste(parent$label,"·",parent$relation,"·",substr(parent$id,1,8))))),
      history_list(events,r,zone,order=history_order()),
      page_controls("history", history_page(), length(events) > 20L))
  })

  # Each source link opens a new level. Keep the previous group's ID,
  # page and order together, even when successive labels are identical.
  source_cursor <- reactiveVal(NULL)
  source_id <- reactive(req(source_cursor())$id)
  open_history <- function(cursor,title="Source group history") {
    source_cursor(cursor)
    showModal(modalDialog(title=help_title(title,"history"),uiOutput("source_records"),
      footer=tagList(actionButton("source_back","← Back"),modalButton("Close")),size="l",fade=FALSE))
  }
  observeEvent(input$read_source, {
    target <- input$read_source
    previous <- if (isTRUE(target$nested)) req(source_cursor())
    cursor <- list(id=target$id,page=0L,order=previous$order %||% history_order(),previous=previous)
    if (is.null(previous)) open_history(cursor) else source_cursor(cursor)
  })
  observeEvent(input$source_back, {
    previous <- req(source_cursor())$previous
    if (is.null(previous)) removeModal()
    source_cursor(previous)
  })
  observeEvent(input$order_history, {
    pick <- input$order_history
    req(pick$order %in% c("asc","desc"))
    if (isTRUE(pick$source)) {
      current <- req(source_cursor())
      current$order <- pick$order
      current$page <- 0L
      source_cursor(current)
    } else {
      history_order(pick$order)
      history_page(0L)
    }
  })
  move_source_page <- function(delta) {
    current <- req(source_cursor())
    current$page <- max(0L,current$page+delta)
    source_cursor(current)
  }
  observeEvent(input$source_next,move_source_page(20L))
  observeEvent(input$source_prev,move_source_page(-20L))
  source_history <- reactive({
    current <- req(source_cursor())
    version()
    call("get_culture_history",list(group_id=current$id,order=current$order,offset=current$page,limit=21L))
  })
  output$source_records <- renderUI({
    h <- source_history()
    row <- records(query(db,"SELECT g.id,g.label,v.name AS vessel,v.unit AS quantity_unit,e.passage
      FROM culture_groups g JOIN vessels v ON g.vessel_id=v.id JOIN group_episodes e ON g.id=e.group_id WHERE g.id=?",
      source_id()))[[1]]
    tagList(history_list(h$events,row,zone,source=TRUE,order=source_cursor()$order),
      lapply(h$parents,function(parent) tags$button(type="button",class="group-link",`data-source-id`=parent$id,
        paste("Earlier source",parent$label,"·",substr(parent$id,1,8)))),page_controls("source",source_cursor()$page,length(h$events)>20L))
  })

  group_context <- mount_group_views(input,output,session,db,zone,version,visible,selected,selected_id,
                                   history_page,history_order,source_cursor,open_history)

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
    reference_row_ui <- function(x,kind) div(class="reference-row",
      tags$span(paste(c(x$name,x$clone,x$unit),collapse=" · ")),
      tags$button(type="button",class="group-link",`data-reference-id`=x$id,`data-kind`=kind,"Edit"))
    showModal(modalDialog(title = help_title("Reference data","reference"), fade = FALSE, footer = modalButton("Close"),
      tags$h3("Cell lines"), if (length(m$cell_lines)) lapply(m$cell_lines,reference_row_ui,"edit_cell_line") else p("No cell lines registered."),
      actionButton("add_line", "Register cell line"), tags$h3("Vessels"),
      if (length(m$vessels)) lapply(m$vessels,reference_row_ui,"edit_vessel")
      else p("No vessels registered."), actionButton("add_vessel", "Register vessel")))
  })
  begin_form <- function(kind, row = NULL) {pending(NULL); form(list(kind = kind, group = row))}
  reference_form <- function(kind,id=NULL) {
    editing <- kind %in% reference_edits
    row <- if (editing) reference_row(db,kind,id)
    pending(NULL)
    form(list(kind=kind,reference_id=id,original=row))
    history <- if (editing) records(query(db,"SELECT * FROM reference_edits WHERE reference_id=? ORDER BY seq DESC",id))
    record_modal(title_for[[kind]],topic="reference",
      if (kind %in% c("register_cell_line","edit_cell_line")) tagList(
        textInput("line_name","Cell line name",row$name %||% ""),
        textInput("clone","Clone (optional)",row$clone %||% ""),textInput("source","Source (optional)",row$source %||% ""),
        textAreaInput("note","Note (optional)",row$note %||% "")) else
      div(class="vessel-scope wide-field", field_grid(
        textInput("vessel_name","Vessel name",row$name %||% ""),
        selectInput("unit","Culture unit",stats::setNames(vessel_units,tools::toTitleCase(vessel_units)),selected=row$unit,selectize=FALSE),
        numericInput("area_cm2",tagList("Culture area per ",unit_text(row$unit %||% "dish")," (cm², optional)"),row$area_cm2 %||% NA,min=0,step="any"),
        textInput("area_source","Area source (optional)",row$area_source %||% ""))),
      if (editing) wide_field(textInput("reason","Reason for edit (optional)")),
      if (length(history)) wide_field(tags$details(class="extra-fields",tags$summary("Edit history"),
        lapply(history,function(h) div(tags$strong(paste(c(local_time(h$recorded_at,zone),h$reason),collapse=" · ")),
          reference_diff(decode(h$before_json),decode(h$after_json)))))))
  }
  observeEvent(input$add_line,reference_form("register_cell_line"))
  observeEvent(input$add_vessel,reference_form("register_vessel"))
  observeEvent(input$pick_reference, {
    pick <- input$pick_reference
    req(pick$kind %in% reference_edits,scalar_text(pick$id))
    tryCatch(reference_form(pick$kind,pick$id),cultr_error=function(e) info(e$message,TRUE))
  })
  operation_modal <- function(title,...,scheduled=NULL) {
    record_modal(title,plan_record_bar(db,form(),scheduled),...,topic=operation_help(form()$kind))
  }
  register_form <- function(scheduled=NULL) {
    m <- all_masters()
    if (!length(m$cell_lines) || !length(m$vessels)) {info("Register a cell line and vessel under Reference data first."); return()}
    choices <- function(rows, label) stats::setNames(vapply(rows, `[[`, "", "id"), vapply(rows, label, ""))
    begin_form("register_group")
    unit <- m$vessels[[1]]$unit
    latest <- query(db, "SELECT label FROM culture_groups ORDER BY rowid DESC LIMIT 1")
    operation_modal("Register group", scheduled=scheduled, div(class="vessel-scope wide-field", field_grid(
      group_label_input(base=if (nrow(latest)) latest$label),
      selectInput("cell_line_id", "Cell line", choices(m$cell_lines, function(x) paste(c(x$name, x$clone), collapse = " / "))),
      vessel_picker("vessel_id",m$vessels), vessel_quantity("quantity", unit, 5L),
      selectInput("precision", "Culture start", c("Unknown" = "unknown", "Date only" = "date", "Date and time" = "second")),
      numericInput("passage", "Passage (optional)", NA, min = 0, step = 1),
      conditionalPanel("input.precision === 'date'",dateInput("started_on", "Start date",value=format(Sys.time(),"%Y-%m-%d",tz=zone))),
      conditionalPanel("input.precision === 'second'", textInput("started_at", "Start time with UTC offset", placeholder = local_input_time(zone))),
      extra_fields("Seeding and identification",
        count_input("seed_live_per_unit",tagList("Initial live cells per ",unit_text(unit))),
        textInput("unit_label","Physical label (single vessel)"), textInput("passage_source","Passage source")),
      extra_fields("Culture conditions", textInput("medium","Medium"),textInput("treatment","Initial treatment"),textInput("location","Location")),
      record_notes())))
  }
  observeEvent(input$new_group,register_form())
  event_form <- function(kind, r=req(selected()),scheduled=NULL) {
    begin_form(kind, r)
    operation_modal(paste(title_for[[kind]], "·", r$label),scheduled=scheduled,
      performed_input(zone),
      if (kind == "observe") tagList(
        confluence_slider("confluence_pct", "Confluence (%)"),
        selectInput("scope", "Observation scope", c("Representative" = "representative", "Group estimate" = "group_estimate",if(!is.null(r$unit_id)) c("Individual"="individual")),selectize=FALSE),
        numericInput("sampled_quantity", "Vessels observed (optional)", 1, min = 1, max = r$quantity),
        textInput("method", "Method (optional)", "Visual estimate"),
        selectInput("value_basis", "Value basis", c("Estimate" = "estimate", "Measured" = "measured")))
      else if (kind=="treat") textInput("treatment","Treatment")
      else textInput("medium", "Medium used (optional)", r$medium %||% ""),
      record_notes())
  }
  observeEvent(input$observe, event_form("observe"))
  observeEvent(input$feed, event_form("feed"))
  observeEvent(input$action_treat, event_form("treat"))

  lifecycle_form <- function(kind,row=req(selected()),scheduled=NULL) {
    begin_form(kind, row)
    operation_modal(paste(title_for[[kind]], "·", row$label), lifecycle_inputs(kind, row, zone),scheduled=scheduled)
  }
  for (action in c("freeze","harvest_cells","harvest_supernatant","end")) local({
    kind <- action
    observeEvent(input[[paste0("action_",kind)]],lifecycle_form(kind),ignoreInit=TRUE)
  })
  thaw_form <- function(stock=NULL,scheduled=NULL) {
    m <- all_masters()
    if (!length(m$cell_lines) || !length(m$vessels)) {
      info("Register a cell line and destination vessel under Reference data first.")
      return()
    }
    external <- is.null(stock)
    begin_form("thaw")
    form(list(kind="thaw", stock_id=stock$id, external=external))
    operation_modal(if (external) "Thaw external vials" else paste("Thaw ·", stock_display(stock$label,stock$id)),scheduled=scheduled,
      if (external) tagList(
        textInput("external_source","External vial label, lot or source (optional)"),
        selectInput("cell_line_id","Cell line", stats::setNames(vapply(m$cell_lines,`[[`,"","id"),
          vapply(m$cell_lines,function(l) paste(c(l$name,l$clone),collapse=" / "), ""))),
        numericInput("passage", "Passage on vial (optional)", NA, min=0, step=1)),
      numericInput("vials", if (external) "Vials thawed" else paste0("Vials to thaw (",stock$remaining_vials," available)"),
                   1L, min=1L, max=stock$remaining_vials %||% NA, step=1L),
      performed_input(zone),
      tags$section(class="vessel-scope inset-section wide-field", tags$h3("Seeding destination"),
        field_grid(group_label_input(title="New culture label",base=stock$source_label), vessel_picker("vessel_id",m$vessels,"Seed into"),
                   vessel_quantity("quantity",m$vessels[[1]]$unit))),
      extra_fields("Culture conditions",textInput("medium","Medium"),textInput("treatment","Initial treatment"),
                   textInput("location","Culture location")), record_notes())
  }
  observeEvent(input$external_thaw, thaw_form())
  observeEvent(input$pick_stock, {
    matches <- Filter(function(stock) stock$id == input$pick_stock, stocks())
    req(length(matches), matches[[1]]$remaining_vials > 0)
    thaw_form(matches[[1]])
  })
  edit_context <- function(pick) {
    if (isTRUE(pick$compare)) return(group_context$compare(pick$id))
    if (!is.null(pick$lineage)) return(group_context$lineage(pick$lineage))
    if (isTRUE(pick$source)) return(list(id=source_id(),events=source_history()$events))
    list(id=selected()$id,events=history()$events)
  }
  observeEvent(input$pick_passage, {
    pick <- input$pick_passage
    id <- edit_context(pick)$id
    req(identical(pick$id,id))
    row <- group_snapshot(db,id)
    # A newly split or seeded group may only have a linked creation event.
    birth <- query(db,"SELECT e.id FROM events e WHERE (e.group_id=? AND e.kind IN ('register_group','thaw'))
      OR EXISTS (SELECT 1 FROM group_relations r WHERE r.child_id=? AND r.event_id=e.id)
      ORDER BY e.rowid LIMIT 1",id,id)
    if (!nrow(birth)) {info("The original group record could not be found.",TRUE); return()}
    pending(NULL)
    form(list(kind="correct",group=row,event_id=birth$id,passage_only=TRUE,version=change_version(db)))
    record_modal(paste("Edit passage ·",row$label,"·",substr(id,1,8)),topic="passage-number",
      wide_field(numericInput("edit_passage","Passage number",row$passage %||% NA,min=0,step=1)),
      textInput("reason","Reason for edit (optional)"),textInput("performed_by","Edited by (optional)"))
  })
  observeEvent(input$pick_correction, {
    pick <- input$pick_correction
    current <- edit_context(pick)
    matches <- Filter(function(e) e$id == pick$id && e$kind != "correct",current$events)
    req(length(matches))
    event <- matches[[1]]
    row <- group_snapshot(db,event$group_id)
    target <- edit_target(db,event$id,row)
    if (current$id!=row$id) target$fields <- setdiff(target$fields,"passage")
    pending(NULL)
    form(list(kind="correct",group=row,event_id=event$id,target=target,version=change_version(db)))
    record_modal(paste("Edit record ·", row$label, "·", substr(row$id,1,8)),topic="corrections",
      wide_field(p(paste(title_for[[event$kind]], "·", local_time(event$occurred_at, zone)))),
      correction_inputs(target,zone))
  })

  dest_ids <- reactiveVal(integer())
  next_row <- reactiveVal(1L)
  pool_options <- reactiveVal(list())
  pool_ids <- reactiveVal(character())
  preset_choices <- function() {
    c("Choose a preset…"="", query(db,"SELECT name FROM counter_presets ORDER BY name")$name)
  }
  observeEvent(input$save_preset, {
    require_current_session(session)
    req(form()$kind=="passage", input$count_mode %in% c("live","total"))
    tryCatch({
      name <- save_counter_preset(db,input$preset_name,input$consumed_ul,input$uncorrected_dilution,input$instrument)
      updateSelectInput(session,"counter_preset",choices=preset_choices(),selected=name)
      updateTextInput(session,"preset_name",value="")
      info("Counting preset saved.")
    }, cultr_error=function(e) info(paste("Preset", e$field, "—", e$message),TRUE))
  })
  observeEvent(input$apply_preset, {
    req(form()$kind=="passage", input$counter_preset)
    preset <- records(query(db,"SELECT * FROM counter_presets WHERE name=?",input$counter_preset))
    req(length(preset))
    updateNumericInput(session,"consumed_ul",value=preset[[1]]$consumed_ul %||% NA_real_)
    updateNumericInput(session,"uncorrected_dilution",value=preset[[1]]$uncorrected_dilution)
    updateTextInput(session,"instrument",value=preset[[1]]$instrument %||% "")
  })
  # Split has one entry point, but identification still writes its own
  # event and checks both group names and physical labels.
  form_kind <- function(f) {
    if (f$kind=="split_group" && (f$group$quantity==1L || identical(input$split_mode,"identify"))) "identify" else f$kind
  }
  label_inputs <- function(kind) {
    switch(kind,
      register_group=, thaw=, identify="label",
      passage=, split_group=, seed_more=paste0("dest_", dest_ids(), "_label"))
  }
  # Read historical names once per database revision while the user types.
  stored_labels <- reactive({ version(); stored_group_labels(db) })
  observeEvent(input$auto_label, {
    f <- req(form())
    request <- input$auto_label
    kind <- form_kind(f)
    req(scalar_text(request$id),request$id %in% label_inputs(kind),scalar_text(request$token))
    tryCatch({
      next_label <- next_group_label(db,request$base,unlist(request$others,use.names=FALSE),kind=="identify")
      session$sendCustomMessage("cultr-auto-label",list(id=request$id,token=request$token,label=next_label))
    },cultr_error=function(e) info(e$message,TRUE))
  })
  observe({
    f <- req(form())
    kind <- form_kind(f)
    ids <- label_inputs(kind)
    if (!length(ids)) return()
    labels <- vapply(ids, function(id) normalize_text(input[[id]] %||% ""), "")
    repeated <- duplicated(tolower(labels)) | duplicated(tolower(labels), fromLast=TRUE)
    replaced <- character()
    if (f$kind == "passage") {
      if (isTRUE(input$harvested == f$group$quantity)) replaced <- f$group$id
      for (parent in pool_options()) {
        if (parent$id %in% input$extra_parents && isTRUE(input[[paste0("harvest_",parent$id)]] == parent$quantity))
          replaced <- c(replaced,parent$id)
      }
    }
    version()
    checks <- lapply(seq_along(ids), function(i) {
      label <- labels[[i]]
      status <- if (nchar(label) < 3L) "short" else if (nchar(label) > 120L) "long" else
        if (repeated[i]) "duplicate" else group_label_status(db, label, replaced, stored_labels())
      if (kind == "identify" && status == "available" &&
          nrow(query(db,"SELECT 1 FROM identified_units WHERE unit_label=?",label))) status <- "taken"
      message <- switch(status, short="", long="Use at most 120 characters.", taken="Label already in use.",
        duplicate="Already used in another destination.", reusable="Source label can be reused.", available="Label available.")
      list(id=ids[i],label=label,message=message,conflict=status %in% c("taken","duplicate","long"))
    })
    session$sendCustomMessage("cultr-labels", checks)
  })
  branch_form <- function(kind,row=if (kind != "seed_more") req(selected()),scheduled=NULL) {
    destinations <- scheduled$destinations
    m <- all_masters()
    if (kind == "seed_more" && !length(m$suspensions)) {
      info("No earlier passage is available for additional seeding.")
      return()
    }
    if (kind %in% c("passage","seed_more") && !length(m$vessels)) {
      info("Register a destination vessel under Reference data first.")
      return()
    }
    if (kind == "passage") {
      parents <- list()
      repeat {
        batch <- call("list_cultures",list(limit=100L,offset=length(parents)))$cultures
        parents <- c(parents,batch)
        if (length(batch)<100L) break
      }
      parents <- Filter(function(x) x$id!=row$id,parents)
      pool_options(stats::setNames(parents,vapply(parents,`[[`,"","id")))
      pool_ids(character())
    }
    unit <- row$quantity_unit %||% "vessel"
    matching <- Filter(function(v) identical(v$name,row$vessel), m$vessels)
    source_vessel <- if (length(matching)) matching[[1]]$id
    begin_form(kind,row)
    form(list(kind=kind,group=row,vessels=m$vessels,source_unit=unit,source_vessel=source_vessel))
    initial <- max(1L,length(destinations))
    dest_ids(seq_len(initial))
    next_row(initial+1L)
    title <- paste(c(title_for[[kind]], row$label), collapse=" · ")
    if (kind == "passage") {
      collect <- tags$section(id="collection_section",class="collection-section",
        tags$h3("Collection and count"),
        field_grid(performed_input(zone),
          harvest_quantity_input(row),
          if (is.null(row$passage)) extra_fields("Passage options",
            wide_field(numericInput("destination_passage","Passage number for new groups (optional)",NA,min=0,max=1000000,step=1))),
          wide_field(radioButtons("count_mode","Counter reading (cells/mL)",
            c("Uncounted"="", "Live"="live","Total"="total"),selected="",inline=TRUE)),
          conditionalPanel("input.count_mode === 'live' || input.count_mode === 'total'", class="wide-field",
            field_grid(count_input("concentration","Concentration (cells/mL)"),
                       numericInput("viability_pct","Viability (%)",NA,min=0,max=100))),
          wide_field(numericInput("volume_ml","Cell suspension (mL, total, optional)",NA,min=0,step="any")),
          extra_fields("Counting details",
            conditionalPanel("input.count_mode === 'live' || input.count_mode === 'total'",class="wide-field preset-row",
              selectInput("counter_preset","Counting preset",choices=preset_choices(),selectize=FALSE),
              actionButton("apply_preset","Apply")),
            wide_field(numericInput("consumed_ul",counting_volume_label,NA,min=0,step="any"),
              tags$small(class="field-hint","Amount used up by the count.")),
            conditionalPanel("input.count_mode === 'live' || input.count_mode === 'total'",class="wide-field",
              field_grid(numericInput("uncorrected_dilution","Dilution multiplier to apply",1,min=1,step="any"),
                textInput("instrument","Counter or method"),
                wide_field(tags$small(class="field-hint","Use 1 if the counter already corrected the reading for dilution.")),
                div(class="wide-field preset-row",
                  textInput("preset_name","New preset name"),
                  actionButton("save_preset","Save preset")),
                wide_field(tags$small(class="field-hint","Saves the counting volume, multiplier and counter or method.")),
                wide_field(textInput("counted_at","Count time, if different (with UTC offset)",placeholder=local_input_time(zone)))))),
          if (length(pool_options())) extra_fields("Pool additional groups",
            wide_field(selectizeInput("extra_parents","Other groups collected into this suspension",
              choices=stats::setNames(names(pool_options()),vapply(pool_options(),`[[`,"","label")),multiple=TRUE)),
            wide_field(div(id="pool_counts",class="field-grid"))))
      )
      operation_modal(title, scheduled=scheduled, div(class="passage-sheet wide-field", `data-stage`="collection",
        div(class="passage-steps",role="group",`aria-label`="Passage form sections",
          tags$button(type="button",`data-passage-step`="collection",`aria-controls`="collection_section",
                      `aria-pressed`="true","Collection & count"),
          tags$button(type="button",`data-passage-step`="seeding",`aria-controls`="seeding_section",
                      `aria-pressed`="false","Seeding")),
        div(class="passage-columns", collect,destination_editor(kind,m$vessels,unit,source_vessel,row,destinations))),
        record_notes(), wide=TRUE, steps=TRUE)
    } else {
      operation_modal(title, scheduled=scheduled, performed_input(zone),
        if (kind=="seed_more") selectInput("suspension_id","Suspension from an earlier passage",stats::setNames(
          vapply(m$suspensions,`[[`,"","id"),vapply(m$suspensions,function(x)
            paste(x$source,local_time(x$collected_at,zone,TRUE),substr(x$id,1,8),sep=" · "), ""))),
        if (kind=="split_group") split_inputs(row,m$vessels,unit,source_vessel),
        if (kind=="seed_more")
          wide_field(destination_editor(kind,m$vessels,unit,source_vessel,row)),
        record_notes())
    }
  }
  output$split_balance <- renderText({
    f <- req(form())
    req(f$kind=="split_group")
    row <- f$group
    quantities <- vapply(dest_ids(),function(i) input[[paste0("dest_",i,"_quantity")]] %||% NA_real_,0)
    if (anyNA(quantities) || any(quantities<1 | quantities!=floor(quantities))) return("Enter a positive whole number for each group.")
    remaining <- row$quantity-sum(quantities)
    if (remaining<0) return(paste("Exceeds available quantity by",-remaining))
    if (!remaining && length(quantities)==1L) return("Add another group or leave some in the source.")
    paste(row$label,"·",remaining,"of",row$quantity,unit_name(f$source_unit,TRUE),
          if (remaining) "remain" else "remain · source group ends")
  })
  # Leave existing inputs mounted, including empty or partially typed numbers.
  observeEvent(input$extra_parents, {
    req(form()$kind=="passage")
    ids <- intersect(input$extra_parents, names(pool_options()))
    for (id in setdiff(pool_ids(),ids)) removeUI(paste0("#harvest_",id,"_row"))
    for (id in setdiff(ids,pool_ids()))
      insertUI("#pool_counts",ui=harvest_quantity_input(pool_options()[[id]],pooled=TRUE))
    pool_ids(ids)
  }, ignoreNULL=FALSE, priority=1)
  add_destination <- function(label=NULL,amounts=NULL,select=TRUE) {
    f <- req(form())
    if (length(dest_ids()) >= 50L) {info("Up to 50 destinations per operation."); return()}
    i <- next_row()
    next_row(i+1L)
    dest_ids(c(dest_ids(),i))
    appendTab("destination_tabs", destination_tab(i,f$kind,f$vessels,f$source_unit,f$source_vessel,f$group,label,amounts),select=select)
  }
  observeEvent(input$add_output,add_destination())
  observeEvent(input$use_planned, {
    f <- req(form())
    req(is.null(pending()))
    tryCatch({
      item <- record_amount_item(db,input$planned_choice,f)
      apply_record_amounts(session,input,item,dest_ids(),function(label,amounts)
        add_destination(label,amounts,select=FALSE))
      f$plan_item <- item$id
      f$plan_revision <- item$revision
      form(f)
      info("Planned quantities copied. Review and adjust before saving.")
    },cultr_error=function(e) info(e$message,TRUE))
  })
  observeEvent(input$remove_output, {
    ids <- dest_ids()
    i <- as.integer(req(input$destination_tabs))
    if (!i %in% ids || length(ids) <= 1L) return()
    remaining <- setdiff(ids,i)
    dest_ids(remaining)
    removeTab("destination_tabs",target=as.character(i))
    updateTabsetPanel(session,"destination_tabs",selected=as.character(tail(remaining,1L)))
  })
  for (action in setdiff(branch_kinds,"identify")) local({
    kind <- action
    observeEvent(input[[paste0("action_",kind)]],branch_form(kind),ignoreInit=TRUE)
  })

  mount_plans(input,session,db,zone,version,function(item) {
    kind <- item$kind
    row <- plan_record_group(db,item)
    form(NULL)
    if (kind=="register_group") register_form(item)
    else if (kind=="thaw") thaw_form(scheduled=item)
    else if (kind %in% branch_kinds) branch_form(kind,row,item)
    else if (kind %in% lifecycle_kinds) lifecycle_form(kind,row,item)
    else event_form(kind,row,item)
    if (!is.null(form())) form(c(form(),list(plan_item=item$id,plan_revision=item$revision)))
  })

  observeEvent(input$preview, {
    require_current_session(session)
    f <- req(form())
    f$kind <- form_kind(f)
    req(is.null(pending()))
    tryCatch({
      op <- form_operation(f,input,zone,dest_ids(),pool_ids())
      if (f$kind=="correct" && (require_group(db,f$group$id)$revision != f$group$revision ||
          (op$field %in% inventory_fields && change_version(db)!=f$version)))
        invalid("record","Records changed. Reopen the record to review the latest values.")
      if (f$kind %in% reference_edits && !identical(f$original,reference_row(db,f$kind,f$reference_id)))
        invalid("record","Reference data changed. Reopen the record to see the latest values.")
      if (!is.null(f$plan_revision))
        plan_validate_revision(plan_item(db,f$plan_item),f$plan_revision)
      draft <- call("preview_operation", list(operation = op))
      links <- plan_link_preview(db,draft,f$plan_item)
      pending(list(id = draft$draft_id, key = new_id(db), label = draft$operation$label, links=links))
      values <- draft$operation[setdiff(names(draft$operation), c("kind", "group_id", "cell_line_id", "vessel_id"))]
      if (f$kind %in% harvest_kinds) {
        values$collected_volume <- collection_volume(values)
        values$volume_ml <- values$display_volume_unit <- NULL
      }
      if (f$kind == "register_group" || isTRUE(f$external)) {
        m <- all_masters()
        line <- Filter(function(x) x$id == op$cell_line_id, m$cell_lines)[[1]]
        vessel <- Filter(function(x) x$id == op$vessel_id, m$vessels)[[1]]
        values <- c(list(cell_line = paste(c(line$name, line$clone), collapse = " / "), vessel = vessel$name), values)
      }
      names(values)[names(values)=="occurred_at"] <- "performed_at"
      for (key in intersect(c("performed_at","started_at","counted_at"),names(values)))
        values[[key]] <- local_time(values[[key]],zone,show_zone=TRUE)
      entered <- field_pairs(values[setdiff(names(values),c("outputs","additional_pooled_sources","suspension_id","stock_id","event_id","consumed_ml","replacement_quantities","reference_id"))])
      show_review(paste("Preview ·", title_for[[f$kind]]),
        if (!is.null(f$group)) p(paste(f$group$label, "· revision", draft$expected_revision)),
        if (f$kind %in% lifecycle_kinds) lifecycle_summary(f$kind, draft, f$group$quantity_unit),
        if(f$kind %in% branch_kinds) branch_summary(f$kind,draft$changes),
        if (f$kind %in% reference_edits) tagList(
          reference_diff(draft$changes$previous,draft$changes$replacement),
          p(paste("Linked groups ·",draft$changes$groups)),if (!is.null(op$reason)) p(paste("Reason ·",op$reason))) else
        if (f$kind == "correct") tags$small(op$performed_by) else if (f$kind %in% c(branch_kinds,lifecycle_kinds))
          tags$details(class="extra-fields", tags$summary("Entered values"), entered) else entered,
        plan_link_controls(links),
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
    require_current_session(session)
    draft <- req(pending())
    tryCatch({
      choices <- plan_link_inputs(draft$links,input)
      saved <- dispatch_tool(db,"commit_operation",list(draft_id=draft$id,request_id=draft$key),
                             c(ctx,list(plan_links=choices)))
      version(change_version(db))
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
