# Fetch the events in submission order, including a separate observation when
# present. A backdated record need not be the latest in its group's History.
saved_entries <- function(db,results) {
  ids <- unlist(lapply(results,function(r) c(r$event_id,r$observation_event_id)),use.names=FALSE)
  if (!length(ids)) return(list())
  rows <- records(query(db,"SELECT e.*,g.label,v.name AS vessel,v.unit AS quantity_unit,
      o.effective_pct AS confluence_pct,o.value_basis,d.detail_json
    FROM json_each(?) saved JOIN effective_events e ON e.id=saved.value
    JOIN culture_groups g ON g.id=e.group_id JOIN vessels v ON v.id=g.vessel_id
    LEFT JOIN effective_observations o ON o.event_id=e.id
    LEFT JOIN event_details d ON d.event_id=e.id
    WHERE e.kind!='correct' ORDER BY saved.key",json(as.list(ids))))
  lapply(rows,function(e) decode_event(db,e))
}

saved_notice_ui <- function(entries,zone) {
  ids <- vapply(entries,`[[`,"","group_id")
  groups <- unique(ids)
  entry <- function(e) {
    kind <- if (!is.null(e$details$operation$freeze)) "Freeze & Passage" else history_kind(e$kind)
    children <- e$details$children
    detail <- if (e$kind=="observe") paste0(e$confluence_pct,"%")
      else if (e$kind=="note" && nchar(e$note)>120L) paste0(substr(e$note,1,119),"…")
      else if (!e$kind %in% branch_kinds) history_headline(e,e,zone)
    div(class="saved-entry",
      div(class="saved-row",
        tags$span(kind,if (!is.null(detail)) tagList(" · ",detail)),
        tags$button(type="button",class="group-link",`data-saved-edit`=e$id,
                    `aria-label`=paste("Edit",kind,"for",e$label),"Edit")),
      lapply(children,function(child) div(class="saved-row",
        tags$span(paste(child$label,"×",child$quantity)),
        tags$button(type="button",class="group-link",`data-saved-view`=child$group_id,
                    `aria-label`=paste("View culture",child$label),"View culture"))))
  }
  items <- lapply(groups,function(id) {
    rows <- entries[ids==id]
    first <- rows[[1]]
    div(class="saved-group",
      tags$header(tags$strong(if (length(groups)==1L) "Saved · ",first$label),
        tags$time(datetime=first$occurred_at,local_time(first$occurred_at,zone))),
      lapply(rows,entry))
  })
  div(class="saved-notice",role="status",
      tags$button(class="dismiss-saved",type="button",`aria-label`="Dismiss saved records","×"),
      if (length(groups)==1L) items else tags$details(
        tags$summary(paste("Saved",length(groups),"groups · Review and edit")),items))
}
