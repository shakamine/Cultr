# Link a schedule item only to a compatible, unclaimed event. Group history
# can include inherited events, so use the actual participants for matching.
plan_matching_events <- function(db,item,event_id=NULL) {
  if (item$status!="pending" || item$kind=="task" || !is.null(item$planned_id)) return(list())
  records(query(db,paste0("SELECT e.id,e.group_id,g.label,e.occurred_at,e.kind,f.id AS stock_id FROM ordered_events e
    JOIN culture_groups g ON g.id=e.group_id
    LEFT JOIN frozen_stocks f ON f.freeze_event_id=e.id
    WHERE (",record_kind_sql,"=? OR (?='freeze' AND e.kind='passage' AND f.id IS NOT NULL))
      AND (e.kind!='split_group' OR EXISTS (SELECT 1 FROM group_relations r WHERE r.event_id=e.id))
      AND (? IS NULL OR e.id=?)
      AND (? IS NULL OR e.group_id=? OR (e.kind='passage'
        AND EXISTS (SELECT 1 FROM group_relations r WHERE r.event_id=e.id AND r.parent_id=?)))
      AND NOT EXISTS (SELECT 1 FROM plan_items i WHERE i.event_id=e.id)
    ORDER BY e.sort_at DESC,e.rowid DESC"),
    item$kind,item$kind,event_id,event_id,item$group_id,item$group_id,item$group_id))
}

plan_link_candidates <- function(db,id) {
  item <- plan_item(db,id)
  zone <- display_zone()
  lapply(plan_matching_events(db,item),function(e) {
    local <- local_time(e$occurred_at,zone)
    when <- paste0(date_with_weekday(substr(local,1,10)),substring(local,11))
    action <- if (e$kind=="passage" && !is.null(e$stock_id)) "Freeze & Passage" else plan_kinds[[e$kind]]
    list(id=e$id,label=paste(when,e$label,action,substr(e$id,1,8),sep=" · "))
  })
}

# The caller reads the item in this write transaction, never from a preview.
plan_link_saved <- function(db,item,revision,event_id,reason=NULL) {
  if (!scalar_text(event_id)) invalid("schedule","Choose a record to link.")
  plan_validate_revision(item,revision)
  events <- plan_matching_events(db,item,event_id)
  if (!length(events)) {
    if (item$kind=="task") invalid("schedule","Tasks cannot link to performed records. Choose Complete task in Plans.")
    if (!is.null(item$planned_id)) invalid("schedule","Link the planned group to an active group before choosing a record.")
    if (nrow(query(db,"SELECT 1 FROM plan_items WHERE event_id=?",event_id)))
      invalid("schedule","Another scheduled item already links to this record. Choose an unlinked record.")
    target <- if (is.null(item$group_label)) "" else sprintf(" for “%s”",item$group_label)
    invalid("schedule",sprintf("Choose an unlinked %s record%s.",plan_kinds[[item$kind]],target))
  }
  plan_change(db,item$id,revision,list(status="completed",needs_review=0L,event_id=event_id,
    completed_at=utc_now(),group_id=item$group_id %||% events[[1]]$group_id),"Linked record",reason,before=item)
}

ended_by_edit <- function(impact) {
  ended <- Filter(function(i) i$metric=="Active vessels" && i$previous>0 && i$replacement==0,impact)
  unique(vapply(ended,`[[`,"","group_id"))
}

# Find items affected by a branch or a group ending. Only the current
# operation's output positions are available until its children are committed.
plan_link_scope <- function(draft) {
  op <- draft$operation
  ch <- draft$changes
  sources <- op$group_id
  if (op$kind=="passage") sources <- vapply(ch$sources,`[[`,"","group_id")
  affected <- targets <- character()
  if (op$kind %in% branch_kinds && !is_rename_only(draft)) {
    affected <- sources
    targets <- vapply(op$outputs,`[[`,"","label")
  } else if (op$kind %in% plan_starts) targets <- op$label
  else if (identical(ch$status_after,"ended")) affected <- sources
  else if (op$kind=="correct") affected <- ended_by_edit(ch$impact)
  list(sources=sources,affected=affected,targets=targets)
}

pending_for_groups <- function(db,groups,unassigned_kinds=character()) {
  plan_records(query(db,paste(plan_select,"WHERE i.status='pending' AND i.planned_id IS NULL
      AND (i.group_id IN (SELECT value FROM json_each(?)) OR
           (i.group_id IS NULL AND i.kind IN (SELECT value FROM json_each(?))))
    ORDER BY i.group_id IS NULL,i.day IS NULL,i.day,i.time,i.id"),
    json(as.list(groups)),json(as.list(unassigned_kinds))))
}

# History edits can end a group without recording a new operation to link.
# Offer only active successors of the affected source(s) at this event.
edit_plan_scope <- function(db,event,impact) {
  affected <- ended_by_edit(impact)
  if (!length(affected)) return(NULL)
  children <- records(query(db,"SELECT g.id AS group_id,g.label FROM culture_groups g
    JOIN group_relations r ON r.child_id=g.id WHERE r.event_id=? AND g.status='active'
    AND r.parent_id IN (SELECT value FROM json_each(?))
    GROUP BY g.id HAVING count(DISTINCT r.parent_id)=? ORDER BY min(r.rowid)",
    event,json(as.list(affected)),length(affected)))
  list(affected=affected,children=children)
}

# Hide Cancel when this is the only start for a pending follow-up.
protected_starts <- function(db,items) {
  if (!any(vapply(items,function(i) length(i$destinations)>0L,TRUE))) return(character())
  links <- plan_dependencies(db)
  single <- !duplicated(links$id) & !duplicated(links$id,fromLast=TRUE)
  intersect(vapply(items,`[[`,"","id"),links$producer[single])
}

edit_plan_preview <- function(db,scope) {
  if (is.null(scope)) return(NULL)
  items <- pending_for_groups(db,scope$affected)
  if (length(items)) list(affected=items,protected=protected_starts(db,items),targets=vapply(scope$children,`[[`,"","label"))
}

plan_link_preview <- function(db,draft,preferred=NULL) {
  if (is_rename_only(draft)) {
    if (!is.null(preferred)) invalid("schedule","This plan requires a split. To rename the group, open Regroup from More actions.")
    return(NULL)
  }
  scope <- plan_link_scope(draft)
  kind <- draft$operation$kind
  types <- c(kind,if (!is.null(draft$operation$freeze)) "freeze")
  # A companion observation has its own completion choice.
  companion <- draft$observation$kind
  rows <- pending_for_groups(db,unique(c(scope$sources,scope$affected)),c(types,companion))
  matches <- function(types) Filter(function(i) i$kind %in% types &&
    (is.null(i$group_id) || i$group_id %in% scope$sources),rows)
  candidates <- matches(types)
  observations <- matches(companion)
  affected <- Filter(function(i) !is.null(i$group_id) && i$group_id %in% scope$affected,rows)
  if (!is.null(preferred) && !preferred %in% vapply(candidates,`[[`,"","id"))
    invalid("schedule","The planned item no longer matches this record. Check its group and operation in Plans.")
  if (!length(candidates) && !length(observations) && !length(affected)) return(NULL)
  # Only pending items referencing the exact placeholder are eligible. Resolve
  # all matching plans together, even when several candidates share a group.
  followups <- list()
  planned <- unique(unlist(lapply(candidates,function(i) vapply(i$destinations,`[[`,"","planned_id"))))
  if (length(planned)) {
    items <- plan_records(query(db,paste(plan_select,
      "WHERE i.status='pending' AND i.planned_id IN (SELECT value FROM json_each(?))
       ORDER BY i.day IS NULL,i.day,i.time,i.id"),json(as.list(planned))))
    followups <- split(items,vapply(items,`[[`,"","planned_id"))
  }
  links <- list(candidates=candidates,observations=observations,preferred=preferred,affected=affected,
                targets=scope$targets,followups=followups,protected=protected_starts(db,affected))
  if (!is.null(draft$changes$rename))
    links$retained <- list(id=draft$operation$group_id,label=draft$changes$rename$replacement)
  links
}

plan_link_key <- function(i) paste(i$id,i$revision,sep=":")

# Restore a manual choice only if this preview still offers the same revision.
plan_link_id <- function(items,key) {
  if (!scalar_text(key)) return(NULL)
  index <- match(key,vapply(items,plan_link_key,""))
  if (!is.na(index)) items[[index]]$id
}

plan_link_label <- function(i,include_date=TRUE) {
  day <- if (is.null(i$day)) "Date open" else date_with_weekday(i$day)
  what <- i$title %||% plan_kinds[[i$kind]] %||% i$kind
  group <- i$group_label %||% "Unassigned"
  if (i$kind %in% plan_starts && length(i$destinations)) {
    # The generated placeholder already consists of the operation and date.
    label <- i$destinations[[1]]$label
    group <- if (nzchar(label)) label
  } else if (length(i$destinations))
    group <- paste(group,"→",paste(vapply(i$destinations,planned_display,""),collapse=", "))
  paste(c(group,if (include_date) paste(c(day,i$time),collapse=" "),what,i$plan_name),collapse=" · ")
}

# One item may be both a link candidate and an affected follow-up.
# Only distinct items with the same display text need a short ID.
plan_link_captions <- function(items) {
  ids <- vapply(items,`[[`,"","id")
  labels <- stats::setNames(vapply(items,plan_link_label,""),ids)[!duplicated(ids)]
  repeated <- duplicated(labels) | duplicated(labels,fromLast=TRUE)
  shared <- names(labels)[repeated]
  suffixes <- stats::setNames(substr(shared,1,8),shared)
  labels[repeated] <- paste(labels[repeated],suffixes,sep=" · ")
  list(labels=labels,suffixes=as.list(suffixes))
}

plan_link_labels <- function(items) plan_link_captions(items)$labels

plan_assignment_key <- function(i,d) paste0("plan_assign_",i$id,"_",d$planned_id)

# A different preferred link does not change any routing field or target.
plan_routing_state <- function(links) {
  links$preferred <- NULL
  links
}

# Link choices live in the form. Remember the separate follow-up decisions
# even if the operator goes back before finishing a multi-destination choice.
remember_plan_choices <- function(links,input,rows) {
  if (is.null(links)) return(NULL)
  values <- list()
  for (i in links$candidates) for (d in i$destinations) {
    key <- plan_assignment_key(i,d)
    if (length(links$followups[[d$planned_id]])) values[[key]] <- input[[key]]
  }
  for (i in links$affected) {
    key <- paste0("plan_route_",i$id)
    values[[key]] <- input[[key]]
    if (identical(input[[key]],"copy")) {
      boxes <- paste0(key,"_targets")
      values[[boxes]] <- input[[boxes]]
    }
  }
  list(links=plan_routing_state(links),rows=rows,values=values)
}

plan_link_controls <- function(links,today=format(Sys.time(),"%Y-%m-%d",tz=display_zone()),
                               previous=NULL,rows=NULL,performed=today,copied=NULL,group=NULL,
                               observation_key=NULL) {
  source <- if (!is.null(copied)) shiny::tags$p(class="plan-copy-source",copied$caption)
  if (is.null(links)) return(source)
  # Target positions are meaningful only for exactly the same rows, labels
  # and schedule revisions, including all eligible follow-ups.
  restored <- if (identical(previous$rows,rows) && identical(previous$links,plan_routing_state(links))) previous$values
  targets <- links$targets
  candidate_ids <- vapply(links$candidates,`[[`,"","id")
  observation_ids <- vapply(links$observations,`[[`,"","id")
  items <- c(links$candidates,links$observations,links$affected)
  labels <- plan_link_labels(items)
  due_ids <- vapply(Filter(function(i) !is.null(i$day) && identical(i$day,performed),items),`[[`,"","id")
  picker <- function(key,label,options,selected) {
    if (!length(options)) return(NULL)
    if (!isTRUE(selected %in% options)) selected <- "none"
    choices <- stats::setNames(options,labels[options])
    due <- options %in% due_ids
    if (any(due)) {
      when <- if (identical(performed,today)) "Today" else "Record date"
      label <- shiny::tagList(label,shiny::tags$span(class="plan-link-today",paste(when,sum(due),sep=" · ")))
      names(choices)[due] <- paste(when,names(choices)[due],sep=" · ")
      choices <- c(choices[due],choices[!due])
    }
    shiny::selectInput(key,label,choices=c("No link"="none",choices),
                       selected=selected,selectize=FALSE,width="100%")
  }
  # Treat can include a reading. Only an explicit choice survives a new date.
  observation_choice <- NULL
  if (!is.null(observation_key)) {
    observation_choice <- plan_link_id(links$observations,observation_key)
  } else if (!is.null(group)) {
    matches <- Filter(function(i) identical(i$group_id,group) && i$id %in% due_ids &&
                      !isTRUE(i$needs_review==1L),links$observations)
    if (length(matches)==1L) observation_choice <- matches[[1]]$id
  }
  shiny::tags$section(class="inset-section",
    `data-plan-keys`=paste(vapply(c(links$candidates,links$observations),plan_link_key,""),collapse=" "),
    shiny::tags$h3("Plans"),
    if (!is.null(source)) shiny::conditionalPanel(
      sprintf("input.plan_link !== '%s'",copied$id),source),
    picker("plan_link","Complete scheduled item (optional)",candidate_ids,links$preferred),
    picker("plan_observation_link","Complete scheduled observation (optional)",observation_ids,observation_choice),
    lapply(links$candidates,function(i) {
      controls <- lapply(i$destinations,function(d) {
        items <- links$followups[[d$planned_id]]
        if (!length(items)) return(NULL)
        key <- plan_assignment_key(i,d)
        shiny::tagList(
          shiny::selectInput(key,paste("Follow-ups for",planned_display(d)),
            c("Keep planned group"="none",stats::setNames(as.character(seq_along(targets)),paste("Assign to",targets))),
            selected=restored[[key]] %||% "none",selectize=FALSE,width="100%"),
          shiny::tags$details(class="extra-fields",
            shiny::tags$summary(paste("Pending items ·",length(items))),
            lapply(items,function(item) shiny::tags$p(plan_link_label(item)))))
      })
      if (any(lengths(controls)>0L)) shiny::conditionalPanel(sprintf("input.plan_link === '%s'",i$id),controls)
    }),
    lapply(links$affected,function(i) {
      key <- paste0("plan_route_",i$id)
      moves <- if (length(targets)) stats::setNames(paste0("move_",seq_along(targets)),paste("Move to",targets))
      keep <- if (!is.null(links$retained) && identical(i$group_id,links$retained$id))
        paste("Keep on",links$retained$label) else "Keep on source"
      protected <- i$id %in% links$protected
      control <- shiny::tagList(
        shiny::selectInput(key,labels[[i$id]],c("Decide later · Needs review"="later",
          stats::setNames("keep",keep),moves,if (length(targets)>1L) c("Copy to several…"="copy"),
          if (!protected) c("Cancel item"="cancel")),selected=restored[[key]] %||% "later",selectize=FALSE,width="100%"),
        if (protected) shiny::tags$p(class="field-hint","To cancel, remove or reassign the follow-ups in Plans first."),
        if (length(targets)>1L) shiny::conditionalPanel(paste0("input.",key," === 'copy'"),
          shiny::checkboxGroupInput(paste0(key,"_targets"),"Choose two or more destinations",
            choices=stats::setNames(as.character(seq_along(targets)),targets),
            selected=restored[[paste0(key,"_targets")]]),
          shiny::tags$p(class="field-hint","Move the item to the first selected destination and create a copy for each other selection.")))
      if (i$id %in% candidate_ids) shiny::conditionalPanel(sprintf("input.plan_link !== '%s'",i$id),control)
      else control
    }))
}

plan_link_inputs <- function(links,input) {
  if (is.null(links)) return(NULL)
  # The Shiny session may retain a value from a previous modal after removal.
  selection <- function(items,key) {
    selected <- if (length(items)) input[[key]] %||% "none" else "none"
    if (!scalar_text(selected)) invalid("schedule","Choose one scheduled item.")
    if (selected=="none") return(NULL)
    pos <- match(selected,vapply(items,`[[`,"","id"))
    if (is.na(pos)) invalid("schedule","Choose an item from this preview.")
    items[[pos]]
  }
  candidate <- selection(links$candidates,"plan_link")
  observation <- selection(links$observations,"plan_observation_link")
  link <- NULL
  if (!is.null(candidate)) {
    link <- candidate[c("id","revision")]
    for (d in candidate$destinations) {
      items <- links$followups[[d$planned_id]]
      if (!length(items)) next
      target <- input[[plan_assignment_key(candidate,d)]] %||% "none"
      if (identical(target,"none")) next
      if (!scalar_text(target) || !target %in% as.character(seq_along(links$targets)))
        invalid("schedule",sprintf("Choose a destination from this preview for follow-ups to “%s”.",planned_display(d)))
      versions <- stats::setNames(lapply(items,`[[`,"revision"),vapply(items,`[[`,"","id"))
      link$assignments[[d$planned_id]] <- list(target=as.integer(target),versions=versions)
    }
  }
  routes <- lapply(Filter(function(i) !identical(i$id,link$id),links$affected),function(i) {
    key <- paste0("plan_route_",i$id)
    choice <- input[[key]] %||% "later"
    if (!scalar_text(choice)) invalid("schedule",sprintf("Choose one action for %s.",plan_item_summary(i)))
    destinations <- character()
    if (startsWith(choice,"move_")) {
      destinations <- substring(choice,6L)
      choice <- "move"
    } else if (choice=="copy") {
      destinations <- unique(input[[paste0(key,"_targets")]])
      if (length(destinations)<2L)
        invalid("schedule",sprintf("To copy %s, choose at least two destinations.",plan_item_summary(i)))
    } else if (!choice %in% c("later","keep","cancel"))
      invalid("schedule",sprintf("Choose an action from the list for %s.",plan_item_summary(i)))
    if (length(setdiff(destinations,as.character(seq_along(links$targets)))))
      invalid("schedule",sprintf("Choose destinations from this preview for %s.",plan_item_summary(i)))
    list(id=i$id,revision=i$revision,action=choice,targets=as.integer(destinations))
  })
  if (is.null(link) && is.null(observation) && !length(routes)) return(NULL)
  choices <- list(link=link,routes=routes)
  if (!is.null(observation)) choices$observation <- observation[c("id","revision")]
  choices
}

apply_plan_links <- function(db,plan,change,choices) {
  if (!is.null(choices$link)) {
    linked <- choices$link
    item <- plan_item(db,linked$id)
    plan_link_saved(db,item,linked$revision,change$event_id)
    if (length(linked$assignments)) {
      children <- if (change$kind %in% plan_starts) list(list(group_id=change$entity_id)) else change$children
      allowed <- vapply(item$destinations,`[[`,"","planned_id")
      for (planned in names(linked$assignments)) {
        choice <- linked$assignments[[planned]]
        if (!change$kind %in% c("passage",plan_starts) || !planned %in% allowed ||
            !isTRUE(choice$target %in% seq_along(children)))
          invalid("schedule","Planned destinations changed. Preview the record again.")
        plan_assign_pending(db,planned,children[[choice$target]]$group_id,choice$versions)
      }
    }
  }
  if (!is.null(choices$observation)) {
    linked <- choices$observation
    plan_link_saved(db,plan_item(db,linked$id),linked$revision,change$observation_event_id)
  }
  # Recompute after writing the event, inside the same transaction. This
  # also handles a record entered without Shiny and newly added pending items.
  scope <- plan_link_scope(plan)
  route_pending_items(db,scope$affected,change$children,choices$routes)
}

route_pending_items <- function(db,affected,children,routes) {
  if (!length(affected)) return(invisible(NULL))
  rows <- query(db,paste(plan_select,"WHERE i.status='pending' AND
    i.group_id IN (SELECT value FROM json_each(?))"),json(as.list(affected)))
  routed <- vapply(routes,`[[`,"","id")
  if (!all(routed %in% rows$id)) invalid("schedule","Pending items changed. Preview the record again.")
  canceling <- any(vapply(routes,function(route) identical(route$action,"cancel"),TRUE))
  if (canceling) before <- plan_dependencies(db)
  for (item in plan_records(rows)) {
    id <- item$id
    change <- function(fields,action) plan_change(db,id,item$revision,fields,action,before=item)
    route <- if (id %in% routed) routes[[match(id,routed)]]
    if (!is.null(route)) plan_validate_revision(item,route$revision)
    action <- route$action %||% "later"
    if (action=="later") {
      if (!item$needs_review) change(list(needs_review=1L),"Needs review")
    } else if (action=="keep") {
      change(list(needs_review=0L),"Kept on source")
    } else if (action=="cancel") {
      change(list(needs_review=0L,status="canceled"),"Canceled")
    } else if (action %in% c("move","copy")) {
      targets <- route$targets
      if (!length(targets) || !all(targets %in% seq_along(children)))
        invalid("schedule",sprintf("Choose destinations from this record for %s.",plan_item_summary(item)))
      groups <- vapply(children[targets],`[[`,"","group_id")
      change(list(group_id=groups[[1]],needs_review=0L),"Moved to successor")
      for (g in groups[-1L]) {
        values <- item[c("plan_id","kind","title","notes","day","time","destinations","amounts")]
        values$group_id <- g
        # Follow-ups for unnamed destinations stay with the first successor.
        for (j in seq_along(values$destinations))
          if (!nzchar(values$destinations[[j]]$label))
            values$destinations[[j]]$planned_id <- new_planned_group(db,"")
        plan_insert(db,values,"Copied to successor",source_id=id)
      }
    } else invalid("schedule",sprintf("Choose an action from the list for %s.",plan_item_summary(item)))
  }
  if (canceling) check_plan_dependencies(before,plan_dependencies(db))
  invisible(NULL)
}
