# The summary stays short even for a passage with many destinations.
# Each disclosure uses the full width for its tables and audit metadata.
history_headline <- function(e,group,zone) {
  d <- e$details
  ch <- d$changes
  if (e$kind %in% c("passage","seed_more","split_group")) {
    from <- if (length(ch$sources)) paste(vapply(ch$sources,function(x) x$label,""),collapse=" + ") else
      ch$source %||% e$owner_label %||% "Suspension"
    # Reused labels are common. Match the recorded destination by ID, including
    # a destination whose history is inherited through a split or identification.
    dest <- match(e$history_group_id %||% group$id,vapply(d$children,function(x) x$group_id,""))
    count <- ch$measurement$counts$live_cells
    if (!is.na(dest)) {
      n <- d$children[[dest]]$quantity
      allocation <- if (length(ch$allocations)) ch$allocations[[dest]]
      unit <- allocation$unit %||% group$quantity_unit
      return(tagList(paste("From",from,"·",n,unit_name(unit,n!=1L)),
        if (!blank(allocation$live_per_unit)) tagList(" · ",cell_count(allocation$live_per_unit),
          paste0(" live cells/",unit,if (allocation$mode=="live_cells") " (target)")),
        if (!blank(count)) tagList(" · ",cell_count(count)," live cells in suspension")))
    }
    to <- paste(vapply(d$children,function(x) paste(x$label,"×",x$quantity),""),collapse=", ")
    return(tagList(paste(from,"→",to),if (e$kind=="split_group" && ch$remaining>0)
      paste(" · ",ch$remaining,"remaining in",from),if (!blank(count)) tagList(" · ",cell_count(count)," live cells")))
  }
  switch(e$kind,
    register_group=tagList(paste(e$target_quantity,"×",group$vessel),
      if (!is.null(d$seed_live_per_unit)) tagList(" · ",cell_count(d$seed_live_per_unit),paste(" live cells /",group$quantity_unit))),
    observe=paste0(e$confluence_pct,"% confluence",if (!is.null(e$method)) paste0(" · ",e$method)," (",e$value_basis,")"),
    feed=e$medium %||% "Medium unknown",
    identify=paste(ch$source,"→",ch$unit_label),
    treat=paste(ch$previous_treatment %||% "Untreated","→",ch$treatment),
    freeze=tagList(paste(ch$vials_frozen,ngettext(ch$vials_frozen,"vial frozen","vials frozen"),"·",
      stock_display(ch$stock_label,d$stock_id,e$occurred_at,zone)),
      if (!is.null(vial_description(ch))) tagList(" · ",vial_description(ch))),
    thaw=paste(if (identical(ch$source_type,"external")) paste(c("External vials",ch$source),collapse=" · ") else
      stock_display(ch$stock_label,d$stock_id), "→",ch$destination,"×",ch$occupied_units),
    harvest_cells=,harvest_supernatant=paste(c(ch$sample,collection_volume(ch),
      if (e$kind=="harvest_supernatant" && is.null(ch$volume_ml)) "Volume unknown",
      if (e$kind=="harvest_cells") paste(ch$quantity_before,"→",ch$quantity_after,"active vessels")),collapse=" · "),
    end=paste(c(d$operation$disposition,d$operation$reason),collapse=" · "),
    correct=tagList(if (!is.null(ch$anchor)) paste0(ch$anchor," · "),correction_line(ch,zone)))
}

history_event <- function(e,group,zone) {
  operation <- switch(e$kind,observe="Observation",feed="Feed",register_group="Group registered",
                      seed_more="Additional seeding",title_for[[e$kind]])
  scope <- history_scope(e,group)
  entry <- paste(c(if (e$channel=="mcp") "MCP" else "Shiny",e$performed_by,local_time(e$recorded_at,zone)),collapse=" · ")
  secondary <- if (e$kind=="correct") e$details$changes$reason else e$note
  inherited <- !is.null(e$history_group_id) && e$history_group_id!=group$id
  tags$article(class=paste("history-item",if (e$kind=="correct") "history-edit"),
    tags$details(class="history-event",
      tags$summary(
        tags$time(class="history-time",datetime=e$occurred_at,local_time(e$occurred_at,zone)),
        tags$strong(class="history-kind",operation),
        tags$span(class="history-text",
          tags$span(class="history-headline",
            if (inherited) tags$span(class="history-origin",paste("Earlier ·",e$history_group_label)),
            history_headline(e,group,zone)),
          if (!blank(secondary)) tags$span(class="history-note",secondary))),
      div(class="history-body",
        if (e$kind %in% branch_kinds && e$kind!="treat") branch_summary(e$kind,e$details$changes,history=TRUE),
        if (e$kind %in% lifecycle_kinds) lifecycle_summary(e$kind,e$details,group$quantity_unit,zone,history=TRUE),
        div(class="history-meta",
          tags$span(tags$strong("Scope / quantity"),scope),
          tags$span(tags$strong("Entry"),entry)))),
    edit_record_button(e,group$id))
}

history_list <- function(events,group,zone,source=FALSE,order="asc") {
  oldest <- order=="asc"
  tagList(div(class="history-head",
    tags$h3(if (source) group$label else "History"),
    lineage_button(group),
    tags$button(type="button",class="group-link",`data-history-order`=if (oldest) "desc" else "asc",
      title=if (oldest) "Show newest first" else "Show oldest first",
      if (oldest) "↑ Oldest first" else "↓ Newest first"),
    tags$span(class="history-number",paste("Passage",group$passage %||% "unknown")),
    tags$button(type="button",class="group-link",`data-passage-group`=group$id,"Edit passage")),
    div(class="history-list",lapply(head(events,20L),history_event,group=group,zone=zone)))
}
