source("src/lineage_tree.R",local=TRUE)

lineage_button <- function(group) {
  tags$button(type="button",class="btn btn-default lineage-open",`data-lineage-id`=group$id,
              title=paste("View lineage for",group$label),culture_icon("lineage",inline=TRUE),"Lineage")
}

lineage_page <- function() {
  tags$section(`aria-label`="Lineage",
      div(class="lineage-controls",
        radioButtons("lineage_mode","View",c(Timeline="timeline","Family tree"="tree"),inline=TRUE),
        radioButtons("lineage_scope","Scope",c(Ancestors="ancestors",Family="family"),inline=TRUE),
        checkboxInput("lineage_observe","Observation"),
        checkboxInput("lineage_feed","Medium change")),
      uiOutput("lineage_view"))
}

lineage_kind <- function(kind) switch(kind,
  register_group="Registered",split_group="Split",passage="Passage",
  treat="Treatment",freeze="Freeze",thaw="Thaw",harvest_cells="Harvest cells",
  end="End",observe="Observation",feed="Medium change",kind)

lineage_start <- function(g,zone) {
  switch(g$start_precision,date=g$started_on,second=local_time(g$started_at,zone),"Unknown")
}

# Group tracks begin at the transfer, even when a split inherits an older
# episode start. A date-only start uses the day's boundary for layout only.
lineage_scale <- function(groups,zone) {
  seconds <- function(x) as.numeric(as.POSIXct(x,format="%Y-%m-%dT%H:%M:%SZ",tz="UTC"))
  now <- as.numeric(Sys.time())
  starts <- vapply(groups,function(g) {
    if (g$entry_kind!="register_group") return(seconds(g$entry_position))
    switch(g$start_precision,
      date=as.numeric(as.POSIXct(g$started_on,format="%Y-%m-%d",tz=zone)),
      second=seconds(utc_minute(g$started_at)),
      seconds(g$first_record_at %||% g$entry_at))
  },0)
  ends <- vapply(groups,function(g) if (is.null(g$exit_at)) now else seconds(g$exit_position),0)
  bounds <- range(starts,ends)
  if (diff(bounds)<240) bounds <- bounds+c(-120,120)
  pos <- function(x) 100*(x-bounds[1])/diff(bounds)
  ticks <- as.POSIXct(seq(bounds[1],bounds[2],length.out=5L),origin="1970-01-01",tz=zone)
  fmt <- if (diff(bounds)>=365*86400) "%b %Y" else if (diff(bounds)>=4*86400) "%b %d" else "%H:%M"
  list(starts=pos(starts),ends=pos(ends),at=function(x) pos(seconds(x)),
       ticks=format(ticks,fmt,tz=zone),dates=format(ticks,"%Y-%m-%d",tz=zone))
}

lineage_event_label <- function(e,stocks,zone,formatted=FALSE) {
  action <- if (e$kind=="passage") "Freeze & Passage" else lineage_kind(e$kind)
  header <- paste(local_time(e$occurred_at,zone),action,sep=" · ")
  if (e$kind=="observe") {
    scope <- paste0(gsub("_"," ",e$scope),
      if (!is.null(e$sampled_quantity)) paste(" ·",e$sampled_quantity,"sampled"))
    if (formatted) return(tagList(header," · ",observation_reading(e$confluence_pct,e$live_cells_ml),
      if (!is.null(e$volume_per_vessel_ml)) tagList(paste0(" · ",e$volume_per_vessel_ml," mL/vessel · "),
        cell_count(e$total_live_cells)," total")," · ",scope))
    reading <- if (is.null(e$live_cells_ml)) paste0(e$confluence_pct,"%") else paste(e$live_cells_ml,"live cells/mL")
    return(paste(header,reading,scope,sep=" · "))
  }
  value <- switch(e$kind,
    feed=e$medium %||% "Medium unknown",
    freeze=,passage=stocks[[e$stock_id]])
  paste(c(header,value),collapse=" · ")
}

# Put descendants next to their source and draw later branches above earlier
# ones. For a pool, retain the database order so every source precedes it.
lineage_order <- function(groups,edges) {
  parents <- vapply(edges,`[[`,"","parent_id")
  children <- vapply(edges,`[[`,"","child_id")
  if (!anyDuplicated(parents) || anyDuplicated(children)) return(groups)
  ids <- vapply(groups,`[[`,"","id")
  rank <- order(vapply(edges,`[[`,"","source_position"),children %in% parents,decreasing=TRUE)
  branches <- split(match(children[rank],ids),parents[rank])
  pending <- which(!ids %in% children)
  sequence <- integer(length(ids))
  for (i in seq_along(ids)) {
    index <- pending[[1L]]
    sequence[i] <- index
    pending <- c(branches[[ids[[index]]]],pending[-1L])
  }
  groups[sequence]
}

lineage_marker_groups <- function(e) {
  if (e$kind %in% c("observe","feed","freeze")) e$group_id else unlist(e$freeze_sources,use.names=FALSE)
}

# A stock keeps all contributors to a pooled suspension. Only the transfer
# into a passage destination uses the Pool connector.
lineage_connector <- function(e) {
  if (e$relation=="passage" && e$pooled) "pool" else e$relation
}

# Restrict edits to records shown in the focused group's detail area. The
# arrival and final transfer can belong to a different group.
lineage_detail_records <- function(data,id) {
  group <- data$groups[[match(id,vapply(data$groups,`[[`,"","id"))]]
  transfers <- c(group$entry_event_id,group$exit_event_id)
  events <- Filter(function(e) e$id %in% transfers || id %in% lineage_marker_groups(e),data$events)
  stats::setNames(events,vapply(events,`[[`,"","id"))
}

lineage_view <- function(data,id,zone,mode="timeline") {
  groups <- lineage_order(data$groups,data$edges)
  ids <- vapply(groups,`[[`,"","id")
  labels <- stats::setNames(vapply(groups,`[[`,"","label"),ids)
  repeated <- duplicated(labels) | duplicated(labels,fromLast=TRUE)
  labels[repeated] <- paste(labels[repeated],substr(ids[repeated],1,8),sep=" · ")
  stocks <- stats::setNames(lapply(data$stocks,function(s)
    stock_display(s$label,s$id,s$frozen_at,zone)),vapply(data$stocks,`[[`,"","id"))
  entries <- split(data$edges,vapply(data$edges,`[[`,"","child_id"))
  marker_groups <- lapply(data$events,lineage_marker_groups)
  by_group <- split(rep(data$events,lengths(marker_groups)),as.character(unlist(marker_groups,use.names=FALSE)))
  entry <- function(g) {
    links <- entries[[g$id]]
    pooled <- length(links) && links[[1]]$pooled
    if (g$entry_kind=="thaw" && !length(links)) return("External thaw")
    if (pooled && g$entry_kind=="passage") return("Pooled passage")
    lineage_kind(g$entry_kind)
  }
  # Keep all selection and event semantics independent of the renderer.
  groups <- lapply(seq_along(groups),function(i) {
    g <- groups[[i]]
    g$entry <- entry(g)
    if (repeated[i]) g$short_id <- substr(g$id,1,8)
    note <- if (g$entry_kind=="register_group") paste("Start",lineage_start(g,zone)) else
      paste(g$entry,local_time(g$entry_at,zone))
    end <- if (g$truncated) "Transfer" else if (is.null(g$exit_at)) "Active" else "Ended"
    g$hint <- paste(c(labels[[g$id]],note,paste(c(end,if (!is.null(g$exit_at)) local_time(g$exit_at,zone)),collapse=" ")),collapse=" · ")
    g$markers <- lapply(by_group[[g$id]],function(e) {
      e$description <- lineage_event_label(e,stocks,zone)
      e$marker_kind <- if (e$kind=="passage") "freeze" else e$kind
      e
    })
    g
  })
  current <- groups[[match(id,ids)]]
  records <- lineage_detail_records(data,id)
  record <- function(event,...) {
    div(class="lineage-record",`data-lineage-kind`=event$kind,div(...),edit_record_button(event,id))
  }
  parents <- entries[[id]]
  arrival <- records[[current$entry_event_id]]
  info <- paste(c(current$cell_line,current$clone,current$vessel,substr(id,1,8)),collapse=" · ")
  origin <- if (length(parents)) {
    edge <- parents[[1]]
    from <- unname(labels[vapply(parents,`[[`,"","parent_id")])
    paste(c(if (edge$pooled) "Pooled from" else "From",paste(from,collapse=" + "),
      if (!is.null(edge$stock_id)) paste("via",stocks[[edge$stock_id]]),
      if (edge$source_at!=edge$occurred_at) paste("· Frozen",local_time(edge$source_at,zone))),collapse=" ")
  } else if (current$entry_kind=="thaw") {
    paste("External source ·",arrival$external_source %||% "Unknown")
  }
  kinds <- unique(vapply(data$edges,lineage_connector,""))
  tagList(
    if (mode=="tree") lineage_tree(groups,data$edges,id,zone) else lineage_timeline(groups,data$edges,id,zone),
    div(class="lineage-key",
      if ("passage" %in% kinds) tags$span(class="passage","Passage"),
      if ("split" %in% kinds) tags$span(class="split","Split"),
      if ("pool" %in% kinds) tags$span(class="pool","Pool"),
      if (length(stocks)) tags$span(class="thaw","Freeze / Thaw"),
      if (mode=="timeline" && any(vapply(groups,function(g) g$truncated,TRUE))) tags$small("Ancestor tracks stop at transfer.")),
    div(class="lineage-summary",`aria-live`="polite",`data-selected-id`=id,
      div(class="lineage-heading",tags$h2(current$label),tags$span(class="lineage-status",
        if (current$status=="active") "Active" else "Ended"),tags$span(class="lineage-info",info),
        tags$span(class="lineage-number",passage_link(current))),
      record(arrival,
        p(culture_icon(current$entry_kind,inline=TRUE),paste(c(current$entry,local_time(current$entry_at,zone),
                  paste(current$entry_quantity,unit_name(current$quantity_unit,current$entry_quantity!=1L),"at entry"),
                  if (!identical(current$started_at %||% current$started_on,current$entry_at))
                    paste("Episode start",lineage_start(current,zone))),collapse=" · ")),
        if (!is.null(origin)) p(origin),
        if (arrival$kind=="passage" && !is.null(arrival$stock_id))
          p(paste("Frozen stock ·",stocks[[arrival$stock_id]]))),
      lapply(current$markers,function(e) record(e,p(class=paste("lineage-event",e$marker_kind),
        lineage_event_label(e,stocks,zone,formatted=TRUE),if (identical(e$id,current$exit_event_id)) " · Ended"))),
      if (!is.null(current$exit_event_id) && !current$exit_event_id %in% vapply(current$markers,`[[`,"","id"))
        record(records[[current$exit_event_id]],p(culture_icon(current$exit_kind,inline=TRUE),
                                                   paste("Ended",local_time(current$exit_at,zone),
                                                        "·",lineage_kind(current$exit_kind))))))
}

lineage_timeline <- function(groups,edges,id,zone) {
  ids <- vapply(groups,`[[`,"","id")
  scale <- lineage_scale(groups,zone)
  # The interval between a freeze and its thaw is outside either group’s active time.
  joins <- lapply(edges,function(e) {
    parent <- match(e$parent_id,ids)
    child <- match(e$child_id,ids)
    start <- scale$at(e$source_position)
    end <- scale$at(e$sort_at)
    div(class=paste("lineage-link",lineage_connector(e)),
        `data-parent-id`=e$parent_id,`data-child-id`=e$child_id,`data-stock-id`=e$stock_id,
        style=sprintf("top:%.7f%%;height:%.7f%%;left:%.7f%%;right:%.7f%%",
          100*(parent-.5)/length(ids),100*(child-parent)/length(ids),start,100-end),
        if (e$relation=="thaw") tags$span())
  })
  lanes <- lapply(seq_along(groups),function(i) {
    g <- groups[[i]]
    active <- is.null(g$exit_at)
    tags$button(type="button",class=paste("lineage-lane",g$entry_kind),
      `data-lineage-group`=g$id,`aria-current`=if (g$id==id) "true" else "false",title=g$hint,
      tags$span(class="lineage-name",
        tags$span(tags$strong(g$label),tags$span(class="lineage-passage",paste0("P",g$passage %||% "?"))),
        tags$small(paste(c(g$entry,g$short_id),collapse=" · "))),
      tags$span(class="lineage-track",
        tags$span(class=paste("lineage-life",if (active) "ongoing" else if (g$truncated) "cutoff",
                              if (g$entry_kind=="register_group" && g$start_precision=="unknown") "unknown"),
          style=sprintf("left:%.7f%%;width:%.7f%%",scale$starts[i],max(0,scale$ends[i]-scale$starts[i])),
          culture_icon(g$entry_kind,inline=TRUE)),
        lapply(g$markers,function(e) {
          label <- e$description
          pos <- scale$at(e$sort_at)
          tags$span(class=paste("lineage-point",e$marker_kind),
            `data-lineage-event`=e$marker_kind,`data-stock-id`=e$stock_id,style=sprintf("left:%.7f%%",pos),title=label,
            tags$span(class="sr-only",label),
            if (e$kind=="observe") tags$span(class="lineage-value",`aria-hidden`="true",
              observation_reading(e$confluence_pct,e$live_cells_ml)))
        })))
  })
  tagList(
    div(class="lineage-axis",tags$strong("Group"),
      div(lapply(seq_along(scale$ticks),function(i) tags$span(title=scale$dates[i],
        scale$ticks[i],if (grepl(":",scale$ticks[i])) tags$small(scale$dates[i]))))),
    div(class="lineage-plot",lanes,div(class="lineage-joins",`aria-hidden`="true",joins)))
}
