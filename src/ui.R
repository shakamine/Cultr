library(shiny)
source("src/help_ui.R", local=TRUE)
source("src/form_ui.R", local=TRUE)
source("src/quick_entry.R", local=TRUE)
source("src/branch_ui.R", local=TRUE)
source("src/lifecycle_ui.R", local=TRUE)
source("src/preview_ui.R", local=TRUE)
source("src/edit_ui.R", local=TRUE)
source("src/history_ui.R", local=TRUE)
source("src/history_plan_ui.R", local=TRUE)
source("src/lineage_ui.R", local=TRUE)
source("src/compare_ui.R", local=TRUE)
source("src/workspace_ui.R", local=TRUE)
source("src/export_ui.R", local=TRUE)
source("src/backup_ui.R", local=TRUE)
source("src/ai_settings_ui.R", local=TRUE)
source("src/ai_chat_ui.R", local=TRUE)
source("src/ai_record.R", local=TRUE)
source("src/culture_grid.R", local=TRUE)
source("src/stock_ui.R", local=TRUE)
source("src/saved_notice.R", local=TRUE)
source("src/reference_ui.R", local=TRUE)
source("src/plans_ui.R", local=TRUE)
source("src/plan_record_ui.R", local=TRUE)
source("src/archive_ui.R", local=TRUE)

time_zone_label <- function(zone, at = Sys.time()) {
  name <- format(at, "%Z", tz = zone)
  # Some zones have only a numeric abbreviation, such as +0545.
  if (!grepl("[A-Za-z]",name)) {
    offset <- format(at, "%z", tz = zone)
    minutes <- substr(offset,4,5)
    name <- paste0("UTC",substr(offset,1,1),as.integer(substr(offset,2,3)),
                   if (minutes!="00") paste0(":",minutes))
  }
  paste("Time zone:",name)
}
app_icon <- "cultr-assets/cultr.png"
app_brand <- function() {
  tags$button(type="button",class="brand",`aria-label`="Cultr home, Current cultures",title="Current cultures",
              tags$img(src=app_icon, alt="", width=32, height=32), "Cultr")
}

app_page <- function(zone=display_zone(),ai_enabled=FALSE,ai_logging=FALSE) {
  styles <- c("theme","style","feedback","preview","lineage","culture_grid","stock","reference","compare","compare_chart","export","plans","plans_views",
              "plans_editor","plans_quick","plans_grid","plans_dates","plans_print","plans_amounts","backup","help","tooltips","branch","history","history_plan","archive","quick_entry","workspace")
  scripts <- c("theme","feedback","compare_match","compare_chart","export","compare","plans_views","plans_dates","plans_amounts",
               "plans_quick","plans_grid","plans_reuse","plans_editor","plans_paper","plans_print","plan_record","plans","forms","lineage","backup",
               "help","tooltips","operator","history_plan","history","edit","archive","area_guide","quick_entry","saved_notice","stock","recovery")
  if (ai_enabled) {
    styles <- c(styles,"ai_settings","ai_chat")
    scripts <- c(scripts,"ai_ask","ai_history","ai_markdown","ai_form","ai_draft","ai_record","ai_chat","ai_settings")
  }
  fluidPage(lang = "en", title = "Cultr | Current cultures",
    tags$head(tags$meta(name = "viewport", content = "width=device-width, initial-scale=1, interactive-widget=resizes-content"),
      tags$link(rel="icon", type="image/png", href=app_icon),
      lapply(paste0("src/",styles,".css"), shiny::includeCSS),
      if (ai_enabled) tags$script(src="cultr-assets/marked-17.0.5/marked.umd.js",defer=NA),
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
          compare: !!correction.closest('.compare-record'), point: correction.dataset.comparePoint
        }, {priority:'event'});
        const source = e.target.closest('[data-source-id]');
        if (source) Shiny.setInputValue('read_source', {
          id: source.dataset.sourceId, nested: !!source.closest('#source_records'),
          picker: source.closest('.stock-picker') ? source.id : null,
          fullHistory: !!source.closest('#group_previous')
        }, {priority:'event'});
        const destination = e.target.closest('[data-read-stock]');
        if (destination) Shiny.setInputValue('read_stock',destination.dataset.readStock,{priority:'event'});
        const order = e.target.closest('[data-history-order]');
        if (order) Shiny.setInputValue('order_history', {
          order: order.dataset.historyOrder, source: !!order.closest('#source_records')
        }, {priority:'event'});
      });"))),
    tags$header(class = "mast", div(class = "mast-inner", app_brand(),
      plans_nav(),
      tags$button(type="button",id="operator_open",title="Edit operator name",
        `aria-haspopup`="dialog",`aria-controls`="operator_dialog",culture_icon("operator"),
        tags$span(id="operator_label","Unknown")),
      if (ai_enabled) tags$button(type="button",id="ask_open",title="Ask Cultr",
        `aria-label`="Ask Cultr",`aria-expanded`="false",`aria-controls`="ask_panel",
        help_icon("ask"),tags$span("Ask Cultr")),
      tags$details(class="display-options", tags$summary("Options",
        tags$span(id="backup_warning",hidden="hidden",role="img",'aria-label'="Backup failed",title="Backup failed","!")),
        div(class="option-menu",
          tags$span(class="mast-zone shiny-text-output",id="time_zone",title=zone,time_zone_label(zone)),
          tags$span(id="theme_label","Theme"),
          div(id="theme_choice",role="group",`aria-labelledby`="theme_label",
            lapply(c("Light","Dark","Auto"),function(mode)
              tags$button(type="button",`data-mode`=tolower(mode),mode))),
          tags$label("Cell count format",tags$select(id="cell_format",class="form-control",
            tags$option(value="scientific","5.0E5"),tags$option(value="grouped","500,000"),
            tags$option(value="power","5.0 x 10^5"),tags$option(value="compact","500K / 1M"))),
          tags$label(class="option-check",tags$input(type="checkbox",id="inline_icons",checked=NA),
                     "Show inline icons"),
          tags$label(class="option-check",tags$input(type="checkbox",id="area_guide_default",
                     `data-preference`="cultr.observe.areaGuide"),"Always show area guide"),
          tags$label(class="option-check",tags$input(type="checkbox",id="schedule_time_default",
                     `data-preference`="cultr.plans.showTime"),
                     "Always show schedule time fields"),
          tags$button(id="mobile_masters",type="button","Reference data",'aria-controls'="reference_page"),
          if (ai_enabled) tags$button(id="ai_settings_open",type="button","AI settings",'aria-controls'="ai_settings_dialog"),
          tags$button(id="backup_open",type="button","Backup & restore",'aria-controls'="backup_page"),
          tags$small(class="app-version",paste("Cultr",cultr_version)))),
      help_button(id="help_open"))),
    if (ai_enabled) tagList(ai_settings_dialog(),ai_chat_panel(ai_logging)),
    tags$dialog(id="operator_dialog",`aria-labelledby`="operator_title",
      tags$form(method="dialog",tags$h2(id="operator_title","Operator name"),
        tags$input(id="operator_value",type="text",class="form-control",placeholder="Unknown",
          maxlength=120,autocomplete="off",`aria-labelledby`="operator_title"),
        div(class="actions",tags$button(type="button",class="btn btn-default",id="operator_cancel","Cancel"),
          tags$button(type="submit",class="btn btn-primary","Save")))),
    tags$main(class = "workspace",
      div(id="culture_workspace",
      conditionalPanel("!output.group_view || output.group_view === 'inventory'", id="inventory_page",
      div(class = "toolbar", div(uiOutput("inventory_title")),
          div(class = "actions",
              actionButton("masters", "Reference data"),
              conditionalPanel("input.inventory === 'ended'",actionButton("archive_open","Archive")),
              conditionalPanel("input.inventory === 'frozen'",
                actionButton("external_thaw",tagList(culture_icon("thaw"),"Thaw external vials"),class="btn-primary")),
              conditionalPanel("input.inventory === 'active'",uiOutput("registration_action")))),
      tags$section(class = "panel-box", `aria-label` = "Culture inventory",
        inventory_filters_ui(),
        conditionalPanel("input.inventory === 'ended' && input.ended_view === 'lineage'",
          class="lineage-controls ended-controls",
          selectInput("ended_month","Through",choices=character(),selectize=FALSE),
          radioButtons("ended_span",tags$span(class="sr-only","Range"),c("1 month"="1","2 months"="2"),inline=TRUE)),
        uiOutput("current_table"), card_menu(), uiOutput("culture_pages")),
      uiOutput("voided_groups")),
      conditionalPanel("output.group_view === 'reference'", id="reference_page", reference_page()),
      conditionalPanel("['history','lineage','compare'].includes(output.group_view)",id="group_page",
        uiOutput("group_nav"),
        div(class="group-layout",
          uiOutput("group_rail"),
          div(id="details",
            uiOutput("group_header"),
            uiOutput("group_tabs"),
            conditionalPanel("output.group_view === 'history'",id="history_page",uiOutput("group_records")),
            conditionalPanel("output.group_view === 'lineage'",id="lineage_page",lineage_page()),
            conditionalPanel("output.group_view === 'compare'",id="compare_page",compare_page()))))),
      plans_page(), export_dialog(), backup_page()),
    div(id="save_bar"),
    help_page()
  )
}

title_for <- c(note="Note",register_cell_line = "Register cell line", register_vessel = "Register vessel",
               edit_cell_line="Edit cell line",edit_vessel="Edit vessel",
               register_group = "Register group", observe = "Record observation", feed = "Record feed", passage="Passage",
               split_group="Regroup", treat="Treat", end_treatment="End treatment", lifecycle_titles)
record_footer <- function(kind,steps=FALSE,void_action=NULL) tagList(void_action,modalButton("Cancel"),
  if (steps) tags$button(type="button", class="btn btn-primary step-next",
                        `data-passage-step`="seeding", "Next: seeding"),
  if (!kind %in% c("passage_number",reference_edits))
    actionButton("save_record","Save",class=if (!kind %in% optional_preview) "btn-primary"),
  if (kind %in% c(optional_preview,"passage_number","correct","branch_edit",reference_edits))
    actionButton("preview", "Preview", class="btn-primary"))
optional_preview <- c("passage","split_group","freeze","thaw","harvest_cells","end")
info <- function(message, error = FALSE) {
  # Replace the last error on retry so conflicting instructions don't stack.
  if (!error) removeNotification("cultr-error")
  showNotification(message,id=if (error) "cultr-error",type=if (error) "error" else "message",
                   duration=if (error) 10 else 4)
}
blank <- function(x) !length(x) || (length(x) == 1L && (is.na(x) || (is.character(x) && !nzchar(normalize_text(x)))))
field_pairs <- function(x,label=function(key) gsub("_"," ",key,fixed=TRUE)) tags$dl(class = "pairs", lapply(names(x), function(name) {
  value <- x[[name]]
  count <- name %in% c(seed_keys,"cells_per_vial","concentration","Live cells","Estimated cells",
                       "Live cells/mL","Total live cells") ||
    grepl("^(total|live|dead)_cells(_ml)?$",name)
  tagList(tags$dt(label(name)), tags$dd(if (blank(value)) "Unknown" else
    if (name %in% c("Live cells/cm²","Estimated cells/cm²")) cell_density(value) else
    if (count) cell_count(value) else as.character(value)))
}))
reference_diff <- function(previous,replacement,render=function(label,before,after) p(paste(label,"·",before,"→",after))) {
  changed <- Filter(function(key) json(previous[[key]])!=json(replacement[[key]]),names(previous))
  lapply(changed,function(key) render(gsub("_"," ",key),previous[[key]] %||% "(empty)",replacement[[key]] %||% "(empty)"))
}
data_table <- function(headers, rows, sections=NULL) {
  # Mobile cards repeat column names next to the corresponding cells.
  rows <- lapply(rows, function(row) {
    row$children <- Map(function(cell, name) htmltools::tagAppendAttributes(cell, `data-column`=name),
                        row$children, headers)
    row
  })
  # A single set of column headers keeps the rows aligned across sections.
  body <- if (is.null(sections)) tags$tbody(rows) else lapply(sections,function(section) {
    tags$tbody(tags$tr(tags$th(scope="rowgroup",colspan=length(headers),section$heading)),
      rows[section$indices])
  })
  div(class="table-scroll", tags$table(class="record-table",
    tags$thead(tags$tr(lapply(headers, function(h) tags$th(scope="col",h)))), body))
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
  if (kind %in% c("observe","feed","treat")) {
    # Quick entry reuses the same controls across groups. Only read the
    # current group's metric and never submit a prefill as an observation.
    suspension <- identical(f$group$culture_mode,"suspension")
    keys <- setdiff(keys,if (suspension) "confluence_pct" else names(suspension_reading))
    reading <- if (suspension) input$live_cells_ml else input$confluence_pct
    if (blank(reading)) {
      if (suspension && !blank(input$viability_pct))
        invalid("live_cells_ml","Enter live cells/mL or clear viability.")
      if (kind=="observe") {
        if (suspension) invalid("live_cells_ml","Enter live cells/mL. Use 0 for a measured zero.")
        invalid("confluence_pct","Set confluence with the slider or enter a value from 0 to 100%.")
      }
      keys <- setdiff(keys,observation_keys)
    }
  }
  if (kind=="note" && !blank(input$operator_name)) op$performed_by <- input$operator_name
  if (kind=="register_group") keys <- setdiff(keys,setdiff(seed_keys,registration_key(input)))
  if (kind=="register_group" && !isTRUE(input$start_unknown)) {
    start <- performed_value(input,zone)
    if (day_only(start)) op$started_on <- start else op$started_at <- start
  }
  if (!is.null(f$group)) op$group_id <- f$group$id
  if (kind=="end_treatment") {
    if (!length(input$treatment_ids)) invalid("treatment_ids","Select at least one ongoing treatment.")
    op$treatment_ids <- as.list(input$treatment_ids)
    keys <- setdiff(keys,"treatment_ids")
  }
  if (kind %in% reference_edits) op$reference_id <- f$reference_id
  if (kind=="thaw" && !isTRUE(f$external)) {
    op$stock_id <- f$stock_id
    keys <- setdiff(keys,c("external_source","cell_line_id","passage"))
  }
  if (kind %in% c("register_group","thaw")) {
    keys <- setdiff(keys,names(culture_fields))
    op <- c(op,culture_values(input))
  }
  if (kind=="correct") {
    op$event_id <- f$event_id
    # Only the dedicated passage form uses a single-field correction.
    op$field <- "passage"
    op <- c(op,edit_values(input,zone,op$field))
    keys <- c("reason","performed_by")
  }
  if (kind %in% counter_kinds) {
    keys <- setdiff(keys,names(counter_fields))
    op <- c(op,counter_values(input,passage=kind=="passage",original=f$target$detail$operation))
  }
  if (kind=="passage") {
    keys <- setdiff(keys,"freeze")
    if (isTRUE(input$include_freeze)) op$freeze <- stock_values(input)
    if (!is.null(f$group[["passage"]])) keys <- setdiff(keys,"destination_passage")
    if (length(pool_ids)) op$additional_pooled_sources <- lapply(pool_ids,function(id)
      list(group_id=id,harvested=input[[paste0("harvest_",id)]]))
  }
  if (kind=="freeze") {
    keys <- setdiff(keys,names(stock_fields))
    op <- c(op,stock_values(input))
  }
  if (kind %in% c("split_group","passage")) {
    keys <- setdiff(keys,"retained_label")
    if (kind=="split_group" && is.null(f$target)) {
      label <- checked_text(input$retained_label,"retained_label",120L)
      if (!identical(label,f$group$label)) op$retained_label <- label
    }
    if (passage_rename_open(f,input) && !blank(input$retained_label))
      op$retained_label <- checked_text(input$retained_label,"retained_label",120L)
    fields <- if (kind=="split_group") split_destination$properties else destination$properties
    # Only new destinations inherit omitted conditions. Edits already have resolved values.
    keep_blank <- if (kind=="passage" && is.null(f$target)) inherited_destination_fields
    op$outputs <- lapply(dest_ids,function(i) {
      prefix <- paste0("dest_",i,"_")
      row <- object()
      for (key in setdiff(names(fields),c(names(culture_fields),"clear_volume_per_vessel_ml"))) {
        k <- key
        if (key=="dose") k <- seeding_input(input[[paste0(prefix,"mode")]])
        value <- input[[paste0(prefix,k)]]
        if (key=="end_treatment_ids") value <- as.list(value)
        if (!blank(value) || (key %in% keep_blank && scalar_text(value))) row[[key]] <- value
      }
      if (!isTRUE(row$ongoing) || blank(row$treatment)) row$ongoing <- NULL
      if (kind=="passage") row <- c(row,culture_values(input,prefix,inherit=is.null(f$target)))
      row
    })
  }
  for (key in setdiff(keys,c("outputs","additional_pooled_sources","occurred_at"))) {
    if (key %in% c("started_at","started_on") || (kind=="note" && key=="performed_by")) next
    input_key <- if (key=="name") switch(kind,edit_cell_line=,register_cell_line="line_name",
      edit_vessel=,register_vessel="vessel_name") else key
    value <- input[[input_key]]
    if (!blank(value)) op[[key]] <- value
  }
  if (kind %in% harvest_kinds && !is.null(op$volume_ml)) {
    op$display_volume_unit <- req(input$volume_unit)
    op$volume_ml <- volume_in_ml(op$volume_ml,op$display_volume_unit)
  }
  if ("occurred_at" %in% keys)
    op$occurred_at <- if (!is.null(f$target) && kind %in% branch_kinds) f$target$occurred_at else performed_value(input,zone)
  op
}

mount_workspace <- function(input, output, session, db, zone) {
  mount_export(input,output,session,db,zone)
  ctx <- list(channel = "shiny", client = substr(session$request$HTTP_USER_AGENT %||% "Shiny browser", 1, 200))
  output$time_zone <- renderText({
    invalidateLater(60000, session)
    time_zone_label(zone)
  })
  call <- function(name, args = object()) dispatch_tool(db, name, args, ctx)
  # Publish both changes together. A plan-only change leaves History untouched.
  version <- reactiveVal()
  plan_revision <- reactiveVal()
  refresh_versions <- function() {
    version(change_version(db))
    plan_revision(plan_version(db))
  }
  observe({
    invalidateLater(900,session)
    refresh_versions()
  },priority=30)
  session$userData$stock_names <- reactive({version(); stock_names(db,zone)})
  selected_id <- reactiveVal(NULL)
  saved_group <- reactiveVal(NULL)
  page <- reactiveVal(0L)
  history_order <- reactiveVal("asc")
  form <- reactiveVal(NULL)
  pending <- reactiveVal(NULL)
  observeEvent(input$performed_day, {
    req(!blank(input$performed_day))
    choices <- quarter_hours(input$performed_day, zone)
    updateSelectInput(session,"performed_slot",choices=time_choices(choices))
  })
  observeEvent(input$search, page(0L), ignoreInit = TRUE, priority=20)
  observeEvent(input$culture_sort, page(0L), ignoreInit = TRUE)
  observeEvent(input$ended_sort, page(0L), ignoreInit = TRUE)
  observeEvent(input$groups_next, page(page() + 20L), ignoreInit = TRUE)
  observeEvent(input$groups_prev, page(max(0L, page() - 20L)), ignoreInit = TRUE)
  inventory <- reactive(input$inventory %||% "active")
  inventory_sort <- reactive({
    if (inventory()=="ended") input$ended_sort %||% ended_sorts[[1]]
    else input$culture_sort %||% culture_sorts[[1]]
  })
  ended_chart <- reactive(inventory()=="ended" && identical(input$ended_view,"lineage"))
  ended_months <- reactiveVal(NULL)
  observeEvent(ended_chart(),page(0L),ignoreInit=TRUE,priority=20)
  grouped <- reactive(inventory()=="active" && isTRUE(input$group_by_lineage))
  origin_filter <- reactiveVal(NULL)
  observeEvent(grouped(),{
    origin_filter(NULL)
    page(0L)
  },ignoreInit=TRUE,priority=20)
  observeEvent(input$inventory_origin,{
    req(grouped())
    id <- input$inventory_origin
    req(scalar_text(id),any(vapply(groups()$origins,function(roots) id %in% names(roots),TRUE)))
    origin_filter(if (!identical(origin_filter(),id)) id)
    page(0L)
  })
  observeEvent(input$clear_origin,{origin_filter(NULL); page(0L)})
  observeEvent(input$clear_inventory, {
    if (inventory()=="active") origin_filter(NULL)
    updateTextInput(session,"search",value="")
    page(0L)
  })
  observeEvent(input$view_frozen,updateSelectInput(session,"inventory",selected="frozen"))
  observeEvent(input$view_ended,updateSelectInput(session,"inventory",selected="ended"))
  observeEvent(input$view_archived,updateCheckboxInput(session,"show_archived",value=TRUE))
  last_batch <- reactiveVal(NULL)
  output$inventory_title <- renderUI({
    title <- tags$h1(inventory_name(inventory()))
    if (inventory()=="frozen") {
      matches <- stocks$result()
      return(tagList(title,stock_totals(length(matches$rows),matches$vials)))
    }
    if (inventory()!="active") return(title)
    tagList(title,
      if (!is.null(origin_filter())) actionButton("clear_origin",class="origin-filter",
        label=tagList(culture_icon("lineage"),groups()$origin_display %||% "Lineage","×"),title="Show all lineages"),
      if (!is.null(last_batch())) tags$button(type="button",id="review_batch",class="group-link",
        `aria-haspopup`="dialog","Last batch"))
  })
  observeEvent(input$inventory, {page(0L); selected_id(NULL)}, ignoreInit = TRUE, priority=20)
  observeEvent(input$show_archived,page(0L),ignoreInit=TRUE,priority=20)
  mount_archive(input,session,db,zone,function() {
    page(0L)
    refresh_versions()
  })
  stock_catalogue <- reactive({
    version()
    stock_rows(db,session$userData$stock_names(),zone)
  })
  stocks <- stock_browser(input,stock_catalogue,"stock",page)
  pick_offset <- reactiveVal(0L)
  picks <- stock_browser(input,stock_catalogue,"pick",pick_offset)
  output$pick_table <- renderUI(picks$table(picker=TRUE))
  output$pick_pages <- renderUI({
    slice <- picks$slice()
    page_controls("pick",slice$offset,slice$more)
  })
  observeEvent(input$pick_next,pick_offset(picks$slice()$offset+20L))
  observeEvent(input$pick_prev,pick_offset(max(0L,picks$slice()$offset-20L)))
  observeEvent(if (inventory()=="frozen") stock_catalogue(),{
    choices <- stock_choices(stock_catalogue())
    current <- input$stock_scope
    updateSelectInput(session,"stock_scope",choices=choices,
      selected=if (length(current) && current %in% choices) current else "")
  })
  observe({
    if (inventory()=="frozen" && page()!=stocks$slice()$offset) page(stocks$slice()$offset)
  })
  # Start a new ordering on explicit navigation or filter changes. Paging,
  # changes to the underlying records and switching grid/list keep the order.
  inventory_order <- reactive({
    inventory()
    # Grouping also searches origin labels. Re-sort if switching changes
    # the search domain so the additional matches land in the right place.
    if (!blank(input$search)) grouped()
    inventory_sort()
    input$show_archived
    input$inventory_reopened
    reactiveVal(character())
  })
  groups <- reactive({
    if (inventory() == "frozen") return(list())
    version()
    a <- list(limit = 20L, offset = page(), status = inventory(),sort=inventory_sort())
    # A pasted spreadsheet row is a filter. Keep stored fields strictly validated.
    search <- normalize_text(gsub(single_line_separators, " ", input$search %||% ""))
    if (!is.na(search) && nzchar(search)) a$search <- substr(search, 1, 120)
    if (ended_chart()) {
      result <- ended_window(db,a$search,isTRUE(input$show_archived),input$ended_month,input$ended_span,zone)
      ended_months(result$months)
      result$cultures <- ended_order(result$cultures,result$edges)
      result$order <- vapply(result$cultures,`[[`,"","id")
      return(result)
    }
    order <- inventory_order()
    result <- list_cultures(db,a,show_archived=isTRUE(input$show_archived),prior_ids=isolate(order()),
      group_by_lineage=grouped(),origin_id=origin_filter())
    if (a$status=="ended")
      result$outcomes <- ended_outcomes(db,vapply(result$cultures,`[[`,"","id"))
    else result$cultures <- inventory_seeding(db,result$cultures)
    order(result$flat_order %||% result$order)
    result
  })
  # Only replace choices when a search or record change affects the list.
  # Echoing every selection can overwrite a newer keyboard selection.
  observeEvent(ended_months(),{
    updateSelectInput(session,"ended_month",choices=ended_months(),selected=groups()$month)
  })
  visible <- reactive(groups()$cultures)
  on_page <- function(id) any(vapply(visible(),function(r) r$id==id,TRUE))
  show_saved_group <- function(id,status="active") {
    saved_group(list(id=id,status=status))
    if (inventory()!=status) updateSelectInput(session,"inventory",selected=status)
  }
  # A quick entry may be for a different card than the open History.
  keep_observation_selection <- function(shown) {
    if (!is.null(shown) && on_page(shown$id)) selected_id(shown$id)
  }
  # Match actions to the last receipt in this session, not to the selected
  # group. The saved entry may be on another page or no longer active.
  receipt <- reactiveVal(NULL)
  dismiss_receipt <- function() {
    if (!is.null(receipt()$id)) session$sendCustomMessage("cultr-dismiss",receipt()$id)
    receipt(NULL)
  }
  saved_notice <- function(results,opt_out=character()) {
    ids <- unlist(lapply(results,function(r) c(r$event_id,r$observation_event_id)),use.names=FALSE)
    # Only a multi-group quick save replaces this session's batch. A single
    # Feed can have two events of its own.
    if (length(results)>1L) last_batch(ids)
    entries <- saved_entries(db,ids)
    if (!length(entries)) return(info("Record saved."))
    children <- unlist(lapply(results,function(r) vapply(r$children,`[[`,"","group_id")),use.names=FALSE)
    id <- paste0("cultr-saved-",entries[[1]]$id)
    owners <- saved_owners(entries)
    receipt(list(id=id,owners=owners,children=children))
    removeNotification("cultr-error")
    # Render the exact committed entries, even if the card shows a later reading.
    notice <- as.character(saved_notice_ui(entries,zone,opt_out))
    # A pooled Passage changes every source, but only its owner can edit the event.
    sources <- unlist(lapply(entries,function(e)
      vapply(e$details$changes$sources,`[[`,"","group_id")),use.names=FALSE)
    groups <- unique(c(unname(owners),sources,children))
    session$onFlushed(function() {
      session$sendCustomMessage("cultr-saved",list(id=id,html=notice,groups=as.list(groups),events=as.list(ids)))
    },once=TRUE)
  }
  observeEvent(input$dismiss_saved,{
    if (identical(input$dismiss_saved,receipt()$id)) receipt(NULL)
  })
  observeEvent(input$review_batch,{
    req(inventory()=="active")
    ids <- req(last_batch())
    dismiss_receipt()
    entries <- saved_entries(db,ids)
    if (!length(entries)) {
      last_batch(NULL)
      return(info("All records in the last batch were voided."))
    }
    # Cancel closes the modal in the browser without clearing its server state.
    form(NULL)
    pending(NULL)
    receipt(list(owners=saved_owners(entries)))
    last_batch_dialog(entries,zone,length(ids)-length(entries))
  })
  observeEvent(input$saved_culture, {
    id <- req(input$saved_culture)
    req(is.null(form()),is.null(pending()),id %in% receipt()$children)
    dismiss_receipt()
    tryCatch({
      row <- group_snapshot(db,id)
      show_saved_group(id,row$status)
      group_context$open(id)
    },cultr_error=edit_unavailable)
  })
  forget_removed_groups <- function(ids) {
    if (isTRUE(selected_id() %in% ids)) selected_id(NULL)
  }
  observe({
    rows <- visible()
    if (!length(rows) && page()>0L && inventory()!="frozen") {
      page(page()-20L)
      return()
    }
    # Follow the saved ID across pages without changing the operator's filters.
    target <- saved_group()
    if (!is.null(target) && inventory()==target$status) {
      index <- match(target$id,groups()$order)
      if (!is.na(index) && !on_page(target$id)) {
        page((index-1L) %/% 20L * 20L)
        return()
      }
      selected_id(target$id)
      saved_group(NULL)
    }
  },priority=10)
  history_group <- function(id) {
    # A linked group can fall outside the current inventory filters.
    matches <- list_cultures(db,list(status="all",group_id=id),show_archived=TRUE)$cultures
    if (length(matches)) matches[[1L]]
  }
  selected <- reactive({
    id <- group_context$focus()
    if (is.null(id)) return(NULL)
    version()
    history_group(id)
  })
  observe({
    if (!is.null(group_context$focus()) && is.null(selected())) group_context$removed()
  },priority=9)
  history <- reactive({
    row <- selected()
    if (is.null(row)) return(list(events=list(),parents=list()))
    version()
    history_view(db,row)
  })
  output$registration_action <- renderUI({
    version()
    registration_action(db)
  })
  output$current_table <- renderUI({
    if (inventory()=="frozen") return(stocks$table())
    if (inventory()=="active") invalidateLater(60000, session)
    rows <- visible()
    if (!length(rows)) return(empty_inventory(db,inventory(),input$search,origin_filter(),isTRUE(input$show_archived)))
    if (ended_chart()) return(ended_timeline(groups(),selected_id(),zone))
    grid <- inventory()=="active" && !identical(input$culture_view,"list")
    sections <- if (grouped()) lineage_sections(rows,zone,groups(),origin_filter())
    culture_inventory(rows,selected_id(),zone,grid,outcomes=groups()$outcomes,sections=sections,
                      compact=grouped() && identical(input$culture_view,"compact"))
  })
  observeEvent(input$read_stock, {
    rows <- records(query(db,paste(stock_select,"WHERE s.id=?"),input$read_stock))
    if (!length(rows)) return(info("This stock is no longer available.",TRUE))
    s <- rows[[1L]]
    showModal(modalDialog(title="Frozen stock",easyClose=TRUE,fade=FALSE,
      review_stock(s,s$frozen_at,zone),
      footer=modalButton("Close")))
  })
  output$culture_pages <- renderUI({
    if (ended_chart()) return(NULL)
    more <- if (inventory()=="frozen") stocks$slice()$more else length(groups()$order)>page()+20L
    page_controls("groups",page(),more)
  })
  output$voided_groups <- renderUI({
    if (inventory()!="ended") return(NULL)
    version()
    orphaned_history(orphaned_voids(db),zone)
  })
  # Keep the disclosure independent of the History list, including its
  # filters, expanded records and any selections for Reuse in Plans.
  previous_panel <- function(name,view) {
    pick <- reactive({
      choice <- input[[paste0(name,"_pick")]]
      group <- view()$group
      if (!is.null(choice) && identical(choice$child,group$id) && choice$id %in% names(group$episode$sources)) choice$id
    })
    output[[name]] <- renderUI({
      id <- pick()
      if (!is.null(id)) previous_episode(db,req(history_group(id)),view()$group$episode,zone)
    })
    function() {
      group <- view()$group
      if (!is.null(group)) group$episode$expanded <- isolate(pick())
      group
    }
  }
  header_group <- previous_panel("group_previous",history)
  output$group_header <- renderUI({
    r <- header_group()
    if (is.null(r)) return(NULL)
    if (r$status=="active") invalidateLater(60000,session)
    tags$section(class = "panel-box detail",`data-group-id`=r$id,
      group_header(r,history()$parents,zone),
      if (r$status=="active") plan_next(r$id))
  })
  output$group_records <- renderUI({
    r <- selected()
    if (is.null(r)) return(NULL)
    history_list(history()$events,history()$group,zone,order=history_order())
  })

  # Each source link opens a new level. Keep the previous group's ID
  # and order together, even when successive labels are identical.
  source_cursor <- reactiveVal(NULL)
  source_id <- reactiveVal(NULL)
  # Order and Back navigation belong to the cursor. Only an ID change
  # needs a different source history.
  observe({source_id(source_cursor()$id)},priority=10)
  open_history <- function(cursor,reuse=FALSE) {
    source_cursor(cursor)
    title <- if (reuse) help_title("Reuse in Plans","plan-from-history") else help_title("Group history","history")
    showModal(modalDialog(title=title,uiOutput("source_records",`data-reuse`=if (reuse) "true"),
      footer=tagList(actionButton("source_back","← Back"),modalButton("Close")),size="l",fade=FALSE))
  }
  mount_history_plan(input,session,db,zone,selected,source_cursor,open_history)
  if (isTRUE(session$userData$ai_enabled)) observeEvent(input$ai_history_id, {
    require_current_session(session)
    id <- input$ai_history_id
    # A saved conversation can outlive a group and its label can be reused.
    if (!ai_context_id(id) || !nrow(query(db,"SELECT 1 FROM culture_groups WHERE id=?",id)))
      return(info("This group is no longer available.",TRUE))
    open_history(list(id=id,order=history_order()))
  })
  observeEvent(input$read_source, {
    target <- input$read_source
    if (!is.null(target$picker)) {
      group <- history_group(target$id)
      if (is.null(group)) return(info("This source is no longer available.",TRUE))
      # Keep the picker mounted so Back preserves its filters, page and scroll.
      insertUI("#shiny-modal .modal-content:has(.stock-picker):not(:has(#stock_history))",
               where="afterBegin",immediate=TRUE,
               ui=stock_source_history(history_view(db,group),zone,target$picker))
      return(session$sendCustomMessage("cultr-focus","pick_back"))
    }
    if (!isTRUE(target$nested)) return(group_context$follow(target$id,full_history=isTRUE(target$fullHistory)))
    previous <- req(source_cursor())
    source_cursor(list(id=target$id,order=previous$order,previous=previous,reuse_target=previous$reuse_target))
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
      source_cursor(current)
    } else {
      history_order(pick$order)
    }
  })
  source_history <- reactive({
    id <- req(source_id())
    version()
    history_view(db,req(history_group(id)))
  })
  dialog_group <- previous_panel("source_previous",source_history)
  output$source_records <- renderUI({
    h <- source_history()
    history_list(h$events,dialog_group(),zone,source=TRUE,order=source_cursor()$order,parents=h$parents,
                 reuse_target=source_cursor()$reuse_target)
  })

  group_context <- mount_group_views(input,output,session,db,zone,version,visible,selected_id,
                                   source_cursor,open_history,inventory,history_order)

  all_masters <- function() {
    list(cell_lines = reference_cell_lines(db), vessels = reference_vessels(db))
  }
  begin_form <- function(kind, group=NULL, ...) {
    dismiss_receipt()
    pending(NULL)
    form(list(kind=kind,group=group,token=new_id(db),...))
  }
  record_modal <- function(title, ..., topic, wide=FALSE, steps=FALSE,kind="correct",saved_rows=0L,void_action=NULL) {
    f <- form()
    showModal(modalDialog(div(class="record-form field-grid",
      `data-form-token`=f$token,
      `data-no-plan`=if (isTRUE(f$no_plan)) "true",
      `data-group-id`=f$group$id,
      `data-record-kind`=if (!is.null(f$target)) "edit" else if (f$kind %in% ai_record_kinds) f$kind,
      `data-record-id`=f$event_id %||% f$stock_id %||% f$group$id,
      `data-continues-draft`=if (isTRUE(f$from_freeze)) "true",
      `data-saved-rows`=if (kind %in% c("correct","branch_edit")) saved_rows, ...), title=help_title(title,topic),
      size=if (wide) "l" else "m", fade=FALSE, footer=record_footer(kind,steps,void_action)))
  }
  reference_form <- function(kind,id=NULL) {
    editing <- kind %in% reference_edits
    row <- if (editing) reference_row(db,kind,id)
    begin_form(kind,reference_id=id,original=row)
    history <- if (editing) records(query(db,"SELECT * FROM reference_edits WHERE reference_id=? ORDER BY seq DESC",id))
    record_modal(title_for[[kind]],topic="reference",kind=kind,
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
  observeEvent(input$setup_line,reference_form("register_cell_line"))
  observeEvent(input$setup_vessel,reference_form("register_vessel"))
  observeEvent(input$pick_reference, {
    pick <- input$pick_reference
    req(pick$kind %in% reference_edits,scalar_text(pick$id))
    tryCatch(reference_form(pick$kind,pick$id),cultr_error=function(e) info(e$message,TRUE))
  })
  operation_modal <- function(title,...,scheduled=NULL,wide=FALSE,steps=FALSE,passage_day=NULL) {
    f <- form()
    items <- record_plan_items(db,f,scheduled)
    # Keep the full picker captions, including short IDs for matching labels.
    if (length(items)) {
      f$plan_labels <- plan_link_labels(items)
      form(f)
    }
    # A multi-item picker already shows the selected date and its shortcut.
    hint <- if (length(items)<=1L) scheduled
    dates <- if (is.null(passage_day)) planned_date_hint(hint) else passage_date(passage_day,hint)
    record_modal(title,dates,plan_record_bar(items,f,scheduled),...,topic=operation_help(f$kind),
                 kind=f$kind,wide=wide,steps=steps)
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
      vessel_picker("vessel_id",m$vessels,"Vessel type"), vessel_quantity("quantity", unit, NA),
      numericInput("passage", "Passage (optional)", NA, min = 0, step = 1),
      performed_input(zone,registration=TRUE),
      record_notes(
        culture_inputs(),
        registration_inputs(unit),
        medium_input(media_by_line(db)),textInput("treatment","Initial treatment"),textInput("location","Location")))))
  }
  observeEvent(input$new_group,register_form())
  event_form <- function(kind, r=req(selected()),scheduled=NULL) {
    begin_form(kind, r)
    suspension <- identical(r$culture_mode,"suspension")
    operation_modal(paste(title_for[[kind]], "·", r$label),scheduled=scheduled,
      performed_input(zone),
      if (kind=="treat") tagList(textInput("treatment","Treatment"),ongoing_input()),
      if (kind!="note") {
        if (suspension) suspension_inputs(r$observation_volume_ml)
        else confluence_slider("confluence_pct","Confluence",optional=TRUE)
      },
      if (kind=="note") wide_field(textAreaInput("note","Note",rows=4,width="100%"))
      else record_notes())
  }

  quick_form <- function(r,kind,rows=visible(),scheduled=list(),links=list(),focus_reading=kind=="observe") {
    if (!r$id %in% vapply(rows,`[[`,"","id")) rows <- list(r)
    f <- quick_session(db,rows,scheduled,links)
    dismiss_receipt()
    pending(NULL)
    form(f)
    quick_modal(db,f,r,zone,kind=="feed",focus_reading,if (!length(scheduled)) groups()$origins)
  }
  observeEvent(input$observe,quick_form(req(selected()),"observe"))
  observeEvent(input$feed,quick_form(req(selected()),"feed"))
  observeEvent(input$quick_action, {
    pick <- input$quick_action
    req(inventory()=="active",scalar_text(pick$id),scalar_text(pick$kind),
        pick$kind %in% c("observe","feed","passage",card_menu_actions))
    rows <- visible()
    pos <- match(pick$id,vapply(rows,`[[`,"","id"))
    if (is.na(pos)) return(info("This group is no longer in the list. Select it again.",TRUE))
    if (pick$kind %in% c("observe","feed")) return(quick_form(rows[[pos]],pick$kind,rows))
    group_form(pick$kind,rows[[pos]])
  })
  submit_quick <- function(request,preview) {
    require_current_session(session)
    f <- req(form())
    # A delayed second click cannot submit a closed or replaced batch.
    req(f$kind=="quick",identical(f$token,request$token))
    saved <- tryCatch(save_quick_entries(db,f,request$entries,zone,ctx,preview),
      cultr_error=identity,
      error=function(e) {
        message("Quick entry failed: ",conditionMessage(e))
        simpleError("Could not save these entries. Check the database and try again.")
      })
    if (inherits(saved,"error")) {
      if (!is.null(pending()$quick)) resume_editing()
      return(saved)
    }
    if (preview) {
      pending(list(quick=request,return_to="save_record"))
      return(show_review("Preview",saved,confirm=actionButton("quick_commit","Save",class="btn-primary")))
    }
    pending(NULL)
    form(NULL)
    last <- request$entries[[length(saved)]]
    session$userData$last_record_day <- last$performed_day
    refresh_versions()
    keep_observation_selection(f$groups[[last$id]])
    removeModal()
    opt_out <- unlist(Map(function(result,entry) c(
      if (isTRUE(entry$observe_opt_out))
        if (result$kind=="observe") result$event_id else result$observation_event_id,
      if (isTRUE(entry$feed_opt_out) && result$kind=="feed") result$event_id
    ),saved,request$entries))
    saved_notice(saved,opt_out)
  }
  # Completing a request can mean review or validation, not necessarily a write.
  record_request <- function(action) {
    token <- req(form())$token
    response <- list(token=token)
    on.exit(session$sendCustomMessage("cultr-save-finished",response))
    result <- force(action)
    # Quick entry locates the affected draft in the browser.
    if (inherits(result,"error"))
      response <- c(response,list(id=result$group_id,message=result$message,field=result$field))
  }
  observeEvent(input$quick_save,{
    req(is.null(pending()))
    record_request(submit_quick(input$quick_save,length(form()$assisted)>0L))
  })
  observeEvent(input$quick_commit,record_request(submit_quick(req(pending()$quick),FALSE)))

  lifecycle_form <- function(kind,row=req(selected()),scheduled=NULL) {
    begin_form(kind, row)
    operation_modal(paste(title_for[[kind]], "·", row$label),
                    lifecycle_inputs(kind,row,zone,recent_freezing_media(db,row$cell_line_id)),scheduled=scheduled)
  }
  thaw_form <- function(stock=NULL,scheduled=NULL) {
    m <- all_masters()
    if (!length(m$cell_lines) || !length(m$vessels)) {
      info("Register a cell line and destination vessel under Reference data first.")
      return()
    }
    external <- is.null(stock)
    begin_form("thaw",stock_id=stock$id,external=external)
    operation_modal(if (external) "Thaw external vials" else "Thaw from stock",scheduled=scheduled,
      if (external) div(class="wide-field muted","External vials do not change frozen stock.")
      else thaw_stock_summary(stock,m$cell_lines),
      performed_input(zone),
      if (external) tagList(
        textInput("external_source","External vial label, lot or source (optional)"),
        selectInput("cell_line_id","Cell line", stats::setNames(vapply(m$cell_lines,`[[`,"","id"),
          vapply(m$cell_lines,function(l) paste(c(l$name,l$clone),collapse=" / "), ""))),
        numericInput("passage", "Passage on vial (optional)", NA, min=0, step=1)),
      quantity_input("vials",if (external) "Vials thawed" else "Vials to thaw",1L,stock$remaining_vials),
      thaw_label_input(stock$cells_per_vial),
      counter_inputs(),
      tags$section(class="vessel-scope inset-section wide-field", tags$h3("Seeding destination"),
        field_grid(group_label_input(title="New culture label",base=stock$source_label), vessel_picker("vessel_id",m$vessels,"Seed into"),
                   vessel_quantity("quantity",m$vessels[[1]]$unit))),
      record_notes(culture_inputs(values=list(culture_mode=stock$culture_mode)),
                   medium_input(media_by_line(db,stock$cell_line_id)),textInput("treatment","Initial treatment"),
                   textInput("location","Culture location")))
  }
  observeEvent(input$external_thaw, thaw_form())
  # Reuse the workspace's change signal. Never replace the operator's entry.
  observeEvent(version(),{
    f <- form()
    id <- req(f$stock_id)
    left <- query(db,"SELECT remaining_vials FROM frozen_stocks WHERE id=?",id)$remaining_vials
    session$sendCustomMessage("cultr-stock-left",list(token=f$token,left=if (length(left)) left else 0L))
  },ignoreInit=TRUE)
  edit_context <- function(pick) {
    if (isTRUE(pick$compare)) return(group_context$compare(pick$point %||% pick$id))
    if (!is.null(pick$lineage)) return(group_context$lineage(pick$lineage))
    source <- isTRUE(pick$source)
    events <- if (source) source_history()$events else history()$events
    list(id=if (source) source_id() else selected()$id,events=Filter(history_editable,events))
  }
  edit_unavailable <- function(e) {
    refresh_versions()
    info("This record changed or is no longer available. Check History.",TRUE)
  }
  observeEvent(input$pick_passage, tryCatch({
    pick <- input$pick_passage
    id <- edit_context(pick)$id
    req(identical(pick$id,id))
    row <- group_snapshot(db,id)
    birth <- group_creation_event(db,id)
    begin_form("correct",row,event_id=birth$id,version=change_version(db))
    record_modal(edit_title("passage_number",row),topic="passage-number",kind="passage_number",
      wide_field(numericInput("edit_passage","Passage number",row$passage %||% NA,min=0,step=1)),
      textInput("reason","Reason for edit (optional)"),operator_input("Edited by"))
  },cultr_error=edit_unavailable))
  observeEvent(input$pick_correction, tryCatch({
    pick <- input$pick_correction
    req(scalar_text(pick$id))
    current <- NULL
    if (isTRUE(pick$saved)) {
      # A receipt identifies the owner directly, even if another group is selected.
      owners <- receipt()$owners
      req(is.null(form()),is.null(pending()),pick$id %in% names(owners))
      view_id <- owner_id <- owners[[pick$id]]
    } else {
      current <- edit_context(pick)
      matches <- Filter(function(e) e$id == pick$id && e$kind != "correct",current$events)
      req(length(matches))
      view_id <- current$id
      owner_id <- matches[[1]]$group_id
      current$destination_id <- current$destination_id %||% history_destination(matches[[1]],view_id)$id
    }
    owner <- group_snapshot(db,owner_id)
    open_edit(owner,edit_target(db,pick$id,owner),view_id,current$destination_id)
  },cultr_error=edit_unavailable))
  open_edit <- function(row,target,view_id=row$id,destination_id=NULL) {
    # A correction can reuse the original withdrawal plus what is still
    # available. Leave the checks on dependent records to the edit preview.
    if (target$kind %in% c("freeze","harvest_cells","end"))
      target$max_quantity <- target$quantity+row$quantity
    if (target$kind %in% c("register_group","thaw")) {
      target$group <- row
      target$masters <- all_masters()
      if (!is.null(target$detail$stock_id)) {
        remaining <- query(db,"SELECT remaining_vials FROM frozen_stocks WHERE id=?",target$detail$stock_id)
        target$vial_limit <- target$vials+remaining$remaining_vials
      }
    }
    if (view_id!=row$id || !target$kind %in% c("register_group","thaw"))
      target$fields <- setdiff(target$fields,"passage")
    target$display_kind <- history_type(list(kind=target$kind,details=target$detail))
    if (target$kind %in% branch_kinds && target$display_kind!="rename") {
      moved <- if (target$kind=="passage") target$detail$operation$harvested else
        target$target_quantity-target$detail$changes$remaining
      row$max_quantity <- moved+row$quantity
      row$quantity <- target$target_quantity
      vessel <- query(db,"SELECT name,unit FROM vessels WHERE id=?",row$vessel_id)
      row$vessel <- vessel$name
      row$quantity_unit <- vessel$unit
      target$view_id <- view_id
      target$destination_id <- destination_id
      branch_form(target$kind,row,target=target)
    } else {
      begin_form("correct",row,event_id=target$id,target=target,version=change_version(db))
      record_modal(edit_title(target$display_kind,row),topic="corrections",
                   if (target$display_kind=="rename")
                     wide_field(tags$strong(class="recorded-rename",rename_summary(target$detail$changes$rename))),
                   record_edit_inputs(target,zone,
                     if (!is.null(target$group) && is.null(target$detail$stock_id)) media_by_line(db)
                     else media_by_line(db,row$cell_line_id),recent_freezing_media(db,row$cell_line_id)),
                   void_action=void_button(db,form()))
    }
  }
  observeEvent(input$pick_void,{
    require_current_session(session)
    f <- req(form())
    req(!is.null(f$target),is.null(pending()))
    tryCatch({
      preview <- preview_edit_void(db,f)
      pending(list(void=preview,return_to="pick_void"))
      void_dialog(preview,zone)
    },cultr_error=record_error)
  })
  observeEvent(input$confirm_void,{
    require_current_session(session)
    preview <- req(pending()$void)
    req(identical(form()$event_id,preview$record$id))
    tryCatch({
      shown <- selected()
      result <- commit_void(db,preview,edit_text(input$void_editor,"performed_by"),edit_text(input$void_reason,"reason",2000L))
      if (result$id %in% last_batch() && !length(saved_entries(db,last_batch()))) last_batch(NULL)
      forget_removed_groups(result$removed_groups)
      refresh_versions()
      if (result$kind %in% c("observe","feed","treat")) keep_observation_selection(shown)
      pending(NULL)
      form(NULL)
      removeModal()
      info("Record voided.")
    },cultr_error=function(e) record_error(e,review=TRUE))
  })

  dest_ids <- reactiveVal(integer())
  next_row <- reactiveVal(1L)
  pool_options <- reactiveVal(list())
  pool_ids <- reactiveVal(character())
  # Refresh suggestions after fields bind and after either ledger changes.
  # An updated suggestion never changes the field itself.
  stored_labels <- reactive({ version(); stored_group_labels(db) })
  planned_labels <- reactive({ plan_revision(); planned_label_keys(db) })
  reserved_labels <- reactive({
    f <- req(form())
    if (f$kind=="register_group") return(character())
    if (f$kind=="thaw") {
      plan_revision()
      key <- record_plan_choice(f,input)$key
      if (scalar_text(key)) return(planned_label_keys(db,thaw_id=sub(":.*","",key)))
    }
    sources <- if (f$kind=="passage") c(f$group$id,pool_ids())
    reserved_plan_labels(db,sources,planned_labels())
  })
  observe({
    f <- req(form())
    ids <- switch(f$kind,register_group=,thaw="label",
      passage=,split_group=paste0("dest_",dest_ids(),"_label",recycle0=TRUE))
    regroup <- f$kind=="split_group" && is.null(f$target)
    if (regroup) ids <- c("retained_label",ids)
    if (!length(ids)) return()
    labels <- vapply(ids,function(id) normalize_text(input[[id]] %||% ""),"")
    base <- input$label_context
    if (blank(base)) base <- "Group"
    stored <- stored_labels()
    parents <- list()
    retained <- character()
    retained_checks <- list()
    if (f$kind=="passage") {
      if (passage_rename_open(f,input)) {
        # A name reserved by this Passage may be used for seeding only.
        # The remaining group never receives a Keep label suggestion.
        retained <- normalize_text(input$retained_label %||% "")
        retained_checks <- group_label_checks(db,"passage","retained_label",retained,f$group$label,
          list(),stored,planned_labels(),planned_labels(),other=labels)
        if (label_keys(retained)==label_keys(f$group$label)) {
          retained_checks[[1]]$message <- "Choose a different label for the remaining group."
          retained_checks[[1]]$conflict <- TRUE
        }
        if (nzchar(retained) && !retained_checks[[1]]$conflict) parents <- list(f$group)
      } else if (isTRUE(input$harvested == f$group$quantity) && is.null(f$target$detail$changes$rename))
        parents <- list(f$group)
      for (id in pool_ids()) {
        parent <- pool_options()[[id]]
        if (isTRUE(input[[paste0("harvest_",id)]] == parent$quantity))
          parents <- c(parents,list(parent))
      }
    }
    original <- if (regroup) label_keys(f$group$label)
    if (length(f$destination_ids)) {
      children <- f$target$detail$children
      original <- label_keys(vapply(children,`[[`,"","label"))[dest_ids()]
      editable <- setdiff(f$destination_ids,f$renamed_ids)
      stored <- stored[stored$previous | !stored$id %in% editable,,drop=FALSE]
      stored$status[stored$id %in% vapply(parents,`[[`,"","id")] <- "active"
    }
    checks <- group_label_checks(db,f$kind,ids,labels,f$group$label %||% base,parents,
                                 stored,planned_labels(),reserved_labels(),original,other=retained)
    session$sendCustomMessage("cultr-labels",c(retained_checks,checks))
  })
  branch_form <- function(kind,row=req(selected()),scheduled=NULL,target=NULL,draft=NULL,passage=NULL) {
    req(kind %in% branch_kinds)
    editing <- !is.null(target)
    op <- target$detail$operation %||% draft
    destinations <- if (editing) op$outputs else passage$destinations %||% scheduled$destinations
    destination_ids <- renamed_ids <- character()
    if (editing) {
      destination_ids <- vapply(target$detail$children,`[[`,"","group_id")
      # A chart point can refer to a sibling of the viewed group. If that
      # destination disappeared, never fall back to a different tab.
      if (!is.null(target$destination_id) && !target$destination_id %in% destination_ids)
        invalid("event_id","The selected destination is no longer available.")
      renamed_ids <- intersect(destination_ids,
        query(db,paste0("SELECT DISTINCT group_id FROM (",previous_labels_sql,")"))$group_id)
      renamed_ids <- union(renamed_ids,target$detail$changes$rename$recipient_id)
      target$current_labels <- as.list(source_group_labels(db,renamed_ids))
      for (i in seq_along(destination_ids)) {
        destinations[[i]]$destination_id <- destination_ids[i]
        if (!destination_ids[i] %in% renamed_ids) next
        destinations[[i]]$label_locked <- TRUE
        current <- target$current_labels[[destination_ids[i]]]
        if (!identical(current,destinations[[i]]$label)) destinations[[i]]$current_label <- current
      }
    }
    vessels <- media <- NULL
    if (kind=="passage") {
      vessels <- passage$vessels %||% reference_vessels(db)
      if (!length(vessels)) {
        info("Register a destination vessel under Reference data first.")
        return()
      }
      media <- media_by_line(db,row$cell_line_id)
    }
    parents <- list()
    if (kind=="passage" && editing) {
      original <- branch_edit_template(db,target$detail)
      row$medium <- original$current_medium
      row$location <- original$location
      row$culture_mode <- original$culture_mode %||% "adherent"
      row$volume_per_vessel_ml <- original$volume_per_vessel_ml
      parents <- lapply(target$detail$changes$sources[-1L],function(s) {
        parent <- require_group(db,s$group_id)
        list(id=s$group_id,label=s$label,quantity=s$harvested+s$remaining,
             max_quantity=s$harvested+parent$quantity,treatment=parent$treatment,
             quantity_unit=row$quantity_unit,harvested=s$harvested)
      })
    } else if (kind=="passage") {
      parents <- passage_pool_candidates(db,row$id)
    }
    parent_ids <- vapply(parents,`[[`,"","id")
    if (kind=="passage") {
      # Edits show the starts at the transfer, even if the source has since changed.
      if (editing) {
        starts <- if (isTRUE(target$detail$changes$inherit_treatments))
          passage_inheritance(db,target$id)[[target$id]]
        row$carry <- list(main=treatment_display(starts,zone,db))
      } else {
        active <- ongoing_entries(db,c(row$id,parent_ids))
        active$group_id[active$group_id==row$id] <- "main"
        # Pool membership changes in the browser. Disambiguate only selected starts.
        active$started <- local_time(active$occurred_at,zone,disambiguate=TRUE)
        names(active)[names(active)=="treatment"] <- "name"
        row$carry <- split(records(active[c("id","name","started","origin")]),active$group_id)
      }
    }
    pool_options(stats::setNames(parents,parent_ids))
    pool_ids(if (editing) parent_ids else character())
    begin_form(kind,row,vessels=vessels,media=media,from_freeze=!is.null(draft$freeze),no_plan=draft$no_plan,
               copied_plan=draft$copied_plan,target=target,event_id=target$id,version=if (editing) change_version(db),
               destination_ids=destination_ids,renamed_ids=renamed_ids)
    initial <- if (kind=="passage") max(1L,length(destinations)) else length(destinations)
    dest_ids(seq_len(initial))
    next_row(initial+1L)
    title <- if (editing) edit_title(target$display_kind,row) else
      tagList(if (kind=="passage") tags$span(class="freeze-prefix","Freeze & "),
              paste(title_for[[kind]],row$label,sep=" · "))
    performed <- if (editing) wide_field(p(paste("Performed",local_time(target$occurred_at,zone,disambiguate=TRUE)))) else
      performed_input(zone,draft$occurred_at)
    modal <- function(...,wide=FALSE,steps=FALSE) {
      if (editing) record_modal(title,...,edit_notes(target),topic="corrections",
                                wide=wide,steps=steps,kind="branch_edit",saved_rows=length(destinations),
                                void_action=void_button(db,form()))
      else operation_modal(title,scheduled=scheduled,passage_day=if (kind=="passage") performed,...,
        record_notes(draft=draft,options_title=if (kind=="passage") "Performed by" else "More options"),
        wide=wide,steps=steps)
    }
    if (kind=="split_group") {
      modal(performed,split_inputs(row,destinations,editing,scheduled=!is.null(scheduled),
                                  rename=target$detail$changes$rename))
      return()
    }
    collect <- tags$section(id="collection_section",class="collection-section",
      tags$h3("Collection and count"),
      field_grid(if (editing) performed,
        harvest_quantity_input(row,value=op$harvested %||% 1L),
        passage_rename_input(row,target),
        if (editing) lapply(unname(pool_options()),function(s) harvest_quantity_input(s,TRUE,s$harvested)),
        if (!editing && is.null(row$passage)) extra_fields("Passage options",
          wide_field(numericInput("destination_passage","Passage number for new groups (optional)",NA,min=0,max=1000000,step=1))),
        counter_inputs(op,passage=TRUE),
        if (!editing && length(pool_options())) extra_fields("Pool additional groups",
          wide_field(selectizeInput("extra_parents","Other groups collected into this suspension",
            choices=stats::setNames(names(pool_options()),vapply(pool_options(),`[[`,"","label")),multiple=TRUE)),
          wide_field(div(id="pool_counts",class="field-grid")))))
    modal(div(class="passage-sheet wide-field",`data-stage`="collection",
      div(class="passage-steps",role="group",`aria-label`="Passage form sections",
        tags$button(type="button",`data-passage-step`="collection",`aria-controls`="collection_section",
                    `aria-pressed`="true","Collection & count"),
        tags$button(type="button",`data-passage-step`="seeding",`aria-controls`="seeding_section",
                    `aria-pressed`="false","Seeding")),
      div(class="passage-columns",collect,destination_editor(vessels,row,destinations,editing,
          media,op$freeze,recent_freezing_media(db,row$cell_line_id),pool_options(),
          selected=match(target$destination_id %||% target$view_id %||% "",destination_ids,nomatch=1L)))),
      wide=TRUE,steps=TRUE)
  }
  edited_plan_fields <- function(f) {
    edits <- input$plan_edits
    c(f$freeze_edits,if (identical(edits$token,f$token)) unlist(edits$fields))
  }
  observeEvent(input$freeze_to_passage,{
    f <- req(form())
    req(f$kind=="freeze",is.null(pending()))
    tryCatch({
      # Preserve a partly filled stock, including the selected contents mode.
      # Nothing is submitted and no source is debited when switching forms.
      keys <- c(names(stock_fields),"vial_mode")
      stock <- stats::setNames(lapply(keys,function(key) input[[key]]),keys)
      draft <- c(list(freeze=stock,harvested=input$quantity,performed_by=input$performed_by,note=input$note,
                      occurred_at=performed_value(input,zone)),
                 counter_values(input))
      pick <- record_plan_choice(f,input)
      key <- pick$other %||% pick$key
      # Keep matching Freeze items, but pin only an explicit link. An automatic
      # match must still follow the performed date on the combined form.
      item <- if (scalar_text(key)) record_plan_item(db,key,f)
      scheduled <- if (!isTRUE(pick$automatic)) item
      draft$no_plan <- pick$opt_out
      draft$copied_plan <- f$copied_plan
      edited <- intersect(edited_plan_fields(f),c("quantity",keys))
      edited[edited=="quantity"] <- "harvested"
      branch_form("passage",f$group,scheduled=scheduled,draft=draft)
      form(c(form(),list(plan_item=scheduled$id,plan_revision=scheduled$revision,freeze_edits=edited)))
    },cultr_error=record_error)
  })
  # Leave existing inputs mounted, including empty or partially typed numbers.
  observeEvent(input$extra_parents, {
    req(form()$kind=="passage",is.null(form()$target))
    ids <- intersect(input$extra_parents, names(pool_options()))
    for (id in setdiff(pool_ids(),ids)) removeUI(paste0("#harvest_",id,"_row"))
    for (id in setdiff(ids,pool_ids()))
      insertUI("#pool_counts",ui=harvest_quantity_input(pool_options()[[id]],pooled=TRUE))
    pool_ids(ids)
  }, ignoreNULL=FALSE, priority=1)
  add_destination <- function(label=NULL,amounts=NULL,select=TRUE,copied=FALSE) {
    f <- req(form())
    req(f$kind %in% branch_kinds)
    if (length(dest_ids()) >= 50L) {info("Up to 50 destinations per operation."); return()}
    i <- next_row()
    next_row(i+1L)
    dest_ids(c(dest_ids(),i))
    editing <- !is.null(f$target)
    if (editing) {
      f$destination_ids[i] <- new_id(db)
      form(f)
    }
    if (f$kind=="split_group") insertUI("#split_destinations",ui=split_row(i,f$group,amounts,added=editing))
    else appendTab("destination_tabs",destination_tab(i,f$vessels,f$group,label,amounts,
                   use_conditions=copied,added=editing,media=f$media),select=select)
    if (select) session$onFlushed(function()
      session$sendCustomMessage("cultr-destination",list(index=i,focus=copied || f$kind=="split_group")),once=TRUE)
    invisible(i)
  }
  observeEvent(input$add_output,add_destination())
  observeEvent(input$duplicate_output,{
    f <- req(form())
    req(f$kind=="passage",is.null(f$target),is.null(pending()))
    i <- as.integer(req(input$destination_tabs))
    req(i %in% dest_ids())
    add_destination(amounts=copy_destination(input,i),copied=TRUE)
  })
  copy_planned <- function(replace=FALSE) {
    f <- req(form())
    req(is.null(pending()))
    tryCatch({
      key <- record_plan_choice(f,input)$choice %||% input$planned_choice
      if (replace) req(identical(key,f$replace_key))
      item <- record_plan_item(db,key,f,for_copy=TRUE)
      if (!item$id %in% names(f$plan_labels)) invalid("Schedule","Reopen the record to choose a plan item.")
      if (!has_planned_entries(item)) invalid("Schedule","This item has no values to copy.")
      applied <- apply_record_amounts(session,input,item,dest_ids(),function(label,amounts)
        add_destination(label,amounts,select=FALSE),freeze_plan=isTRUE(f$from_freeze) && item$kind=="freeze",
        edited=if (!replace) edited_plan_fields(f),
        rename_limit=if (passage_rename_open(f,input)) f$group$quantity)
      if (is.null(applied)) return(info("No values to copy into the current fields."))
      f$replace_key <- if (!applied) key
      if (applied) f$copied_plan <- list(id=item$id,revision=item$revision,
        caption=paste("Values copied from",f$plan_labels[[item$id]]))
      form(f)
      clear_record_error()
      session$sendCustomMessage("cultr-copy-plan",list(token=f$token,key=key,applied=applied,
                                                       caption=if (applied) f$copied_plan$caption))
      if (applied) info("Planned values copied. Review and adjust before saving.")
    },cultr_error=record_error)
  }
  observeEvent(input$use_planned,copy_planned())
  observeEvent(input$replace_planned,copy_planned(TRUE))
  observeEvent(input$remove_split, {
    req(form()$kind=="split_group")
    ids <- dest_ids()
    i <- input$remove_split
    if (!i %in% ids || (length(ids)==1L && !is.null(form()$target))) return()
    dest_ids(setdiff(ids,i))
    removeUI(paste0("#dest_",i,"_row"))
  })
  observeEvent(input$remove_output, {
    req(form()$kind=="passage")
    ids <- dest_ids()
    i <- as.integer(req(input$destination_tabs))
    if (!i %in% ids || length(ids) <= 1L) return()
    remaining <- setdiff(ids,i)
    dest_ids(remaining)
    removeTab("destination_tabs",target=as.character(i))
    updateTabsetPanel(session,"destination_tabs",selected=as.character(tail(remaining,1L)))
  })
  # A card can target a different group from the last History selection.
  group_form <- function(kind,row,scheduled=NULL,passage=NULL) {
    if (kind %in% branch_kinds) branch_form(kind,row,scheduled,passage=passage)
    else if (kind %in% lifecycle_kinds) lifecycle_form(kind,row,scheduled)
    else if (kind=="end_treatment") {
      req(length(row$ongoing_treatments)>0L)
      begin_form(kind,row)
      operation_modal(paste("End treatment ·",row$label),end_treatment_inputs(row,zone))
    } else event_form(kind,row,scheduled)
  }
  for (action in c("passage",card_menu_actions)) local({
    kind <- action
    observeEvent(input[[paste0("action_",kind)]],group_form(kind,req(selected())),ignoreInit=TRUE)
  })

  # An item can be linked from another screen without changing the return view.
  open_record <- function(kind,row=NULL,item=NULL,stock=NULL,from_plans=FALSE,passage=NULL) {
    form(NULL)
    if (kind=="register_group") register_form(item)
    else if (kind=="thaw") thaw_form(stock,item)
    else group_form(kind,row,item,passage)
    if (!is.null(item) && !is.null(form()))
      form(c(form(),list(from_plans=from_plans,plan_item=item$id,plan_revision=item$revision)))
  }
  if (isTRUE(session$userData$ai_enabled))
    mount_ai_records(input,session,db,zone,open_record,quick_form,open_edit,form,pending,dest_ids,add_destination)
  observeEvent(input$pick_stock,tryCatch({
    pick <- input$pick_stock
    refresh_versions()
    item <- if (!is.null(pick$plan)) record_plan_item(db,pick$plan,list(kind="thaw"))
    stock <- NULL
    if (!isTRUE(pick$external)) {
      matches <- Filter(function(s) identical(s$id,pick$id) && s$remaining_vials>0L,stock_catalogue())
      if (!length(matches)) return(info("This lot is no longer available. Choose another lot.",TRUE))
      stock <- matches[[1]]
    }
    open_record("thaw",stock=stock,item=item,from_plans=!is.null(item))
  },error=function(e) info(conditionMessage(e),TRUE)))
  mount_plans(input,session,db,zone,version,plan_revision,function(queue) {
    item <- queue[[1]]
    kind <- item$kind
    rows <- lapply(queue,plan_record_group,db=db)
    row <- rows[[1]]
    if (kind %in% c("observe","feed")) return(quick_form(row,kind,rows,queue))
    if (kind=="thaw") {
      pick_offset(0L)
      return(showModal(stock_picker(item,stock_catalogue())))
    }
    open_record(kind,row,item,from_plans=TRUE)
  })

  prepare_record <- function(preview) {
    require_current_session(session)
    f <- req(form())
    plan_controls <- function(links) plan_link_controls(links,previous=f$previous_plans,rows=dest_ids(),
      performed=if (is.null(f$target) && !(f$kind=="register_group" && isTRUE(input$start_unknown)))
        as.character(input$performed_day),
      copied=f$copied_plan,group=f$group$id,
      observation_key=record_observation_key(f,input))
    return_to <- if (preview) "preview" else "save_record"
    preview <- preview || length(f$assisted)>0L
    req(is.null(pending()))
    tryCatch({
      if (!is.null(f$target)) {
        values <- record_edit_values(f,input,zone,dest_ids(),pool_ids())
        result <- review_edit(db,f,values)
        values$canceled_items <- result$canceled_items
        omission <- edit_omission(values,result$fields)
        pending(list(edit=values,links=result$links,return_to=return_to))
        if (!preview && !result$required && is.null(omission)) return(commit_record())
        return(show_review(paste("Preview edit ·",f$group$label),
                           if (!is.null(result$shortfall)) p(class="record-warning",role="alert",result$shortfall),
                           review_context(f$target$occurred_at,values$editor,zone,f$target$display_kind),
                           review_edit_ui(result,zone,f),
                           plan_controls(result$links),omission=omission))
      }
      op <- form_operation(f,input,zone,dest_ids(),pool_ids())
      if (f$kind=="correct" && (require_group(db,f$group$id)$revision != f$group$revision ||
          change_version(db)!=f$version))
        invalid("record","Records changed. Reopen the record to review the latest values.")
      if (f$kind %in% reference_edits && !identical(f$original,reference_row(db,f$kind,f$reference_id)))
        invalid("record","Reference data changed. Reopen the record to see the latest values.")
      pick <- record_plan_choice(f,input)
      key <- pick$key
      # Thaw needs the selected item to check its reserved label. Regroup
      # needs the normalized draft to distinguish an all-to-one rename.
      thaw <- if (f$kind=="thaw" && scalar_text(key)) record_plan_item(db,key,f)
      draft <- dispatch_tool(db,"preview_operation",list(operation=op),c(ctx,list(plan_item=thaw$id)))
      if (is_rename_only(draft) && is.null(f$plan_item)) key <- NULL
      preferred <- if (scalar_text(key)) thaw %||% record_plan_item(db,key,f)
      if (isTRUE(f$from_freeze) && is.null(op$freeze) && identical(preferred$kind,"freeze")) preferred <- NULL
      links <- plan_link_preview(db,draft,preferred$id)
      # A pooled or unassigned item can be selected only in Preview. Adding
      # another source does not invalidate that item's own ID and revision.
      if (scalar_text(pick$other)) {
        id <- plan_link_id(links$candidates,pick$other)
        if (is.null(id)) session$sendCustomMessage("cultr-clear-plan",f$token)
        else links$preferred <- id
      }
      omission <- important_omission(draft$operation)
      pending(list(id=draft$draft_id,key=new_id(db),links=links,
                   day=if (!is.null(op$occurred_at)) as.character(input$performed_day),
                   return_to=return_to))
      required <- !is.null(draft$changes$shortfall) || f$kind %in% reference_edits ||
        (f$kind=="correct" && length(draft$changes$impact)>0L)
      action <- if (f$kind=="split_group") history_operation(list(kind=f$kind,details=draft)) else
        if (!is.null(op$freeze)) "Freeze & Passage" else title_for[[f$kind]]
      if (!preview && !required) {
        if (is.null(links) && is.null(omission)) return(commit_record())
        return(show_review(paste("Confirm ·",action),
          if (!is.null(draft$observation)) review_observation(draft$observation,draft$changes$quantity_before),
          plan_controls(links),omission=omission))
      }
      show_review(paste(c("Preview",action,if (f$kind=="note") f$group$label),collapse=" · "),
        lapply(draft$warnings,function(w) p(class="record-warning",role="alert",w)),
        record_review_ui(f,draft,zone,all_masters()),
        plan_controls(links),omission=omission)
    },cultr_error=record_error)
  }
  observeEvent(input$preview,prepare_record(TRUE))
  observeEvent(input$save_record,record_request(prepare_record(FALSE)))
  resume_editing <- function() {
    draft <- pending()
    target <- draft$return_to
    # Void has no routing controls. Returning from it leaves the edit choices intact.
    if (is.null(draft$void) && (!is.null(draft$links) || !is.null(form()$previous_plans))) {
      f <- form()
      f$previous_plans <- remember_plan_choices(draft$links,input,dest_ids())
      form(f)
    }
    pending(NULL)
    removeUI(selector="#record-review", immediate=TRUE)
    session$sendCustomMessage("cultr-focus",target)
  }
  observeEvent(input$edit_record, resume_editing())
  commit_record <- function() {
    require_current_session(session)
    draft <- req(pending())
    req(is.null(draft$void),is.null(draft$quick))
    tryCatch({
      choices <- plan_link_inputs(draft$links,input)
      shown <- selected()
      if (!is.null(draft$edit)) {
        f <- req(form())
        result <- commit_edit(db,f,draft$edit,ctx,choices$routes)
        forget_removed_groups(vapply(result$removed,`[[`,"","group_id"))
        refresh_versions()
        if (inventory()=="ended" && identical(shown$status,"ended") && identical(selected()$status,"active"))
          show_saved_group(shown$id)
        if (f$target$kind %in% c("observe","feed","treat")) keep_observation_selection(shown)
        pending(NULL)
        form(NULL)
        removeModal()
        info("Changes saved.")
        return()
      }
      saved <- dispatch_tool(db,"commit_operation",list(draft_id=draft$id,request_id=draft$key),
                             c(ctx,list(plan_links=choices)))
      opt_out <- c(if (isTRUE(record_plan_choice(form(),input)$opt_out)) saved$event_id,
                   if (identical(record_observation_key(form(),input),"none"))
                     saved$observation_event_id)
      refresh_versions()
      if (!is.null(draft$day)) session$userData$last_record_day <- draft$day
      if (!is.null(saved$observation_event_id)) keep_observation_selection(shown)
      if (saved$kind == "register_group") {
        show_saved_group(saved$entity_id)
        if (!isTRUE(form()$from_plans)) group_context$open(saved$entity_id)
      }
      if (!is.null(saved$retained_label) && (saved$kind=="split_group" ||
          (saved$kind=="passage" && identical(shown$id,saved$entity_id)))) {
        show_saved_group(saved$entity_id)
      } else if (saved$kind=="split_group" && length(saved$children)) {
        id <- saved$children[[1]]$group_id
        show_saved_group(id)
        if (!isTRUE(form()$from_plans)) group_context$open(id)
      }
      pending(NULL)
      form(NULL)
      removeModal()
      saved_notice(list(saved),opt_out)
    },cultr_error=function(e) {resume_editing(); record_error(e)})
  }
  observeEvent(input$commit,record_request(commit_record()))
}
