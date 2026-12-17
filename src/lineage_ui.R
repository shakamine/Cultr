source("src/lineage_tree.R",local=TRUE)

lineage_button <- function(group) {
  tags$button(type="button",class="btn btn-default lineage-open",`data-lineage-id`=group$id,
              title=paste("View lineage for",group$label),culture_icon("lineage",inline=TRUE),"Lineage")
}

lineage_page <- function() {
  tagList(
    div(class="toolbar",
      tags$h1("Lineage",textOutput("lineage_title",inline=TRUE)),
      div(class="actions",
        actionButton("lineage_close","Cultures"),
        actionButton("lineage_back","← Back",disabled="disabled"),
        actionButton("lineage_compare",tagList(culture_icon("compare",inline=TRUE),"Compare")),
        actionButton("lineage_history","History",class="btn-primary"))),
    tags$section(class="panel-box",`aria-label`="Lineage",
      div(class="lineage-controls",
        radioButtons("lineage_mode","View",c(Timeline="timeline","Family tree"="tree"),inline=TRUE),
        radioButtons("lineage_scope","Scope",c(Ancestors="ancestors",Family="family"),inline=TRUE),
        checkboxInput("lineage_observe","Observation"),
        checkboxInput("lineage_feed","Medium change")),
      uiOutput("lineage_view")))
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

lineage_event_label <- function(e,stocks,zone) {
  value <- switch(e$kind,
    observe=paste0(e$confluence_pct,"% · ",gsub("_"," ",e$scope),
                   if (!is.null(e$sampled_quantity)) paste(" ·",e$sampled_quantity,"sampled")),
    feed=e$medium %||% "Medium unknown",
    freeze=,passage=stocks[[e$stock_id]])
  action <- if (e$kind=="passage") "Freeze & Passage" else lineage_kind(e$kind)
  paste(c(local_time(e$occurred_at,zone),action,value),collapse=" · ")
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
        e$description,if (identical(e$id,current$exit_event_id)) " · Ended"))),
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
          tags$span(class=paste("lineage-point",e$marker_kind,if (pos>75) "near-end"),
            `data-lineage-event`=e$marker_kind,`data-stock-id`=e$stock_id,style=sprintf("left:%.7f%%",pos),title=label,
            tags$span(class="sr-only",label),
            if (e$kind=="observe") tags$span(class="lineage-value",`aria-hidden`="true",paste0(e$confluence_pct,"%")))
        })))
  })
  tagList(
    div(class="lineage-axis",tags$strong("Group"),
      div(lapply(seq_along(scale$ticks),function(i) tags$span(title=scale$dates[i],
        scale$ticks[i],if (grepl(":",scale$ticks[i])) tags$small(scale$dates[i]))))),
    div(class="lineage-plot",lanes,div(class="lineage-joins",`aria-hidden`="true",joins)))
}

# The inventory is paged and filtered. A timeline selection can refer to a
# different page, a closed group with a reused label, or a source dialog.
mount_group_views <- function(input,output,session,db,zone,version,visible,selected_id,
                          history_order,source_cursor,open_history) {
  view <- reactiveVal("inventory")
  active <- reactive(view()=="lineage")
  focus <- reactiveVal(NULL)
  trail <- reactiveVal(character())
  origin <- reactiveVal(NULL)
  output$group_view <- renderText(view())
  outputOptions(output,"group_view",suspendWhenHidden=FALSE)
  in_list <- function(id) any(vapply(visible(),function(row) identical(row$id,id),TRUE))
  navigate <- function(to) {
    session$sendCustomMessage("cultr-lineage-nav",list(to=to,id=focus(),back=length(trail())>0))
  }
  mount_reference(input,output,db,version,view,navigate)
  go_inventory <- function(removed=FALSE) {
    if (removed) {
      if (identical(selected_id(),focus())) selected_id(NULL)
    } else if (in_list(focus())) selected_id(focus())
    view("inventory")
    focus(NULL)
    origin(NULL)
    trail(character())
    navigate("inventory")
  }
  # A destination may disappear in this tab's edit or between two refreshes.
  # Use the actual read result, since an existing group can be off the page.
  read_focus <- function(expr) {
    tryCatch(expr,cultr_error=function(e) {
      if (!identical(e$code,"NOT_FOUND") || !identical(e$field,"group_id")) stop(e)
      go_inventory(removed=TRUE)
      info("This group was removed. Returned to Cultures.")
      req(FALSE)
    })
  }
  open_view <- function(pick,to) {
    req(is.list(pick),scalar_text(pick$id))
    if (isTRUE(pick$source)) {
      req(identical(source_cursor()$id,pick$id))
      origin(source_cursor())
      removeModal()
    } else {
      req(in_list(pick$id))
      selected_id(pick$id)
      origin(NULL)
    }
    if (!identical(pick$id,focus())) {
      trail(character())
      updateRadioButtons(session,"lineage_mode",selected="timeline")
      updateRadioButtons(session,"lineage_scope",selected="ancestors")
      updateCheckboxInput(session,"lineage_observe",value=FALSE)
      updateCheckboxInput(session,"lineage_feed",value=FALSE)
    }
    focus(pick$id)
    view(to)
    navigate(to)
  }
  observeEvent(input$open_lineage,open_view(input$open_lineage,"lineage"))
  observeEvent(input$open_compare,open_view(input$open_compare,"compare"))
  observeEvent(input$lineage_compare,{req(active()); view("compare"); navigate("compare")})
  observeEvent(input$compare_lineage,{req(view()=="compare"); view("lineage"); navigate("lineage")})
  compare_context <- mount_compare(input,session,db,zone,version,view,focus,read_focus,
    reuse=function(id,target) {
      open_history(list(id=id,order="asc",reuse_target=target),"Reuse in Plans")
    })
  data <- reactive({
    req(active(),focus(),input$lineage_scope %in% c("ancestors","family"))
    version()
    read_focus(lineage_data(db,focus(),input$lineage_scope,isTRUE(input$lineage_observe),isTRUE(input$lineage_feed)))
  })
  ids <- reactive(vapply(data()$groups,`[[`,"","id"))
  output$lineage_title <- renderText({
    req(active())
    paste(" ·",data()$groups[[match(focus(),ids())]]$label)
  })
  output$lineage_view <- renderUI({
    req(active())
    lineage_view(data(),focus(),zone,input$lineage_mode %||% "timeline")
  })
  observeEvent(input$lineage_pick,{
    id <- input$lineage_pick
    req(active(),scalar_text(id),id %in% ids(),id!=focus())
    trail(tail(c(trail(),focus()),100L))
    focus(id)
    navigate("row")
  })
  observeEvent(input$lineage_back,{
    req(active(),length(trail())>0)
    focus(tail(trail(),1L))
    trail(head(trail(),-1L))
    navigate("row")
  })
  go_history <- function() {
    id <- focus()
    read_focus(require_group(db,id))
    view("inventory")
    if (identical(origin()$id,id)) {
      open_history(origin(),"Group history")
    } else if (in_list(id)) {
      selected_id(id)
      navigate("history")
    } else {
      open_history(list(id=id,order=history_order(),previous=NULL),"Group history")
    }
  }
  observeEvent(input$lineage_history,{req(active()); go_history()})
  observeEvent(input$compare_history,{req(view()=="compare"); go_history()})
  observeEvent(input$lineage_close,{req(active()); go_inventory()})
  observeEvent(input$compare_close,{req(view()=="compare"); go_inventory()})
  list(compare=compare_context,lineage=function(id) {
    req(active(),identical(id,focus()))
    list(id=id,events=lineage_detail_records(data(),id))
  })
}
