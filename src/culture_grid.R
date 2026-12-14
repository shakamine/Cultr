# Inline symbols use the same ink as their button or label.
culture_icon <- function(name, inline=FALSE) {
  path <- switch(name,
    operator = "M16 8a4 4 0 1 1-8 0 4 4 0 0 1 8 0M4 21v-2a5 5 0 0 1 5-5h6a5 5 0 0 1 5 5v2",
    note = "M4 3h16v12l-6 6H4zM14 21v-6h6M8 8h8M8 12h5",
    list = "M4 5h1m4 0h11M4 12h1m4 0h11M4 19h1m4 0h11",
    grid = "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z",
    clock = "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 6v6l4 2",
    register_group = "M8 5H6a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2h-2M9 2h6q1 0 1 1v3q0 1-1 1H9q-1 0-1-1V3q0-1 1-1ZM9 14h6M12 11v6",
    thaw = "M16 12a4 4 0 1 1-8 0 4 4 0 1 1 8 0M12 2v2M12 20v2M2 12h2M20 12h2M5 5l1.5 1.5M17.5 17.5 19 19M5 19l1.5-1.5M17.5 6.5 19 5",
    observe = "M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12ZM15 12a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
    feed = "M12 2C10 5 5 10 5 14a7 7 0 0 0 14 0c0-4-5-9-7-12ZM8.5 14a3.5 3.5 0 0 0 3.5 3.5",
    passage = "M10 6a4 4 0 1 1-8 0 4 4 0 1 1 8 0M22 18a4 4 0 1 1-8 0 4 4 0 1 1 8 0M13 6h3a2 2 0 0 1 2 2v3m-3-3 3 3 3-3",
    split_group = "M9 2h6v6H9zM2 16h6v6H2zM16 16h6v6h-6zM12 8v4M5 16v-4h14v4",
    treat = "M4 13.5 13.5 4a4.6 4.6 0 0 1 6.5 6.5L10.5 20A4.6 4.6 0 0 1 4 13.5ZM8.75 8.75l6.5 6.5",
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

short_passage <- function(r) paste0("P",r$passage %||% "?")

culture_view_control <- function() {
  div(id="culture_view",role="group",`aria-label`="Culture layout",
    lapply(c("list","grid"),function(mode) {
      label <- if (mode=="list") "List view" else "Grid view"
      tags$button(type="button",title=label,`aria-label`=label,`data-view`=mode,
        `aria-pressed`=if (mode=="grid") "true" else "false",culture_icon(mode))
    }))
}

card_observation <- function(r,zone) {
  if (is.null(r$last_observed_at))
    return(div(class="card-observation",tags$span(class="card-ring"),"No observation"))
  pct <- paste0(r$last_confluence_pct,"%")
  div(class="card-observation",title=paste("Last observation",local_time(r$last_observed_at,zone)),
    tags$span(class="card-ring",style=paste0("--observed:",pct),`aria-hidden`="true"),
    div(tags$strong(pct),gsub("_"," ",r$last_scope),
      tags$time(datetime=r$last_observed_at,local_time(r$last_observed_at,zone,TRUE)),
      if (r$last_observation_group_id!=r$id)
        tags$span(class="card-origin",paste("From",r$last_observation_group_label))))
}

card_condition <- function(kind,value,at,zone) {
  if (is.null(value)) return(NULL)
  label <- if (kind=="feed") "Medium" else "Treatment"
  div(class="card-condition",`data-condition`=kind,title=label,culture_icon(kind),
      tags$span(tags$span(class="sr-only",paste0(label," ")),value),
      if (!is.null(at)) tags$time(datetime=at,local_time(at,zone,TRUE)))
}

initial_treatment_label <- function(r) {
  if (!is.null(r$initial_treatment)) paste("Initial ·",r$initial_treatment)
}

treatment_rows <- function(r,zone,grid=FALSE) {
  entries <- r$recent_treatments
  if (!length(entries)) return(NULL)
  earlier <- r$treatment_count-length(entries)
  tagList(lapply(entries,function(entry) {
    if (grid) return(card_condition("treat",entry$treatment,entry$occurred_at,zone))
    div(class="list-treatment",culture_icon("treat"),tags$span(entry$treatment),
        tags$time(datetime=entry$occurred_at,local_time(entry$occurred_at,zone,TRUE)))
  }),if (earlier>0L) tags$small(class="earlier-treatments",
      paste0("+",earlier," earlier ",ngettext(earlier,"treatment","treatments")," in History")))
}

culture_grid <- function(rows,selected_id,zone) {
  div(class="culture-grid",lapply(rows,function(r) {
    chosen <- identical(r$id,selected_id)
    tags$article(class=if (chosen) "culture-card chosen" else "culture-card",
      div(
        div(class="card-identity",
          tags$span(class="card-vessel",title=r$quantity_unit,culture_icon(r$quantity_unit)),
          div(class="card-name",
            tags$button(type="button",`data-culture-id`=r$id,`aria-pressed`=if (chosen) "true" else "false",r$label),
            tags$span(paste(c(r$cell_line,r$clone),collapse=" / "))),
          tags$span(class="card-passage",title=paste("Passage",r$passage %||% "unknown"),short_passage(r))),
        div(class="card-facts",
          tags$span(paste(r$quantity,"×",r$vessel)),
          tags$span(class="card-age",title="Time since start",culture_icon("clock"),elapsed_time(r,zone))),
        if (!is.null(r$medium) || !is.null(r$treatment)) div(class="card-conditions",
          card_condition("feed",r$medium,r$medium_at,zone),
          card_condition("treat",initial_treatment_label(r),NULL,zone),
          treatment_rows(r,zone,grid=TRUE)),
        if (!is.null(r$location)) div(class="card-location",culture_icon("location"),r$location)),
      div(class="card-footer",card_observation(r,zone),group_views(r)))
  }))
}
