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

tree_event_marks <- function(events) {
  if (!length(events)) return(NULL)
  kinds <- vapply(events,`[[`,"","marker_kind")
  tags$span(class="tree-marks",lapply(c("observe","feed","freeze"),function(kind) {
    rows <- events[kinds==kind]
    if (!length(rows)) return(NULL)
    description <- paste(vapply(rows,`[[`,"","description"),collapse="\n")
    value <- if (kind=="observe" && length(rows)==1L) paste0(rows[[1]]$confluence_pct,"%") else
      paste0("×",length(rows))
    tags$span(class=paste("tree-mark",kind),`data-lineage-event`=kind,title=description,
              tags$span(class="sr-only",lineage_kind(kind)),value)
  }))
}

lineage_tree <- function(groups,edges,id,zone) {
  layout <- lineage_tree_layout(groups,edges)
  level <- layout$level
  # Let rows with enabled events grow without changing any branch positions.
  heights <- rep(80L,max(level))
  has_marks <- vapply(groups,function(g) length(g$markers)>0L,TRUE)
  heights[level[seq_along(groups)][has_marks]] <- 102L
  gap <- 38L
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
    middle <- y+gap/2
    commands <- sprintf("C %.4f %d %.4f %d %.4f %d",x[a],middle,x[b],middle,x[b],top[level[b]])
    if (length(b)>1L) {
      via <- seq_len(length(b)-1L)
      commands[via] <- paste(commands[via],"V",bottom[level[b[via]]])
    }
    tags$path(class=if (e$pooled) "pool" else e$relation,
      `data-parent-id`=e$parent_id,`data-child-id`=e$child_id,
      d=paste(sprintf("M %.4f %d",x[a[1]],y[1]),paste(commands,collapse=" ")))
  })
  nodes <- lapply(seq_along(groups),function(i) {
    g <- groups[[i]]
    date <- if (g$entry_kind=="register_group") lineage_start(g,zone) else local_time(g$entry_at,zone)
    tags$button(type="button",class="tree-group",`data-lineage-group`=g$id,
      `aria-current`=if (g$id==id) "true" else "false",title=g$hint,
      style=sprintf("left:%.6f%%;top:%dpx;height:%dpx",x[i]/layout$width,top[level[i]],heights[level[i]]),
      tags$span(class="tree-heading",tags$strong(g$label),
        tags$span(class="tree-passage",paste0("P",g$passage %||% "?"))),
      tags$span(class="tree-operation",culture_icon(g$entry_kind,inline=TRUE),g$entry),
      tags$span(class="tree-meta",if (date=="Unknown") "Start unknown" else substr(date,1,10),
        if (!is.null(g$short_id)) tags$span(g$short_id)),
      tree_event_marks(g$markers))
  })
  div(class="tree-viewport",role="region",`aria-label`="Family tree",
    div(class="lineage-tree",style=sprintf("width:calc(var(--tree-step) * %.6f);height:%dpx",layout$width,height),
      tags$svg(viewBox=sprintf("0 0 %.4f %d",layout$width*100,height),preserveAspectRatio="none",
               `aria-hidden`="true",connections),
      nodes))
}
