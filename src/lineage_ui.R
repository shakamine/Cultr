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
        checkboxInput("lineage_since_thaw","Since last Thaw"),
        checkboxInput("lineage_observe","Observation"),
        checkboxInput("lineage_feed","Medium change",value=TRUE)),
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
lineage_scale <- function(groups,zone,window=NULL) {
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
  bounds <- if (is.null(window)) range(starts,ends) else
    seconds(c(day_bounds(window[1L],zone)[1L],day_bounds(window[2L],zone)[2L]))
  if (diff(bounds)<240) bounds <- bounds+c(-120,120)
  pos <- function(x) pmin(100,pmax(0,100*(x-bounds[1])/diff(bounds)))
  ticks <- as.POSIXct(seq(bounds[1],bounds[2],length.out=5L),origin="1970-01-01",tz=zone)
  month <- month.abb[as.integer(format(ticks,"%m",tz=zone))]
  labels <- if (diff(bounds)<4*86400) format(ticks,"%H:%M",tz=zone) else
    paste(month,format(ticks,if (diff(bounds)>=365*86400) "%Y" else "%d",tz=zone))
  list(starts=pos(starts),ends=pos(ends),earlier=starts<bounds[1L],at=function(x) pos(seconds(x)),
       ticks=labels,dates=format(ticks,"%Y-%m-%d",tz=zone))
}

lineage_event_label <- function(e,stocks,zone,details=FALSE) {
  action <- if (e$kind=="passage") "Freeze & Passage" else lineage_kind(e$kind)
  header <- paste(local_time(e$occurred_at,zone),action,sep=" · ")
  if (e$kind=="observe") {
    scope <- paste0(gsub("_"," ",e$scope),
      if (!is.null(e$sampled_quantity)) paste(" ·",e$sampled_quantity,"sampled"))
    return(tagList(header," · ",observation_reading(e$confluence_pct,e$live_cells_ml),
      if (details && !is.null(e$volume_per_vessel_ml)) tagList(paste0(" · ",e$volume_per_vessel_ml," mL/vessel · "),
        cell_count(e$total_live_cells)," total")," · ",scope))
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

lineage_key <- function(edges,stocks,note=NULL) {
  kinds <- unique(vapply(edges,lineage_connector,""))
  div(class="lineage-key",
    if ("passage" %in% kinds) tags$span(class="passage","Passage"),
    if ("split" %in% kinds) tags$span(class="split","Split"),
    if ("pool" %in% kinds) tags$span(class="pool","Pool"),
    if (stocks) tags$span(class="thaw","Freeze / Thaw"),note)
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
  labels <- lineage_labels(ids,vapply(groups,`[[`,"","label"))
  stocks <- stats::setNames(lapply(data$stocks,function(s)
    stock_display(s$label,s$id,s$frozen_at,zone)),vapply(data$stocks,`[[`,"","id"))
  entries <- split(data$edges,vapply(data$edges,`[[`,"","child_id"))
  # Both layouts order parents before children. Walk backwards from the
  # selection, including every contributing parent of a pooled group.
  path <- stats::setNames(ids==id,ids)
  for (child in rev(ids)) {
    if (path[[child]]) path[vapply(entries[[child]],`[[`,"","parent_id")] <- TRUE
  }
  edges <- lapply(data$edges,function(e) {
    e$ancestor <- path[[e$child_id]]
    e
  })
  stock_thaws <- vapply(Filter(function(e) e$kind=="thaw" && !is.null(e$stock_id),data$events),`[[`,"","id")
  # The frozen stock is a separate branch of a visible Passage, even when
  # no Thaw is shown. A Thaw alone keeps its marker at the freeze time.
  passages <- vapply(Filter(function(e) e$relation=="passage",edges),`[[`,"","event_id")
  marker_groups <- lapply(data$events,lineage_marker_groups)
  by_group <- split(rep(data$events,lengths(marker_groups)),as.character(unlist(marker_groups,use.names=FALSE)))
  entry <- function(g) {
    links <- entries[[g$id]]
    pooled <- length(links) && links[[1]]$pooled
    if (g$entry_kind=="thaw" && !g$entry_event_id %in% stock_thaws) return("External thaw")
    if (pooled && g$entry_kind=="passage") return("Pooled passage")
    lineage_kind(g$entry_kind)
  }
  # Keep all selection and event semantics independent of the renderer.
  groups <- lapply(seq_along(groups),function(i) {
    g <- groups[[i]]
    g$ancestor <- path[[g$id]] && g$id!=id
    g$entry <- entry(g)
    if (labels[[g$id]]!=g$label) g$short_id <- substr(g$id,1,8)
    note <- if (g$entry_kind=="register_group") paste("Start",lineage_start(g,zone)) else
      paste(g$entry,local_time(g$entry_at,zone))
    end <- if (g$truncated) "Transfer" else if (is.null(g$exit_at)) "Active" else "Ended"
    g$hint <- paste(c(labels[[g$id]],note,paste(c(end,if (!is.null(g$exit_at)) local_time(g$exit_at,zone)),collapse=" ")),collapse=" · ")
    g$markers <- lapply(by_group[[g$id]],function(e) {
      e$description <- lineage_event_label(e,stocks,zone)
      e$marker_kind <- if (e$kind=="passage") "freeze" else e$kind
      e$stock_branch <- e$id %in% passages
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
  } else if (current$entry_kind=="thaw" && !is.null(arrival$stock_id)) {
    paste("Frozen stock ·",stocks[[arrival$stock_id]])
  } else if (current$entry_kind=="thaw") {
    paste("External source ·",arrival$external_source %||% "Unknown")
  }
  tagList(
    if (mode=="tree") lineage_tree(groups,edges,id,zone) else lineage_timeline(groups,edges,id,zone),
    lineage_key(edges,length(stocks)>0L,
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
        lineage_event_label(e,stocks,zone,details=TRUE),if (identical(e$id,current$exit_event_id)) " · Ended"))),
      if (!is.null(current$exit_event_id) && !current$exit_event_id %in% vapply(current$markers,`[[`,"","id"))
        record(records[[current$exit_event_id]],p(culture_icon(current$exit_kind,inline=TRUE),
                                                   paste("Ended",local_time(current$exit_at,zone),
                                                        "·",lineage_kind(current$exit_kind))))))
}

# Destinations of a single transfer share a vertical stem. An arm ends
# at each child's actual entry time. Independent thaws keep their stock links.
lineage_joins <- function(ids,edges,scale) {
  row <- stats::setNames(100*(seq_along(ids)-.5)/length(ids),ids)
  transfers <- split(edges,vapply(edges,function(e) paste(e$parent_id,e$event_id),""))
  lapply(transfers,function(links) {
    source <- links[[1L]]
    parent <- row[[source$parent_id]]
    children <- row[vapply(links,`[[`,"","child_id")]
    start <- scale$at(source$source_position)
    kind <- lineage_connector(source)
    fork <- length(links)>1L
    stem <- if (fork) {
      highlighted <- children[vapply(links,function(e) isTRUE(e$ancestor),TRUE)]
      div(class=paste("lineage-stem",kind),
        style=sprintf("top:%.7f%%;height:%.7f%%;left:%.7f%%",parent,max(children)-parent,start),
        if (length(highlighted)) tags$span(style=sprintf("height:%.7f%%",
          100*(max(highlighted)-parent)/(max(children)-parent))))
    }
    tagList(stem,lapply(seq_along(links),function(i) {
      e <- links[[i]]
      top <- if (fork) children[i] else parent
      div(class=paste(c("lineage-link",kind,if (fork) "arm",if (isTRUE(e$ancestor)) "is-ancestor"),collapse=" "),
          `data-parent-id`=e$parent_id,`data-child-id`=e$child_id,`data-stock-id`=e$stock_id,
          style=sprintf("top:%.7f%%;height:%.7f%%;left:%.7f%%;right:%.7f%%",
            top,children[i]-top,start,100-scale$at(e$sort_at)),
          if (kind=="thaw") tags$span())
    }))
  })
}

lineage_track <- function(g,i,scale) {
  tags$span(class="lineage-track",
    tags$span(class=paste("lineage-life",if (is.null(g$exit_at)) "ongoing" else if (g$truncated) "cutoff",
                          if (scale$earlier[i]) "earlier" else if (g$entry_kind=="register_group" && g$start_precision=="unknown") "unknown"),
      style=sprintf("left:%.7f%%;width:%.7f%%",scale$starts[i],max(0,scale$ends[i]-scale$starts[i])),
      if (!scale$earlier[i]) culture_icon(g$entry_kind,inline=TRUE)),
    lapply(g$markers,function(e) {
      pos <- scale$at(e$sort_at)
      tags$span(class=paste(c("lineage-point",e$marker_kind,if (isTRUE(e$stock_branch)) "stock-branch"),collapse=" "),
        `data-lineage-event`=e$marker_kind,`data-stock-id`=e$stock_id,style=sprintf("left:%.7f%%",pos),
        tags$span(class="sr-only",e$description),
        if (e$marker_kind=="freeze") culture_icon("freeze",inline=TRUE),
        if (e$kind=="observe") tags$span(class="lineage-value",`aria-hidden`="true",
          observation_reading(e$confluence_pct,e$live_cells_ml)))
    }))
}

lineage_plot <- function(scale,lanes,joins) {
  tagList(
    div(class="lineage-axis",tags$strong("Group"),
      div(lapply(seq_along(scale$ticks),function(i) tags$span(title=scale$dates[i],
        scale$ticks[i],if (grepl(":",scale$ticks[i])) tags$small(scale$dates[i]))))),
    div(class="lineage-plot",lanes,div(class="lineage-joins",`aria-hidden`="true",joins)))
}

lineage_timeline <- function(groups,edges,id,zone) {
  ids <- vapply(groups,`[[`,"","id")
  scale <- lineage_scale(groups,zone)
  lanes <- lapply(seq_along(groups),function(i) {
    g <- groups[[i]]
    tags$button(type="button",class=paste("lineage-lane",g$entry_kind,if (g$ancestor) "is-ancestor"),
      `data-lineage-group`=g$id,`aria-current`=if (g$id==id) "true" else "false",title=g$hint,
      tags$span(class="lineage-name",
        tags$span(tags$strong(g$label),tags$span(class="lineage-passage",short_passage(g))),
        tags$small(paste(c(g$entry,g$short_id),collapse=" · "))),
      lineage_track(g,i,scale))
  })
  lineage_plot(scale,lanes,lineage_joins(ids,edges,scale))
}

# Keep connected groups together, including both sides of a pool. Order
# families by their latest end, retaining parent-first order within each.
ended_order <- function(groups,edges) {
  if (!length(groups)) return(groups)
  ids <- vapply(groups,`[[`,"","id")
  family <- stats::setNames(ids,ids)
  for (edge in edges) {
    family[family==family[[edge$child_id]]] <- family[[edge$parent_id]]
  }
  recent <- order(vapply(groups,`[[`,"","exit_position"),decreasing=TRUE)
  # Apply the detail view's branch order separately so an unrelated pool
  # cannot force all the other families back into registration order.
  members <- split(groups,family)
  links <- split(edges,family[vapply(edges,`[[`,"","parent_id")])
  do.call(c,lapply(unique(family[recent]),function(key)
    lineage_order(members[[key]],links[[key]])))
}

ended_timeline <- function(data,selected_id,zone) {
  groups <- data$cultures
  ids <- data$order
  scale <- lineage_scale(groups,zone,data$window)
  labels <- lineage_labels(ids,vapply(groups,`[[`,"","label"))
  thaws <- Filter(function(edge) edge$relation=="thaw",data$edges)
  sources <- split(thaws,vapply(thaws,`[[`,"","parent_id"))
  lanes <- lapply(seq_along(groups),function(i) {
    g <- groups[[i]]
    exit <- data$outcomes[[g$id]]
    day <- local_day(g$exit_at,zone)
    operation <- ended_operation(exit)
    # Multiple draws from one stock share one Freeze marker. A combined
    # passage can also have a stock that has not yet been thawed.
    marker <- function(id,label,at,position) {
      list(kind="freeze",marker_kind="freeze",stock_id=id,sort_at=position,
           description=paste(local_time(at,zone),"· Freeze ·",stock_display(label,id,at,zone)))
    }
    marks <- list()
    for (e in sources[[g$id]])
      marks[[e$stock_id]] <- marker(e$stock_id,e$stock_label,e$source_at,e$source_position)
    if (!is.null(exit$stock_id))
      marks[[exit$stock_id]] <- marker(exit$stock_id,exit$stock_label,g$exit_at,g$exit_position)
    g$markers <- marks[order(vapply(marks,`[[`,"","sort_at"))]
    div(class=paste("lineage-lane",g$entry_kind,if (identical(g$id,selected_id)) "chosen"),
      `data-ended-id`=g$id,
      tags$button(type="button",class="lineage-name",`data-culture-id`=g$id,
        title=paste("History ·",labels[[g$id]],"·",g$cell_line,"·",operation,local_time(g$exit_at,zone)),
        tags$span(tags$strong(labels[[g$id]]),tags$span(class="lineage-passage",short_passage(g))),
        tags$small(paste(c(g$cell_line,g$clone),collapse=" / ")),
        tags$time(datetime=day,date_with_weekday(day))),
      lineage_track(g,i,scale),
      div(class="ended-exit",
        div(tags$strong(culture_icon(g$exit_kind,inline=TRUE),operation),
            div(class="ended-outcome",ended_destination(exit,zone))),
        lineage_button(g)))
  })
  div(class="ended-timeline",role="region",`aria-label`="Ended cultures by lineage",
      lineage_plot(scale,lanes,lineage_joins(ids,data$edges,scale)),
      lineage_key(data$edges,length(thaws)>0L || any(vapply(data$outcomes,function(e) !is.null(e$stock_id),TRUE)),
        if (any(scale$earlier)) tags$small("← Started earlier")))
}
