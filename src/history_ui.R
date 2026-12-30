rename_summary <- function(rename) paste(rename$previous,"→",rename$replacement)

passage_rename_summary <- function(changes) {
  paste0("Source ",rename_summary(changes$rename)," (",changes$sources[[1]]$remaining," remaining)")
}

# After a split, the viewed group can inherit a different group's destination.
# Use the same recorded ID for the summary and the initial edit tab.
history_destination <- function(e,view_id) {
  if (!e$kind %in% branch_kinds) return(NULL)
  id <- e$history_group_id %||% view_id
  position <- match(id,vapply(e$details$children,function(x) x$group_id,""))
  if (!is.na(position)) list(id=id,position=position)
}

# Split and Rename inherit the episode. Only an incoming Passage starts a
# new one, even when an outgoing transfer reuses the same display label.
history_episode <- function(db,group,events) {
  origin <- Find(function(e) is.null(e$voided) && (
    (e$kind %in% c("register_group","thaw") && e$group_id==e$history_group_id) ||
    (e$kind=="passage" && !is.null(history_destination(e,group$id)))),events)
  end <- if (group$status=="ended") ended_outcomes(db,group$id)[[group$id]]$occurred_at
  allocation <- if (identical(origin$kind,"passage")) {
    origin$details$changes$allocations[[history_destination(origin,group$id)$position]]
  }
  list(start=group$started_at %||% group$started_on,end=end,origin=origin,allocation=allocation)
}

history_view <- function(db,group) {
  h <- group_history(db,group$id)
  episode <- history_episode(db,group,h$events)
  origin <- episode$origin
  if (identical(origin$kind,"passage") || !is.null(origin$details$stock_id)) {
    # A split can inherit a transfer to an earlier member of this episode.
    edges <- lineage_edges(db,json(list(origin$history_group_id)))
    edges <- edges[edges$event_id==origin$id,]
    labels <- source_group_labels(db,edges$parent_id)
    episode$sources <- lineage_labels(names(labels),unname(labels))
    episode$transfer <- edges$source_event_id[1]
  }
  group$episode <- episode
  h$group <- group
  h
}

history_day <- function(episode,day,zone) {
  if (is.null(episode$start)) return(NULL)
  if (!is.null(episode$end) && day>local_day(episode$end,zone)) return(NULL)
  offset <- as.integer(as.Date(day)-as.Date(local_day(episode$start,zone)))
  if (offset>=0L) tags$strong(class="history-age",paste("Day",offset))
}

history_seed <- function(episode,unit) {
  a <- episode$allocation
  d <- episode$origin$details
  if (identical(a$mode,"ratio")) {
    if (is.null(a$dose)) return(NULL)
    return(tagList(paste0("Split 1:",a$dose),
      if (!is.null(a$live_per_unit)) tagList(" · ",cell_count(a$live_per_unit),
        paste0(" live cells/",unit," (calculated)"))))
  }
  amount <- a$dose %||% d$seed_live_per_unit %||% d$seed_live_per_ml %||% d$seed_live_per_cm2
  if (is.null(amount)) return(NULL)
  if (identical(a$mode,"live_cells_ml") || !is.null(d$seed_live_per_ml)) unit <- "mL"
  if (identical(a$mode,"live_cells_cm2") || !is.null(d$seed_live_per_cm2)) unit <- "cm²"
  tagList(if (is.null(a)) "Seed " else "Seed target ",cell_count(amount),paste0(" live cells/",unit))
}

history_start <- function(group,zone,source) {
  episode <- group[["episode"]]
  if (is.null(episode)) return(NULL)
  at <- episode$end
  day <- if (is.null(at)) as.character(as.Date(Sys.time(),tz=zone)) else local_day(at,zone)
  origin <- episode$origin
  name <- if (source) "source_previous" else "group_previous"
  div(class="history-start",
    history_day(episode,day,zone),
    if (length(episode$sources)) tags$span(class="history-origins",
      if (origin$kind=="thaw") "Frozen from" else "From",
      lapply(names(episode$sources),function(id)
        tags$button(type="button",class="group-link",`data-previous-id`=id,`data-child-id`=group$id,
          `aria-controls`=name,`aria-expanded`=if (identical(id,episode$expanded)) "true" else "false",
          episode$sources[[id]])))
    else tags$span(if (identical(origin$kind,"thaw")) "External vials" else "Registered"),
    tags$span(history_seed(episode,group$quantity_unit)))
}

previous_episode <- function(db,parent,episode,zone) {
  events <- culture_history(db,list(group_id=parent$id),inline=TRUE)$events
  last <- match(episode$transfer,vapply(events,`[[`,"","id"))
  if (is.na(last)) return(NULL)
  # Keep the source's own arrival and the transfer in question, never
  # sibling destinations or work on the remaining vessels after transfer.
  rows <- Filter(function(e) e$id==episode$transfer || switch(e$kind,
    passage=!is.null(history_destination(e,parent$id)),thaw=e$group_id==e$history_group_id,
    split_group=FALSE,TRUE),events[seq_len(last)])
  days <- local_day(vapply(rows,`[[`,"","occurred_at"),zone)
  start <- list(start=parent$started_at %||% parent$started_on)
  entry <- function(e) {
    transfer <- e$id==episode$transfer
    frozen <- transfer && episode$origin$kind=="thaw"
    type <- if (frozen) "freeze" else history_type(e)
    div(class="previous-record",culture_icon(type,inline=TRUE),
      tags$strong(history_kind(type)),
      if (!transfer) tags$span(history_headline(e,parent,zone)))
  }
  tagList(div(class="previous-head",tags$strong(parent$label),short_passage(parent),
      tags$button(type="button",class="group-link",`data-source-id`=parent$id,"Full history")),
    div(class="previous-days",lapply(unique(days),function(day)
      div(class="previous-day",
        div(history_day(start,day,zone),tags$time(datetime=day,date_with_weekday(day))),
        div(lapply(rows[days==day],entry))))))
}

# The summary stays short even for a passage with many destinations.
# Each disclosure uses the full width for its tables and audit metadata.
history_headline <- function(e,group,zone) {
  d <- e$details
  ch <- d$changes
  if (e$kind %in% branch_kinds) {
    if (is_rename_only(d)) return(rename_summary(ch$rename))
    from <- if (length(ch$sources)) paste(vapply(ch$sources,function(x) x$label,""),collapse=" + ") else
      ch$source
    dest <- history_destination(e,group$id)$position
    count <- ch$measurement$counts$live_cells
    renamed <- if (!is.null(ch$rename)) {
      if (e$kind=="passage") paste(" ·",passage_rename_summary(ch))
      else paste(" · Source renamed to",ch$rename$replacement)
    }
    if (!is.null(dest)) {
      n <- d$children[[dest]]$quantity
      allocation <- if (length(ch$allocations)) ch$allocations[[dest]]
      unit <- allocation$unit %||% group$quantity_unit
      return(tagList(paste("From",from,"·",n,unit_name(unit,n!=1L)),
        renamed,
        if (allocation$mode %in% c("live_cells_ml","live_cells_cm2") && !blank(allocation$dose))
          tagList(" · ",cell_count(allocation$dose),if (allocation$mode=="live_cells_ml") " live cells/mL (target)" else " live cells/cm² (target)")
        else if (!blank(allocation$live_per_unit)) tagList(" · ",cell_count(allocation$live_per_unit),
          paste0(" live cells/",unit,if (allocation$mode=="live_cells") " (target)")),
        if (!blank(count)) tagList(" · ",source_live_total(count))))
    }
    to <- paste(vapply(d$children,function(x) paste(x$label,"×",x$quantity),""),collapse=", ")
    if (!is.null(ch$rename) && e$kind=="split_group")
      return(paste(rename_summary(ch$rename),"·",ch$remaining,"remaining · Split off",to))
    if (!is.null(d$operation$freeze)) {
      lot <- d$operation$freeze
      to <- paste(to,paste(lot$vials,ngettext(lot$vials,"vial frozen","vials frozen")),sep=" · ")
    }
    # With a reused label, distinguish the seeded group from the renamed
    # source instead of showing the same name on both ends of an arrow.
    transfer <- if (is.null(ch$rename)) paste(from,"→",to)
      else if (length(ch$sources)>1L) paste("Pooled",from,"· Seeded",to)
      else paste("Seeded",to)
    return(tagList(transfer,renamed,if (e$kind=="split_group" && ch$remaining>0)
      paste(" · ",ch$remaining,"remaining in",from),if (!blank(count)) tagList(" · ",source_live_total(count))))
  }
  switch(e$kind,
    register_group=tagList(paste(e$target_quantity,"×",group$vessel),
      if (identical(e$culture_mode,"suspension")) paste("·",culture_description(e)),
      if (!is.null(d$seed_live_per_cm2)) tagList(" · ",cell_count(d$seed_live_per_cm2)," live cells/cm²"),
      if (!is.null(d$seed_live_per_ml)) tagList(" · ",cell_count(d$seed_live_per_ml)," live cells/mL"),
      if (!is.null(d$seed_live_per_unit)) tagList(" · ",cell_count(d$seed_live_per_unit),paste(" live cells /",group$quantity_unit))),
    observe=if (is.null(e$live_cells_ml)) paste0(e$confluence_pct,"% confluence")
      else tagList(observation_reading(NULL,e$live_cells_ml),
        if (!is.null(e$total_live_cells)) tagList(" · ",cell_count(e$total_live_cells)," total live cells"),
        if (!is.null(e$viability_pct)) paste0(" · ",e$viability_pct,"% viability")),
    feed=paste(c(e$medium %||% "Medium unknown",if (isTRUE(d$operation$washed)) "Washed"),collapse=" · "),
    note=e$note,
    treat=paste(c(d$operation$treatment %||% ch$treatment,if (isTRUE(d$operation$ongoing)) "Started"),collapse=" · "),
    end_treatment=ch$treatment,
    freeze=,thaw={
      headline <- if (e$kind=="freeze") {
        paste(ch$vials_frozen,ngettext(ch$vials_frozen,"vial frozen","vials frozen"),"·",
          stock_display(ch$stock_label,d$stock_id,e$occurred_at,zone))
      } else {
        origin <- if (identical(ch$source_type,"external")) paste(c("External vials",ch$source),collapse=" · ") else
          stock_display(ch$stock_label,d$stock_id)
        paste(origin,"→",ch$destination,"×",ch$occupied_units)
      }
      counts <- vial_count_summary(e$kind,ch)
      if (is.null(counts)) headline else tagList(headline," · ",counts)
    },
    harvest_cells=,harvest_supernatant=paste(c(ch$sample,collection_volume(ch),
      if (e$kind=="harvest_supernatant" && is.null(ch$volume_ml)) "Volume unknown",
      if (e$kind=="harvest_cells") paste(ch$quantity_before,"→",ch$quantity_after,"active vessels")),collapse=" · "),
    end=paste(ch$affected_units,unit_name(group$quantity_unit,ch$affected_units!=1L),"ended ·",ch$quantity_after,"remaining"))
}

history_type <- function(e) {
  if (isTRUE(e$rename_only)) return("rename")
  if (e$kind!="split_group" || is.null(e$details$changes$rename)) return(e$kind)
  if (is_rename_only(e$details)) "rename" else "regroup"
}

history_kind <- function(kind) {
  switch(kind,observe="Observation",feed="Feed",register_group="Group registered",
         split_group="Split",rename="Rename",regroup="Regroup",
         title_for[[kind]])
}

change_label <- function(field) {
  if (field %in% names(edit_labels)) return(edit_labels[[field]])
  tools::toTitleCase(gsub("_"," ",field))
}

change_display <- function(change,side,zone) {
  value <- change[[side]]
  if (change$field=="measurement") value <- measurement_input(value)
  unit <- change[[paste0(side,"_unit")]]
  if (change$field=="vessel_id" && !is.null(unit))
    return(paste0(change[[paste0(side,"_name")]]," (",unit,")"))
  change_value(value,change$field,zone,unit)
}

change_value <- function(value,field,zone,unit=NULL) {
  if (!length(value)) return("(empty)")
  if (field %in% c("washed","ongoing")) return(if (isTRUE(value)) "Yes" else "No")
  if (is.list(value)) {
    # Each destination has a stable ID, even if its position or label changed.
    return(tagList(lapply(seq_along(value),function(i) {
      name <- names(value)[i]
      key <- if (identical(name,"dose")) switch(value$mode %||% "ratio",
        live_cells="live_per_unit",live_cells_ml="live_cells_ml",live_cells_cm2="live_cells_cm2",name) else name
      tagList(if (i>1L) if (is.null(name)) tags$br() else " · ",
        if (!is.null(name)) switch(name,volume_per_vial_ml="volume per vial ",
          volume_per_vessel_ml="volume per vessel ",paste0(gsub("_"," ",name)," ")),
        change_value(value[[i]],key %||% field,zone))
    })))
  }
  if (field %in% c("occurred_at","started_at","culture_start"))
    return(local_time(value,zone,disambiguate=TRUE))
  if (field %in% c("confluence_pct","viability_pct")) return(paste0(value,"%"))
  if (field %in% c("volume_ml","volume_per_vial_ml","volume_per_vessel_ml"))
    return(collection_volume(list(volume_ml=value,display_volume_unit=unit)))
  if (field %in% c(seed_keys,"live_per_unit","concentration","cells_per_vial","live_cells_ml","live_cells_cm2"))
    return(cell_count(value))
  if (field %in% c("vessel_id","cell_line_id","group_id")) return(tags$span(title=value,substr(value,1,8)))
  as.character(value)
}

history_changes <- function(e,zone,id) {
  one <- function(change,void=FALSE) {
    div(class="history-change",
      tags$strong(if (void) "Voided by" else "Edited by",change$editor %||% "Unknown"),
      tags$time(class="change-at",datetime=change$recorded_at,
                paste(" ·",local_time(change$recorded_at,zone,disambiguate=TRUE))),
      lapply(change$fields,function(x) {
        label <- change_label(x$field)
        p(tags$span(class="change-field",label),change_display(x,"previous",zone),
          tags$span(class="change-arrow","→"),change_display(x,"replacement",zone))
      }),
      if (!blank(change$reason)) p(change$reason))
  }
  div(class="history-changes",id=id,hidden=NA,
    tags$h5("Change history"),lapply(e$edits,one),if (!is.null(e$voided)) one(e$voided,TRUE))
}

history_operation <- function(e) {
  if (!is.null(e$details$operation$freeze)) "Freeze & Passage" else history_kind(history_type(e))
}

# A name change inherited from another branch is only a fragment of that record.
history_editable <- function(e) is.null(e$voided) && !isTRUE(e$rename_only)

history_body <- function(e,group,zone) {
  lot <- e$details$operation$freeze
  entry <- paste(c(if (e$channel=="mcp") "MCP" else "Shiny",e$performed_by %||% "Unknown",
                   local_time(e$recorded_at,zone)),collapse=" · ")
  div(class="history-body",
    if (isTRUE(e$rename_only)) p("Source label change only. See the original group for the full record.")
    else if (e$kind %in% branch_kinds) branch_history(e$kind,e$details$changes,zone),
    if (e$kind=="end_treatment") lapply(e$details$starts,function(start)
      p(start$treatment,"· Started",local_time(start$occurred_at,zone,disambiguate=TRUE))),
    if (!is.null(lot)) frozen_destination_summary(lot,e$occurred_at,zone,e$details$stock_id),
    if (identical(e$details$changes$stock_culture_mode,"suspension")) p("Suspension culture at Freeze"),
    if (e$kind %in% lifecycle_kinds) lifecycle_history(e$kind,e$details,group$quantity_unit),
    div(class="history-meta",
      if (e$kind=="observe" && !is.null(e$live_cells_ml)) tagList(
        tags$span(tags$strong("Volume per vessel"),
          if (is.null(e$volume_per_vessel_ml)) "Unknown" else paste(e$volume_per_vessel_ml,"mL")),
        tags$span(tags$strong("Total live cells"),cell_count(e$total_live_cells),
          paste0(" · ",e$target_quantity," ",ngettext(e$target_quantity,"vessel","vessels")))),
      if (!is.null(e$voided) && e$kind=="register_group") tagList(
        tags$span(tags$strong("Cell line"),paste(c(e$cell_line,e$clone),collapse=" / ")),
        tags$span(tags$strong("Culture start"),local_time(e$started_at %||% e$started_on,zone,disambiguate=TRUE)),
        tags$span(tags$strong("Passage"),e$passage %||% "Unknown"),
        if (!is.null(e$location)) tags$span(tags$strong("Location"),e$location),
        if (!is.null(e$medium)) tags$span(tags$strong("Medium"),e$medium),
        if (!is.null(e$initial_treatment)) tags$span(tags$strong("Initial treatment"),e$initial_treatment)),
      if (e$kind!="observe") tags$span(tags$strong("Scope / quantity"),history_scope(e,group)),
      tags$span(tags$strong("Entry"),entry)))
}

history_event <- function(e,group,zone,prefix="history",archive=FALSE,read_only=FALSE) {
  void <- !is.null(e$voided)
  type <- history_type(e)
  if (void) {
    # Keep the viewed group's identity for inherited rows, but use the vessel saved at Void.
    group$vessel <- e$vessel
    group$quantity_unit <- e$quantity_unit
  }
  secondary <- if (e$kind!="note") e$note
  performed <- local_time(e$occurred_at,zone)
  inherited <- !is.null(e$history_group_id) && e$history_group_id!=group$id
  edited <- length(e$edits)>0L
  changes_id <- paste0(prefix,"-changes-",e$id)
  tags$article(class=if (void) "history-item history-voided" else "history-item",
    `data-event-id`=e$id,`data-event-kind`=type,`data-event-group`=e$group_id,
    hidden=if (void && !archive) NA,
    if (!read_only) history_plan_checkbox(e,zone),
    tags$details(class="history-event",
      tags$summary(
        tags$span(class="history-chevron",`aria-hidden`="true"),
        tags$time(class="history-time",datetime=e$occurred_at,
          tags$span(class="sr-only",substr(performed,1,10)),substr(performed,11,16)),
        tags$strong(class="history-kind",culture_icon(type,inline=TRUE),history_operation(e)),
        tags$span(class="history-text",
          tags$span(class=if (e$kind=="note") "history-headline standalone-note" else "history-headline",
            if (archive) tags$span(class="history-origin",paste(e$owner_label,"·",substr(e$group_id,1,8)))
            else if (inherited) tags$span(class="history-origin",paste("Earlier ·",e$history_group_label)),
            history_headline(e,group,zone)),
          if (!blank(secondary)) tags$span(class="history-note",secondary))),
      history_body(e,group,zone),
      if (!read_only && !archive && !inherited && identical(e$group_id,group$id)) saved_plan_slot(e,zone)),
    div(class="history-actions",
      if (void && edited) tags$span("Voided"),
      if (edited || void) tags$button(type="button",class="group-link history-edited",
        `aria-controls`=changes_id,`aria-expanded`="false",title="Change history",if (edited) "Edited" else "Voided"),
      if (!read_only && history_editable(e)) tags$button(type="button",class="group-link",`data-correct-id`=e$id,"Edit")),
    if (edited || void) history_changes(e,zone,changes_id))
}

history_days <- function(events,group,zone,prefix,archive=FALSE,read_only=FALSE) {
  # Use the same lab clock as the row, preserving date-only values unchanged.
  dates <- local_day(vapply(events,`[[`,"","occurred_at"),zone)
  days <- split(events,factor(dates,levels=unique(dates)))
  lapply(names(days),function(day) {
    rows <- days[[day]]
    tags$section(class="history-day",`data-day`=day,
      hidden=if (!archive && all(vapply(rows,function(e) !is.null(e$voided),TRUE))) NA,
      tags$h4(class="history-date",history_day(group[["episode"]],day,zone),
        tags$time(datetime=day,date_with_weekday(day))),
      div(class="history-records",
        lapply(rows,function(e) history_event(e,if (archive) e else group,zone,prefix,archive,read_only))))
  })
}

orphaned_history <- function(rows,zone) {
  if (!length(rows)) return(NULL)
  tags$details(class="panel-box history-archive",
    tags$summary(paste0("Records from voided groups (",length(rows),")")),
    div(class="history-list",history_days(rows,NULL,zone,"archive",archive=TRUE)))
}

passage_link <- function(group) {
  tags$button(type="button",class="group-link history-number",`data-passage-group`=group$id,
    `aria-label`=paste("Edit passage number for",group$label,short_passage(group)),short_passage(group))
}

history_identity <- function(group,parents,source=FALSE,zone=display_zone()) {
  if (length(group[["episode"]]$sources)) parents <- Filter(function(p) p$relation=="split",parents)
  ids <- vapply(parents,`[[`,"","id")
  labels <- lineage_labels(ids,vapply(parents,`[[`,"","label"))
  conditions <- c(if (!is.null(group$culture_mode)) culture_description(group),
    group$medium,group$location,if (!is.null(group$initial_treatment))
    paste("Initial treatment",group$initial_treatment))
  div(class="history-identity",
    if (!source) card_vessel(group),
    div(class="history-group",
      if (source) tags$h3(group$label) else tags$h2(group$label,tabindex="-1"),
      if (source) history_plan_identity(group,source),
      passage_link(group),
      if (!source && group$status=="ended") tags$span(class="card-passage","Ended"),
      if (!source) tags$span(class="group-line",paste(c(group$cell_line,group$clone),collapse=" / ")),
      if (length(parents)) tags$span(class="history-parents","Parent(s):",
        lapply(ids,function(id)
          tags$button(type="button",class="group-link",`data-source-id`=id,labels[[id]])))),
    if (!source) tags$span(class="group-vessels",if (group$status=="active")
      paste(group$quantity,"×",group$vessel) else group$vessel),
    if (!source && length(conditions)) p(paste(conditions,collapse=" · ")),
    history_start(group,zone,source))
}

group_header <- function(r,parents,zone) {
  active <- r$status=="active"
  div(class="detail-head group-header",
    div(class="group-summary",history_identity(r,parents,zone=zone),
      if (active) div(class="group-reading",card_observation(r,zone,detail=TRUE),card_feed(r,zone))),
    if (length(r[["episode"]]$sources)) uiOutput("group_previous",class="previous-episode"),
    if (active) tagList(ongoing_treatments_ui(r,zone),
      div(class="actions culture-actions",
        culture_action("feed","Feed"),culture_action("passage"),culture_action("note"),
        tags$details(class="more-actions",
          tags$summary(class="btn btn-default","More actions"),
          div(class="actions",
              lapply(setdiff(card_menu_actions,c("note","end_treatment")),culture_action))))))
}

history_list <- function(events,group,zone,source=FALSE,order="asc",parents=list(),reuse_target=NULL) {
  oldest <- order=="asc"
  if (!oldest) events <- rev(events)
  prefix <- if (source) "source-history" else "history"
  filter_id <- paste0(prefix,"-filters")
  kinds <- unique(vapply(events,history_type,""))
  kinds <- kinds[order(vapply(kinds,history_kind,""))]
  voided <- vapply(events,function(e) !is.null(e$voided),TRUE)
  jump <- function(target,direction,label) {
    tags$button(type="button",class="history-jump",`data-history-jump`=target,
      `aria-label`=label,hidden=NA,culture_icon(direction))
  }
  reuse <- history_plan_controls(group,source)
  actions <- div(class="history-head",
    if (source) history_identity(group,parents,source=TRUE,zone=zone),
    if (source) reuse,
    if (source) group_views(group),
    tags$button(type="button",class="btn btn-default history-plan-toggle",`aria-pressed`="false",
      culture_icon("plan",inline=TRUE),"Reuse in Plans"),
    export_button(group))
  tools <- div(class="history-tools",
    tags$button(type="button",class="group-link",`data-history-order`=if (oldest) "desc" else "asc",
      title=if (oldest) "Show newest first" else "Show oldest first",
      if (oldest) "↑ Oldest first" else "↓ Newest first"),
    jump("oldest",if (oldest) "up" else "down","Oldest record"),
    jump("latest",if (oldest) "down" else "up","Latest record"),
    div(class="history-filter-controls",
      if (any(voided)) tags$label(tags$input(type="checkbox",class="history-show-voided"),"Show voided"),
      tags$button(type="button",class="history-filter",title="Filter history",`aria-label`="Filter history",
        `aria-controls`=filter_id,`aria-expanded`="false",icon("filter")),
      tags$button(type="button",class="group-link history-clear",hidden=NA,"Clear filters")),
    div(class="history-selection",
      tags$span(class="history-selection-count",role="status","0 selected"),
      tags$button(type="button",class="group-link history-select-matches",hidden=NA),
      tags$button(type="button",class="group-link history-show-selected",hidden=NA,"Show selected")))
  div(class="history-browser",`data-history-key`=paste(prefix,group$id),`data-history-id`=group$id,`data-order`=order,
    `data-reuse-target`=reuse_target,
    if (!source) reuse,
    if (source) tagList(actions,tools) else div(class="history-bar",tools,actions),
    if (source && length(group[["episode"]]$sources)) uiOutput("source_previous",class="previous-episode"),
    history_plan_shortcut(prefix),
    div(class="history-filters",id=filter_id,hidden=NA,
      tags$label("Operation type",tags$select(class="form-control",tags$option(value="","All operations"),
        lapply(kinds,function(kind) tags$option(value=kind,history_kind(kind))))),
      tags$label("Search records",tags$input(type="search",class="form-control",placeholder="Text or note"))),
    div(class="history-list",
      div(class="history-columns",tags$span(paste(group$label,"history")),tags$span("Plan"),tags$span("Record")),
      div(class="history-entries",history_days(events,group,zone,prefix)),
      p(class="empty history-empty",role="status",hidden=if (!all(voided)) NA,"No matching records.")))
}
