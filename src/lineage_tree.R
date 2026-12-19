# A group may have several parents. Assign levels in parent-first order using
# the longest incoming path, independently of passage numbers and timestamps.
lineage_tree_layout <- function(groups,edges) {
  ids <- vapply(groups,`[[`,"","id")
  from <- match(vapply(edges,`[[`,"","parent_id"),ids)
  to <- match(vapply(edges,`[[`,"","child_id"),ids)
  parents <- split(from,to)
  level <- integer(length(ids))
  for (i in seq_along(ids)) {
    p <- parents[[as.character(i)]]
    level[i] <- if (length(p)) max(level[p])+1L else 1L
  }

  # Reserve space for a connector passing through an intermediate level.
  # Only the real endpoints will be drawn as selectable nodes.
  paths <- lapply(seq_along(edges),function(i) {
    n <- level[to[i]]-level[from[i]]-1L
    via <- length(level)+seq_len(n)
    if (n>0L) level[via] <<- level[from[i]]+seq_len(n)
    c(from[i],via,to[i])
  })
  layers <- split(seq_along(level),level)
  x <- numeric(length(level))
  for (row in layers) x[row] <- seq_along(row)-(length(row)+1)/2
  if (length(paths)) {
    upper <- unlist(lapply(paths,head,-1L))
    lower <- unlist(lapply(paths,tail,-1L))
    above <- split(upper,lower)
    below <- split(lower,upper)
    # Center groups on their relatives. Isotonic regression keeps neighbors
    # at least one column apart while minimizing horizontal displacement.
    align <- function(row,links) {
      targets <- vapply(row,function(i) {
        near <- links[[as.character(i)]]
        if (length(near)) mean(range(x[near])) else x[i]
      },0)
      order <- order(targets,x[row])
      offset <- seq_along(row)
      x[row[order]] <<- stats::isoreg(targets[order]-offset)$yf+offset
    }
    for (row in layers[-1]) align(row,above)
    for (row in rev(head(layers,-1))) align(row,below)
  }
  list(level=level,x=x-min(x)+.5,width=diff(range(x))+1,paths=paths)
}

# Give each stock a position along the bottom of its source card, leaving
# the center free for passage and split links. Offsets are in tree columns.
tree_markers <- function(g) {
  by_kind <- split(g$markers,vapply(g$markers,`[[`,"","marker_kind"))
  stocks <- by_kind$freeze
  n <- length(stocks)
  x <- .6*(seq_len(n)/(n+1)-.5)
  offsets <- stats::setNames(x+ifelse(x<0,-.1,.1),vapply(stocks,`[[`,"","stock_id"))
  list(stocks=stocks,offsets=offsets,extra=by_kind[intersect(c("observe","feed"),names(by_kind))])
}

tree_event_marks <- function(marks) {
  freezes <- lapply(marks$stocks,function(e) {
    tags$span(class=if (isTRUE(e$stock_branch)) "tree-stock stock-branch" else "tree-stock",
      `data-lineage-event`="freeze",`data-stock-id`=e$stock_id,
      style=sprintf("--stock-offset:calc(var(--tree-step) * %.6f)",marks$offsets[[e$stock_id]]),
      title=e$description,culture_icon("freeze",inline=TRUE),tags$span(class="sr-only",e$description))
  })
  if (!length(marks$extra)) return(freezes)
  tagList(freezes,tags$span(class="tree-marks",lapply(names(marks$extra),function(kind) {
    rows <- marks$extra[[kind]]
    value <- if (kind=="observe" && length(rows)==1L) observation_reading(rows[[1]]$confluence_pct,rows[[1]]$live_cells_ml) else
      paste0("×",length(rows))
    tags$span(class=paste("tree-mark",kind),`data-lineage-event`=kind,
              culture_icon(kind,inline=TRUE),
              lapply(rows,function(e) tags$span(class="sr-only",e$description)),
              tags$span(`aria-hidden`="true",value))
  })))
}

lineage_tree <- function(groups,edges,id,zone) {
  layout <- lineage_tree_layout(groups,edges)
  level <- layout$level
  # Roots keep their operation inside the card. Other operations sit on
  # the vertical segment where all incoming paths meet above the child.
  heights <- rep(60L,max(level))
  heights[1] <- 80L
  markers <- lapply(groups,tree_markers)
  has_marks <- vapply(markers,function(m) length(m$extra)>0L,TRUE)
  rows <- unique(level[seq_along(groups)][has_marks])
  heights[rows] <- heights[rows]+22L
  bend <- 38L
  stem <- 36L
  gap <- bend+stem
  top <- cumsum(heights+gap)-heights-gap+20L
  bottom <- top+heights
  height <- max(bottom)+20L
  x <- layout$x*100
  connections <- lapply(seq_along(edges),function(i) {
    e <- edges[[i]]
    path <- layout$paths[[i]]
    a <- head(path,-1L)
    b <- tail(path,-1L)
    y <- bottom[level[a]]
    middle <- y+bend/2
    start <- x[a]
    source <- markers[[a[1]]]
    if (e$relation=="thaw") start[1] <- start[1]+100*source$offsets[[e$stock_id]]
    move <- sprintf("M %.4f %d",start[1],y[1])
    if (length(source$stocks)) move <- paste(move,"V",y[1]+10L)
    # Continue straight through reserved slots on intermediate levels.
    end <- ifelse(b>length(groups),bottom[level[b]],top[level[b]])
    commands <- sprintf("C %.4f %d %.4f %d %.4f %d V %d",start,middle,x[b],middle,x[b],y+bend,end)
    kind <- lineage_connector(e)
    tags$path(class=if (e$ancestor) paste(kind,"is-ancestor") else kind,
      `data-parent-id`=e$parent_id,`data-child-id`=e$child_id,`data-stock-id`=e$stock_id,
      d=paste(move,paste(commands,collapse=" ")))
  })
  nodes <- lapply(seq_along(groups),function(i) {
    g <- groups[[i]]
    date <- if (g$entry_kind=="register_group") lineage_start(g,zone) else local_time(g$entry_at,zone)
    tags$button(type="button",class=if (g$ancestor) "tree-group is-ancestor" else "tree-group",
      `data-lineage-group`=g$id,
      `aria-current`=if (g$id==id) "true" else "false",title=g$hint,
      style=sprintf("left:%.6f%%;top:%dpx;height:%dpx",x[i]/layout$width,top[level[i]],heights[level[i]]),
      tags$span(class="tree-heading",tags$strong(g$label),
        tags$span(class="tree-passage",short_passage(g))),
      tags$span(class=if (level[i]==1L) "tree-operation" else "tree-operation tree-link-label",
        culture_icon(g$entry_kind,inline=TRUE),g$entry),
      tags$span(class="tree-meta",if (date=="Unknown") "Start unknown" else substr(date,1,10),
        if (!is.null(g$short_id)) tags$span(g$short_id)),
      tree_event_marks(markers[[i]]))
  })
  div(class="tree-viewport",role="region",`aria-label`="Family tree",
    div(class="lineage-tree",
      style=sprintf("--tree-stem:%dpx;width:calc(var(--tree-step) * %.6f);height:%dpx",stem,layout$width,height),
      tags$svg(viewBox=sprintf("0 0 %.4f %d",layout$width*100,height),preserveAspectRatio="none",
               `aria-hidden`="true",connections),
      nodes))
}
