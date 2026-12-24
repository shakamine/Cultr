# Reuse the corrected culture start. An unknown start falls back to the
# registration day, without treating the data-entry time as a planned time.
history_plan_local <- function(e,zone) {
  if (e$kind!="register_group") return(local_time(e$occurred_at,zone))
  if (!is.null(e$registered_start)) return(local_time(e$registered_start,zone))
  substr(local_time(e$occurred_at,zone),1,10)
}
history_plan_kinds <- c(setdiff(names(plan_kinds),"task"),"note")

history_plan_eligible <- function(e) {
  is.null(e$voided) && e$kind %in% history_plan_kinds && !is_rename_only(e$details)
}

# A single transfer can still involve several destinations or pooled sources.
history_plan_branch <- function(e) {
  op <- e$details$operation
  e$kind=="split_group" || (e$kind=="passage" &&
    (length(e$details$children)>1L || length(op$additional_pooled_sources)>0L || !is.null(op$freeze)))
}

history_plan_direct <- function(context,target) {
  length(context$defaults)==1L && identical(unname(context$defaults),target) &&
    target %in% names(context$active) && !any(vapply(context$events,history_plan_branch,TRUE))
}

history_plan_context <- function(db,group_id,ids,zone) {
  ids <- unique(ids)
  if (!is.character(ids) || !length(ids) || anyNA(ids)) invalid("history","Select one or more records.")
  rows <- history_events(db,list(group_id=group_id),inline=TRUE,ids=ids)
  rows <- Filter(history_plan_eligible,rows)
  if (length(rows)!=length(ids)) invalid("history","A selected record is no longer available for scheduling. Select the records again in History.")
  owners <- unique(vapply(rows,`[[`,"","group_id"))
  groups <- query(db,"SELECT g.id,g.label,g.status,g.vessel_id FROM culture_groups g
    WHERE g.status='active' OR g.id IN (SELECT value FROM json_each(?))
    ORDER BY g.label COLLATE NOCASE,g.id",json(as.list(owners)))
  keys <- label_keys(groups$label)
  repeated <- duplicated(keys) | duplicated(keys,fromLast=TRUE)
  groups$label[repeated] <- paste(groups$label[repeated],substr(groups$id[repeated],1,8),sep=" · ")
  labels <- stats::setNames(groups$label,groups$id)
  active <- labels[groups$status=="active"]
  planned <- query(db,paste(plan_placeholders,"ORDER BY display_label COLLATE NOCASE,p.id"))
  defaults <- stats::setNames(ifelse(owners %in% names(active),owners,""),owners)

  # Each copied destination gets a draft reference. Resolve its follow-ups
  # by the original group ID, including after subsequent membership splits.
  branches <- list()
  destination_names <- character()
  for (i in seq_along(rows)) {
    e <- rows[[i]]
    e$local <- history_plan_local(e,zone)
    if (e$kind=="register_group") e$vessel_id <- groups$vessel_id[match(e$group_id,groups$id)]
    if (e$kind %in% plan_starts) {
      e$keys <- paste0("draft:history:",e$group_id)
      defaults[[e$group_id]] <- e$keys
      destination_names[[e$keys]] <- paste(plan_kinds[[e$kind]],labels[[e$group_id]],sep=" · ")
    }
    if (e$kind=="passage") {
      children <- vapply(e$details$children,`[[`,"","group_id")
      focused <- match(e$history_group_id,children)
      e$included <- if (is.na(focused)) seq_along(children) else focused
      e$keys <- paste0("draft:history:",children)
      if (length(e$included)<length(children)) branches[[e$id]] <-
        list(label=paste(labels[[e$group_id]],e$local,sep=" · "),child=children[focused],position=focused)
      for (j in e$included) {
        child <- children[j]
        if (child %in% owners) {
          defaults[[child]] <- e$keys[j]
          position <- match(j,e$included)
          destination_names[[e$keys[j]]] <- paste(paste("Destination",position),labels[[e$group_id]],e$local,sep=" · ")
        }
      }
    }
    rows[[i]] <- e
  }
  # Keep History order within each day, but place the registration before its follow-ups.
  days <- vapply(rows,function(e) substr(e$local,1,10),"")
  registration <- vapply(rows,function(e) e$kind=="register_group",TRUE)
  rows <- rows[order(days,!registration)]
  list(events=rows,labels=labels[owners],active=active,planned=planned,defaults=defaults,
       branches=branches,destination_names=destination_names)
}

history_plan_amounts <- function(e,included) {
  op <- e$details$operation
  amounts <- switch(e$kind,
    register_group=c(list(quantity=e$target_quantity,vessel_id=e$vessel_id,culture_mode=e$culture_mode,
                          volume_per_vessel_ml=e$volume_per_vessel_ml),e$details[intersect(seed_keys,names(e$details))]),
    passage=list(harvested=op$harvested,outputs=lapply(op$outputs[included],function(d)
      d[intersect(names(d),names(plan_output_fields))])),
    split_group=list(quantity=op$outputs[[1]]$quantity),
    harvest_cells=,harvest_supernatant={
      a <- list(quantity=op$quantity)
      if (!is.null(op$volume_ml)) {
        a$volume_unit <- op$display_volume_unit %||% "mL"
        a$volume <- if (a$volume_unit=="uL") ml_to_microliters(op$volume_ml) else op$volume_ml
      }
      a
    },
    treat=,freeze=,thaw=,end=op[intersect(names(op),names(plan_amount_fields[[e$kind]]))])
  amounts <- Filter(Negate(is.null),amounts)
  if (length(amounts)) amounts
}

history_note_task <- function(text) {
  if (nchar(text)<=120L && !grepl(single_line_separators,text))
    return(list(title=text))
  lines <- normalize_text(strsplit(text,"[\r\n\u2028\u2029]")[[1]])
  title <- gsub(single_line_separators," ",lines[nzchar(lines)][1])
  list(title=substr(title,1L,120L),notes=text)
}

history_plan_offsets <- function(context) {
  days <- as.Date(vapply(context$events,function(e) substr(e$local,1,10),""))
  as.integer(days-min(days))
}

history_plan_rows <- function(context,start,assignments=context$defaults,include_quantities=TRUE,
                              include_time=FALSE,include_notes=FALSE,all_destinations=character()) {
  if (!scalar_text(start)) invalid("start","Choose a schedule start date.")
  calendar_date(start,"start")
  dates <- as.Date(start) + history_plan_offsets(context)
  # Copy an explicit allowlist. The original operation and its calculated
  # values, performer and history remain on the record side of this boundary.
  lapply(seq_along(context$events),function(i) {
    e <- context$events[[i]]
    row <- list(kind=e$kind,day=as.character(dates[i]))
    if (include_time && !day_only(e$local)) row$time <- substr(e$local,12,16)
    target <- assignments[[e$group_id]]
    if (!scalar_text(target)) invalid("group",sprintf("Choose a group or Unassigned for “%s”.",context$labels[[e$group_id]]))
    if (e$kind %in% plan_starts) {
      row$destinations <- list(list(label="",planned_key=e$keys))
    } else if (target %in% names(context$destination_names)) {
      row$planned_key <- target
    } else if (startsWith(target,"planned:") && substring(target,9L) %in% context$planned$id) {
      row$planned_id <- substring(target,9L)
    } else if (target %in% names(context$active)) row$group_id <- target
    else if (nzchar(target))
      invalid("group",sprintf("The group selected for “%s” is no longer available. Choose another group or Unassigned.",context$labels[[e$group_id]]))
    if (e$kind=="note") {
      row$kind <- "task"
      return(c(row,history_note_task(e$note)))
    }
    if (include_notes) row$notes <- e$note
    included <- if (e$id %in% all_destinations) seq_along(e$keys) else e$included
    if (e$kind=="passage") row$destinations <- lapply(e$keys[included],function(key)
      list(label="",planned_key=key))
    if (include_quantities) row$amounts <- history_plan_amounts(e,included)
    row
  })
}
