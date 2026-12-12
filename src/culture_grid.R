# Inline symbols use the same ink as their button or label.
culture_icon <- function(name) {
  path <- switch(name,
    list = "M4 5h1m4 0h11M4 12h1m4 0h11M4 19h1m4 0h11",
    grid = "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z",
    clock = "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 6v6l4 2",
    location = "M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 0 1 16 0M15 10a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
    flask = "M8 3h8M10 3v6L3 19q-1 2 2 2h14q3 0 2-2L14 9V3M7 14h10",
    well = "M2 5h20v14H2zM6 10h.5M12 10h.5M18 10h.5M6 14h.5M12 14h.5M18 14h.5",
    dish = "M22 9a10 4 0 1 1-20 0 10 4 0 1 1 20 0M2 9v6a10 4 0 0 0 20 0V9M8 9h.3M12 8h.3M15 10h.3")
  tags$svg(viewBox="0 0 24 24",width=18,height=18,fill="none",stroke="currentColor",
    `stroke-width`=1.8,`stroke-linecap`="round",`stroke-linejoin`="round",`aria-hidden`="true",
    tags$path(d=path))
}

culture_view_control <- function() {
  div(id="culture_view",role="group",`aria-label`="Culture layout",
    lapply(c("list","grid"),function(mode) {
      label <- if (mode=="list") "List view" else "Grid view"
      tags$button(type="button",title=label,`aria-label`=label,`data-view`=mode,
        `aria-pressed`=if (mode=="list") "true" else "false",culture_icon(mode))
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

culture_grid <- function(rows,selected_id,zone) {
  div(class="culture-grid",lapply(rows,function(r) {
    chosen <- identical(r$id,selected_id)
    conditions <- c(r$medium,r$treatment)
    tags$article(class=if (chosen) "culture-card chosen" else "culture-card",
      div(
        div(class="card-identity",
          tags$span(class="card-vessel",title=r$quantity_unit,culture_icon(r$quantity_unit)),
          div(class="card-name",
            tags$button(type="button",`data-culture-id`=r$id,`aria-pressed`=if (chosen) "true" else "false",r$label),
            tags$span(paste(c(r$cell_line,r$clone),collapse=" / "))),
          tags$span(class="card-passage",title=paste("Passage",r$passage %||% "unknown"),
            paste0("P",r$passage %||% "?"))),
        div(class="card-facts",
          tags$span(paste(r$quantity,"×",r$vessel)),
          tags$span(class="card-age",title="Time since start",culture_icon("clock"),elapsed_time(r,zone))),
        if (length(conditions)) div(class="card-conditions",paste(conditions,collapse=" · ")),
        if (!is.null(r$location)) div(class="card-location",culture_icon("location"),r$location)),
      div(class="card-footer",card_observation(r,zone),lineage_button(r)))
  }))
}
