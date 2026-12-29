# Inline symbols use the same ink as their button or label.
culture_icon <- function(name, inline=FALSE) {
  path <- switch(name,
    operator = "M16 8a4 4 0 1 1-8 0 4 4 0 0 1 8 0M4 21v-2a5 5 0 0 1 5-5h6a5 5 0 0 1 5 5v2",
    note = "M4 3h16v12l-6 6H4zM14 21v-6h6M8 8h8M8 12h5",
    list = "M3 5h18M3 12h18M3 19h18",
    grid = "M2 3h20v7H2zM2 14h20v7H2zM9 3v7m0 4v7",
    compact = "M2.5 2.5h19v19h-19zM2.5 9h19M10 9v12.5M14 2.5V9",
    filter = "M3 4h18l-7 8v6l-4 2v-8Z",
    up = "M5 4h14M12 21V8m-6 6 6-6 6 6",
    down = "M5 20h14M12 3v13m-6-6 6 6 6-6",
    plan = "M6 5h12q3 0 3 3v10q0 3-3 3H6q-3 0-3-3V8q0-3 3-3ZM7 3v4m10-4v4M3 10h18M7 14h5m0 3.6h5",
    lineage = "M9 2h6v5H9zM12 7v5m-7 4v-4h14v4M2 16h6v5H2zM16 16h6v5h-6z",
    compare = "M3 3v18h18M6 13l5-6 4 3 6-7M6 18l1.5-1.5m2-2L11 13m2 1.5 2 1.5m2-2 1-1m2-2 1-1",
    clock = "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 6v6l4 2",
    register_group = "M8 5H6a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2h-2M9 2h6q1 0 1 1v3q0 1-1 1H9q-1 0-1-1V3q0-1 1-1ZM9 14h6M12 11v6",
    thaw = "M3 3h9v4H3zM4 7v11a3 3 0 0 0 3 3h1a3 3 0 0 0 3-3V7M4 14h7M18.5 18V6m-3.5 3.5L18.5 6 22 9.5",
    vial = "M7 2h10v5H7zM8 7v12a3 3 0 0 0 3 3h2a3 3 0 0 0 3-3V7M8 14h8M11 4v1m2-1v1",
    observe = "M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12ZM15 12a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
    feed = "M12 2C10 5 5 10 5 14a7 7 0 0 0 14 0c0-4-5-9-7-12ZM8.5 14a3.5 3.5 0 0 0 3.5 3.5",
    passage = "M10 6a4 4 0 1 1-8 0 4 4 0 1 1 8 0M22 18a4 4 0 1 1-8 0 4 4 0 1 1 8 0M13 6h3a2 2 0 0 1 2 2v3m-3-3 3 3 3-3",
    rename = "M3 21l5-1L21 7l-4-4L4 16zM14 6l4 4M4 16l4 4",
    regroup=,split_group = "M9 2h6v6H9zM2 16h6v6H2zM16 16h6v6h-6zM12 8v4M5 16v-4h14v4",
    treat = "M4 13.5 13.5 4a4.6 4.6 0 0 1 6.5 6.5L10.5 20A4.6 4.6 0 0 1 4 13.5ZM8.75 8.75l6.5 6.5",
    end_treatment = "M10.2 7.3 13.5 4a4.6 4.6 0 0 1 6.5 6.5L16.9 14M13.8 16.7 10.5 20A4.6 4.6 0 0 1 4 13.5L7.2 10.3M2.5 2.5l19 19",
    freeze = "M12 2v20M3.3 7l17.4 10M3.3 17l17.4-10M9 4l3 3 3-3M9 20l3-3 3 3M4 10l3.6-1.5L7 5M17 19l-.6-3.5L20 14M4 14l3.6 1.5L7 19M17 5l-.6 3.5L20 10",
    harvest_cells = "M12 3v12M6.5 9.5 12 15l5.5-5.5M3 15v4q0 2 2 2h14q2 0 2-2v-4",
    harvest_supernatant = "M3 3h18M3 3l2.5 3v12q0 3 3 3h7q3 0 3-3V3M5.5 12q3.25-2 6.5 0t6.5 0",
    end = "M4 22V4q4-3 8-1t8 0v11q-4 2-8 0t-8 1",
    location = "M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 0 1 16 0M15 10a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
    flask = "M8 3h8M10 3v6L3 19q-1 2 2 2h14q3 0 2-2L14 9V3M7 14h10",
    plate = "M2 5h20v14H2zM6 10h.5M12 10h.5M18 10h.5M6 14h.5M12 14h.5M18 14h.5",
    dish = "M22 9a10 4 0 1 1-20 0 10 4 0 1 1 20 0M2 9v6a10 4 0 0 0 20 0V9M8 9h.3M12 8h.3M15 10h.3")
  if (is.null(path)) return(NULL)
  tags$svg(class=if (inline) "operation-icon",viewBox="0 0 24 24",width=18,height=18,fill="none",stroke="currentColor",
    `stroke-width`=1.8,`stroke-linecap`="round",`stroke-linejoin`="round",`aria-hidden`="true",
    tags$path(d=path))
}

culture_action <- function(kind,label=title_for[[kind]],...) {
  id <- if (kind %in% c("observe","feed")) kind else paste0("action_",kind)
  actionButton(id,tagList(culture_icon(kind),label),...)
}

# The group header puts Note and End treatment beside the relevant details.
card_menu_actions <- c("note","split_group","treat","end_treatment","freeze",
                       "harvest_cells","harvest_supernatant","end")

card_menu <- function() {
  div(id="card_menu",class="culture-actions card-menu",role="group",hidden=NA,
    `aria-labelledby`="card_menu_label",tags$strong(id="card_menu_label"),
    plan_group_button(),
    lapply(card_menu_actions,function(kind)
      tags$button(type="button",class="btn btn-default",`data-action`=kind,
                  culture_icon(kind),title_for[[kind]])))
}

short_passage <- function(r) paste0("P",r$passage %||% "?")

culture_view_control <- function() {
  div(id="culture_view",role="group",`aria-label`="Culture layout",
    lapply(c("list","grid","compact"),function(mode) {
      label <- switch(mode,list="List view",grid="Grid view",compact="Compact grid")
      tags$button(type="button",title=label,`aria-label`=label,`data-view`=mode,
        `aria-pressed`=if (mode=="grid") "true" else "false",culture_icon(mode))
    }))
}

search_control <- function(id,label,placeholder) {
  tagList(textInput(id,label,placeholder=placeholder),
    tags$button(type="button",id=paste0("clear-",id),class="search-clear",`aria-controls`=id,
                `aria-label`="Clear search",title="Clear search","×"))
}

ended_sorts <- c("End date · newest first"="end_date_desc",
                 "End date · oldest first"="end_date_asc",culture_sorts)

registration_action <- function(db) {
  available <- query(db,"SELECT EXISTS(SELECT 1 FROM cell_lines) AS lines,
                               EXISTS(SELECT 1 FROM vessels) AS vessels")
  if (!available$lines) return(actionButton("setup_line","Add cell line",class="btn-primary"))
  if (!available$vessels) return(actionButton("setup_vessel","Add vessel",class="btn-primary"))
  actionButton("new_group",tagList(culture_icon("register_group"),"Register group"),class="btn-primary")
}

empty_inventory <- function(db,status,search,origin=NULL,show_archived=FALSE) {
  if (!blank(search) || !is.null(origin)) {
    message <- if (!is.null(origin)) "No matches in this lineage." else switch(status,
      frozen="No frozen stock matches this search.",ended="No matching ended cultures.",
      active="No cultures match this search.")
    return(div(class="empty actions",message,
      actionLink("clear_inventory",if (is.null(origin)) "Clear search" else "Clear filters")))
  }
  if (status=="frozen") return(p(class="empty","No frozen stock on this page."))
  ended <- nrow(query(db,"SELECT 1 FROM culture_groups WHERE status='ended' LIMIT 1"))>0L
  if (status=="ended") return(div(class="empty actions","No matching ended cultures.",
    if (ended && !show_archived) actionLink("view_archived","Show archived")))
  div(class="empty actions","No active cultures.",
    if (nrow(query(db,"SELECT 1 FROM frozen_stocks LIMIT 1"))) actionLink("view_frozen","Frozen stock"),
    if (ended) actionLink("view_ended","Ended cultures"))
}

inventory_filters_ui <- function() {
  div(class="search-row inventory-filters",
    selectInput("inventory","Inventory",c("Active cultures"="active","Frozen stock"="frozen",
      "Ended cultures"="ended"),selectize=FALSE),
    tags$button(id="inventory_more",type="button",`aria-controls`="inventory_options",
                `aria-expanded`="false",`aria-label`="Filters",culture_icon("filter"),tags$span("Filters")),
    div(id="inventory_options",
      conditionalPanel("input.inventory === 'frozen'",class="culture-search stock-search",
        search_control("stock_search","Find frozen stock","Stock, cell line, source or location")),
      conditionalPanel("input.inventory !== 'frozen'",class="culture-search group-search",
        search_control("search","Find a culture","Group, cell line, clone or location")),
      conditionalPanel("input.inventory === 'active'",class="culture-sort",
        selectInput("culture_sort","Sort by",culture_sorts,selectize=FALSE)),
      conditionalPanel("input.inventory === 'ended' && input.ended_view !== 'lineage'",class="culture-sort",
        selectInput("ended_sort","Sort by",ended_sorts,selectize=FALSE)),
      conditionalPanel("input.inventory === 'ended'",class="archive-visibility",
        checkboxInput("show_archived","Show archived",FALSE))),
    conditionalPanel("input.inventory === 'ended'",class="lineage-controls ended-switch",
      radioButtons("ended_view",tags$span(class="sr-only","Ended view"),c(List="list",Lineage="lineage"),inline=TRUE)),
    conditionalPanel("input.inventory === 'active'",class="culture-switch",
      tags$label(class="lineage-toggle",title="Group by lineage",
        tags$input(type="checkbox",id="group_by_lineage",class="sr-only",checked=NA),
        tags$span(culture_icon("lineage"),tags$span("Group by lineage"))),
      culture_view_control()))
}

# Include all contributors and the generated labels of unnamed stocks. Filter
# before paging so a match on a later page is reachable from the first one.
filtered_stocks <- function(db,search,labels,offset=0L) {
  filtering <- !blank(search)
  sql <- paste(stock_select,"ORDER BY e.sort_at DESC,s.label,s.id LIMIT ? OFFSET ?")
  rows <- records(query(db,sql,if (filtering) -1L else 21L,if (filtering) 0L else offset))
  if (!length(rows)) return(rows)
  sources <- stock_pool_sources(db,rows)
  rows <- lapply(rows,function(s) {
    s$pool_sources <- sources[[s$freeze_event_id]]
    s
  })
  if (!filtering) return(rows)
  term <- label_keys(search)
  matches <- Filter(function(s) {
    pool <- vapply(s$pool_sources,`[[`,"","label")
    values <- c(labels[s$id],s$cell_line,s$source_label,pool,s$storage_location)
    any(grepl(term,tolower(values),fixed=TRUE))
  },rows)
  head(if (offset) tail(matches,-offset) else matches,21L)
}

# Feed and treatment ages follow the lab calendar, including date-only entries.
elapsed_days <- function(at,zone,now) {
  as.integer(as.Date(now,tz=zone)-as.Date(local_day(at,zone)))
}

treatment_age <- function(at,zone,now=Sys.time()) {
  days <- elapsed_days(at,zone,now)
  if (days<0L) return(paste("Starts",local_time(at,zone,compact=TRUE)))
  paste("Active ·",days,ngettext(days,"day","days"))
}

# Never infer a clock time for a date-only record.
relative_time <- function(at,zone,days_only=FALSE,now=Sys.time()) {
  if (is.null(at)) return("—")
  days <- elapsed_days(at,zone,now)
  if (days<0L) return(local_time(at,zone,compact=TRUE))
  if (days==1L) return("Yesterday")
  if (days>1L) return(paste(days,"days ago"))
  if (days_only || day_only(at)) return("Today")
  instant <- as.POSIXct(at,format="%Y-%m-%dT%H:%M:%SZ",tz="UTC")
  minutes <- floor(as.numeric(difftime(now,instant,units="mins")))
  if (minutes<0) return(local_time(at,zone,compact=TRUE))
  if (!minutes) return("Just now")
  if (minutes<60) return(paste(minutes,"min ago"))
  hours <- minutes %/% 60
  paste(hours,ngettext(hours,"hour","hours"),"ago")
}

inventory_time <- function(at,zone,text=relative_time(at,zone)) {
  if (is.null(at)) return("—")
  tags$time(datetime=at,title=local_time(at,zone),text)
}

last_feed_text <- function(r,zone) {
  age <- relative_time(r$last_feed_at,zone,days_only=TRUE)
  if (identical(r$last_feed_kind,"passage")) paste(age,"(passage)") else age
}

last_feed_time <- function(r,zone) inventory_time(r$last_feed_at,zone,last_feed_text(r,zone))

quick_button <- function(r,kind,...,class=NULL) {
  tags$button(type="button",class=class,`data-quick-action`=kind,`data-group-id`=r$id,
    tags$span(class="sr-only",r$label,if (kind=="observe") " Observe "),...,
    tags$span(class="scheduled-today",hidden=NA,title="Scheduled today",
              culture_icon("plan"),tags$span(class="sr-only","Scheduled today")))
}

inventory_seeding <- function(db,rows) {
  missing <- which(vapply(rows,function(r)
    identical(r$culture_mode,"suspension") && is.null(r$last_observed_at),TRUE))
  density <- suspension_passage_density(db,vapply(rows[missing],`[[`,"","id"))
  for (i in which(is.finite(density))) rows[[missing[i]]]$seeding_live_cells_ml <- density[i]
  rows
}

card_observation <- function(r,zone,detail=FALSE) {
  at <- r$last_observed_at
  pct <- if (!is.null(at)) r$last_confluence_pct
  live <- r$last_live_cells_ml
  seed <- r$seeding_live_cells_ml
  reading <- tagList(
    if (!is.null(pct)) tags$span(class="card-ring",style=paste0("--observed:",pct,"%"),`aria-hidden`="true"),
    tags$span(class="card-reading",
      if (!is.null(at)) tagList(
        tags$strong(observation_reading(pct,live)),if (detail && !is.null(pct)) "Confluence",
        if (detail && !is.null(r$last_volume_per_vessel_ml)) tags$span(class="card-metric",
          paste(r$last_volume_per_vessel_ml,"mL/vessel · "),cell_count(r$last_total_live_cells)," total"),
        inventory_time(at,zone),
        if (!is.null(r$last_observation_group_id) && r$last_observation_group_id!=r$id)
          tags$span(class="card-origin",paste("From",r$last_observation_group_label)))
      else if (!is.null(seed)) tagList(tags$span(class="card-metric","Seeding density"),
        tags$strong(observation_reading(NULL,seed)))
      else tagList("No observation",tags$span(class="card-metric",
        if (identical(r$culture_mode,"suspension")) "Live cells/mL" else "Confluence"))))
  link <- tags$span(class="observation-link",`aria-hidden`=if (!detail) "true",
                    culture_icon("observe"),tags$span("Observe"))
  if (detail) return(actionButton("observe",tagList(reading,link),class="card-observation"))
  quick_button(r,"observe",reading,link,class="card-observation")
}

card_feed <- function(r,zone) {
  div(class="card-condition",`data-condition`="feed",culture_icon("feed"),tags$span("Last feed"),
      last_feed_time(r,zone))
}

card_treatment <- function(r,zone) {
  n <- length(r$ongoing_treatments)
  if (!n) return(NULL)
  entry <- r$ongoing_treatments[[1L]]
  div(class="card-condition",`data-condition`="treat",
    culture_icon("treat"),tags$span(class="card-treatment",title=entry$treatment,entry$treatment),
    if (n>1L) tags$button(type="button",class="card-passage treatment-more",
      `aria-label`=paste("More ongoing treatments for",r$label),
      `data-treatments`=paste(vapply(r$ongoing_treatments[-1L],function(t)
        paste(t$treatment,treatment_age(t$occurred_at,zone),sep=" — "),""),collapse="\n"),
      paste0("+",n-1L)),
    tags$time(class="treatment-age",datetime=entry$occurred_at,title=local_time(entry$occurred_at,zone),
              treatment_age(entry$occurred_at,zone)))
}

card_vessel <- function(r) {
  tags$span(class="card-vessel",title=r$quantity_unit,culture_icon(r$quantity_unit))
}

card_actions <- function(r) {
  div(class="card-actions",
    quick_button(r,"feed",culture_icon("feed"),"Feed",class="btn btn-default"),
    quick_button(r,"passage",culture_icon("passage"),"Passage",class="btn btn-default"),
    tags$button(type="button",class="btn btn-default card-more",`data-group-id`=r$id,
      `data-label`=r$label,`data-ongoing`=if (length(r$ongoing_treatments)) "true",
      title="More actions",`aria-label`=paste("More actions for",r$label),`aria-controls`="card_menu",
      `aria-expanded`="false",tags$span("…")))
}

culture_grid <- function(rows,selected_id,zone) {
  div(class="culture-grid",lapply(rows,function(r) {
    chosen <- identical(r$id,selected_id)
    tags$article(class=if (chosen) "culture-card chosen" else "culture-card",
      div(
        div(class="card-identity",
          card_vessel(r),
          div(class="card-name",
            tags$button(type="button",`data-culture-id`=r$id,`aria-pressed`=if (chosen) "true" else "false",r$label),
            tags$span(paste(c(r$cell_line,r$clone),collapse=" / "))),
          tags$span(class="card-passage",title=paste("Passage",r$passage %||% "unknown"),short_passage(r))),
        div(class="card-facts",paste(r$quantity,"×",r$vessel))),
      div(card_observation(r,zone),card_feed(r,zone),card_treatment(r,zone)),
      card_actions(r))
  }))
}

ended_operation <- function(exit) {
  if (is.null(exit$kind)) return("—")
  if (exit$kind=="passage" && !is.null(exit$stock_id)) return("Freeze & Passage")
  history_kind(exit$kind)
}

ended_destination <- function(exit,zone) {
  if (!length(exit$children) && is.null(exit$stock_id))
    return(exit$reason %||% exit$sample_label %||% "—")
  div(class="ended-links",
    lapply(exit$children,function(child)
      tags$button(type="button",class="group-link",`data-source-id`=child$id,child$label)),
    if (!is.null(exit$stock_id))
      tags$button(type="button",class="group-link",`data-read-stock`=exit$stock_id,
        "Stock · ",stock_display(exit$stock_label,exit$stock_id,exit$occurred_at,zone)))
}

# Scheduled batches keep list order. Repeat the heading when a lineage returns.
lineage_blocks <- function(origins,keys=inventory_origin_keys(origins),consecutive=FALSE) {
  if (consecutive) {
    runs <- rle(keys)$lengths
    keys <- rep(seq_along(runs),runs)
  }
  sections <- split(seq_along(keys),factor(keys,levels=unique(keys)))
  lapply(sections,function(indices) {
    roots <- origins[[indices[1L]]]
    if (length(roots)>1L) roots <- roots[label_order(vapply(roots,`[[`,"","display"))]
    list(indices=indices,roots=roots)
  })
}

# A shared section can start on a previous page, so repeat its heading here.
lineage_sections <- function(rows,zone,groups,origin_id) {
  ids <- vapply(rows,`[[`,"","id")
  sections <- lineage_blocks(groups$origins[ids],groups$keys[ids])
  origin_button <- function(root) {
    active <- identical(origin_id,root$id)
    kind <- if (root$kind=="thaw") "Thaw" else "Registered"
    day <- date_with_weekday(local_day(root$occurred_at,zone))
    tags$button(type="button",`data-inventory-origin`=root$id,
      `aria-pressed`=if (active) "true" else "false",
      title=if (active) "Show all lineages" else paste("Show only groups from",root$label),
      tags$strong(root$display),tags$span(paste(kind,day)))
  }
  lapply(sections,function(section) {
    origins <- section$roots
    heading <- tags$h3(class="inventory-lineage",culture_icon("lineage"),
      if (length(origins)>1L) "Pooled",lapply(origins,origin_button))
    list(heading=heading,indices=section$indices,pooled=length(origins)>1L)
  })
}

culture_inventory <- function(rows,selected_id,zone,grid,outcomes=NULL,sections=NULL,compact=FALSE) {
  if (grid) {
    grids <- if (is.null(sections)) culture_grid(rows,selected_id,zone) else
      lapply(sections,function(s) tags$section(
        class=if (s$pooled) "pooled",
        style=if (compact) paste0("--size:",length(s$indices)),
        s$heading,culture_grid(rows[s$indices],selected_id,zone)))
    classes <- c(if (length(rows)<=4L) "small-grid",if (compact) "compact-grid")
    return(div(class=paste(classes,collapse=" "),grids))
  }
  group_cell <- function(r) {
    tags$td(tags$button(type="button",class="group-link",`data-culture-id`=r$id,r$label),
      tags$span(class="card-passage",short_passage(r)),
      tags$small(paste(c(r$cell_line,r$clone),collapse=" / ")),
      if (r$status=="ended") tags$small(if (isTRUE(r$archived==1L)) "Archived" else paste("Record",substr(r$id,1,8))))
  }
  if (!is.null(outcomes)) {
    return(data_table(c("Group / cell line","Ended","Operation","Destination / reason","View"),
      lapply(rows,function(r) {
        exit <- outcomes[[r$id]]
        day <- local_day(exit$occurred_at,zone)
        tags$tr(class=if (identical(r$id,selected_id)) "chosen" else "",group_cell(r),
          tags$td(if (!is.null(exit$occurred_at)) tags$time(datetime=day,date_with_weekday(day)) else "—"),
          tags$td(if (!is.null(exit$kind)) culture_icon(exit$kind,inline=TRUE),ended_operation(exit)),
          tags$td(ended_destination(exit,zone)),tags$td(group_views(r)))
      })))
  }
  data_table(c("Group / cell line","Vessels","Last observation","Last feed","Record"),
    lapply(rows,function(r) tags$tr(class=if (identical(r$id,selected_id)) "chosen" else "",
      group_cell(r),tags$td(paste(r$quantity,"×",r$vessel),card_treatment(r,zone)),
      tags$td(card_observation(r,zone)),tags$td(last_feed_time(r,zone)),
      tags$td(card_actions(r)))),sections=sections)
}
