# Fetch the events in submission order, including a separate observation when
# present. A backdated record need not be the latest in its group's History.
saved_entries <- function(db,ids) {
  if (!length(ids)) return(list())
  rows <- records(query(db,"SELECT e.*,g.label,v.name AS vessel,v.unit AS quantity_unit,
      o.effective_pct AS confluence_pct,o.effective_live_cells_ml AS live_cells_ml,
      d.detail_json
    FROM json_each(?) saved JOIN effective_events e ON e.id=saved.value
    JOIN culture_groups g ON g.id=e.group_id JOIN vessels v ON v.id=g.vessel_id
    LEFT JOIN effective_observations o ON o.event_id=e.id
    LEFT JOIN event_details d ON d.event_id=e.id
    WHERE e.kind!='correct' ORDER BY saved.key",json(as.list(ids))))
  lapply(rows,function(e) decode_event(db,e))
}

saved_owners <- function(entries) {
  stats::setNames(vapply(entries,`[[`,"","group_id"),vapply(entries,`[[`,"","id"))
}

saved_totals <- function(entries,groups=length(unique(saved_owners(entries)))) {
  tags$span(class="saved-totals",`data-groups`=groups,`data-records`=length(entries))
}

saved_edit <- function(e) {
  tags$button(type="button",class="group-link",`data-saved-edit`=e$id,
              `aria-label`=paste("Edit",history_operation(e),"for",e$label),"Edit")
}

# The schedule snapshot supplies candidates and completions. Only expose the
# performed operation and actual participants, never a destination by label.
saved_plan_slot <- function(e,zone,opt_out=character()) {
  if (!e$kind %in% names(plan_kinds) || !history_editable(e) || is_rename_only(e$details)) return(NULL)
  groups <- e$group_id
  kinds <- e$kind
  if (e$kind=="passage") {
    groups <- unique(c(groups,vapply(e$details$changes$sources,`[[`,"","group_id")))
    if (!is.null(e$details$operation$freeze)) kinds <- c(kinds,"freeze")
  }
  tags$span(class="saved-plan",hidden=NA,`data-link-event`=e$id,
    `data-kinds`=paste(kinds,collapse=" "),`data-sources`=paste(groups,collapse=" "),
    `data-record`=paste(e$owner_label %||% e$label,history_operation(e),sep=" · "),
    `data-performed`=local_time(e$occurred_at,zone,disambiguate=TRUE),
    `data-opt-out`=if (e$id %in% opt_out) "true")
}

saved_groups_ui <- function(entries,zone,opt_out=character()) {
  ids <- vapply(entries,`[[`,"","group_id")
  groups <- unique(ids)
  entry <- function(e,show_time) {
    kind <- history_operation(e)
    children <- e$details$children
    ch <- e$details$changes
    detail <- if (!is.null(ch$rename) && e$kind=="passage") passage_rename_summary(ch)
      else if (!is.null(ch$rename)) rename_summary(ch$rename)
      else if (e$kind=="observe") observation_reading(e$confluence_pct,e$live_cells_ml)
      else if (e$kind=="note" && nchar(e$note)>120L) paste0(substr(e$note,1,119),"…")
      else if (!e$kind %in% branch_kinds) history_headline(e,e,zone)
    div(class="saved-entry",
      div(class="saved-row",
        tags$span(kind,if (!is.null(detail)) tagList(" · ",detail),
          if (show_time) tags$time(class="text-nowrap",datetime=e$occurred_at,local_time(e$occurred_at,zone))),
        saved_edit(e)),
      saved_plan_slot(e,zone,opt_out),
      lapply(children,function(child) div(class="saved-row",
        tags$span(paste(child$label,"×",child$quantity)),
        tags$button(type="button",class="group-link",`data-saved-view`=child$group_id,
                    `aria-label`=paste("View culture",child$label),"View culture"))))
  }
  lapply(groups,function(id) {
    rows <- entries[ids==id]
    first <- rows[[1]]
    # A correction can move a companion observation to another date.
    shared_time <- length(unique(vapply(rows,`[[`,"","occurred_at")))==1L
    div(class="saved-group",
      tags$header(tags$strong(first$label),
        if (shared_time) tags$time(datetime=first$occurred_at,local_time(first$occurred_at,zone))),
      lapply(rows,entry,show_time=!shared_time))
  })
}

saved_notice_ui <- function(entries,zone,opt_out=character()) {
  e <- entries[[1L]]
  count <- length(unique(saved_owners(entries)))
  children <- e$details$children
  review <- length(entries)>1L || length(children)>1L
  days <- unique(vapply(entries,function(entry) local_day(entry$occurred_at,zone),""))
  dated <- length(days)>1L || days[[1]]!=format(Sys.time(),"%Y-%m-%d",tz=zone)
  kinds <- vapply(entries,`[[`,"","kind")
  label <- if (count>1L) paste("Saved",count,"groups") else paste("Saved ·",e$label)
  detail <- if (count==1L) {
    if ("observe" %in% kinds) {
      obs <- entries[[match("observe",kinds)]]
      main <- setdiff(kinds,"observe")
      tagList(observation_reading(obs$confluence_pct,obs$live_cells_ml),
              if (length(main)) paste0(" + ",history_kind(main[[1L]])))
    } else if (!is.null(e$details$changes$rename)) {
      if (e$kind=="passage") passage_rename_summary(e$details$changes) else rename_summary(e$details$changes$rename)
    } else if (length(children)) paste("→",paste(vapply(children,`[[`,"","label"),collapse=", "))
    else history_operation(e)
  }
  div(class="saved-notice",role="status",`data-seconds`=if (review || dated) 10 else 6,
    div(class="saved-title",
      if (dated) tags$span(class="saved-day",if (length(days)>1L) paste(length(days),"dates") else days[[1]]),
      tags$span(class="saved-caption",label,if (!is.null(detail)) tagList(" · ",detail)),
      saved_totals(entries,count)),
    if (review) tags$details(tags$summary("Review"),div(class="saved-expanded",saved_groups_ui(entries,zone,opt_out)))
    else tagList(saved_plan_slot(e,zone,opt_out),saved_edit(e),if (length(children)) tags$button(type="button",class="group-link",
      `data-saved-view`=children[[1]]$group_id,`aria-label`=paste("View culture",children[[1]]$label),"View")),
    tags$button(type="button",class="group-link saved-suggestion",hidden=NA),
    tags$button(class="dismiss-saved",type="button",`aria-label`="Dismiss saved records","×"))
}

last_batch_dialog <- function(entries,zone,voided) {
  showModal(modalDialog(title="Last batch",
    if (voided) p(paste(voided,ngettext(voided,"voided record omitted.","voided records omitted."))),
    div(class="saved-batch",saved_totals(entries),saved_groups_ui(entries,zone)),
    fade=FALSE,footer=modalButton("Close")))
}
