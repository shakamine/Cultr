export_guide <- function() {
  c(list(
    selection="group_ids lists the groups requested by the user. The scope determines which earlier records are included.",
    groups="One row per group. The same label can be reused. Use id to distinguish groups and episode_id to recognize a shared episode.",
    passage="Recorded passage number, if known. The previous scope follows recorded passage events independently on each path. Only passage events count toward the limit.",
    truncated="True for a source whose history stops at a transfer. Its later quantity and status are omitted.",
    entry_event_id="Event that created this group. entry_kind identifies the operation.",
    entry_quantity="Vessels when the group was created. The group quantity and status describe the time of export when included.",
    entry_medium="Medium recorded when the group was created.",
    quantity_unit="Unit for vessel quantities. area_cm2 is the area of one vessel in square centimetres.",
    links="Each edge connects parent_id to child_id by relation and event_id. source_event_id identifies the original transfer when a later event used its material.",
    records="One row per event in chronological order. Shared events occur once. The values include corrections as of the export.",
    id="Stable source identifier. A referenced ID may be outside the selected history.",
    kind="Recorded operation type. A correct event describes an edit to an earlier record.",
    group_id="Owner of the source record. This can differ from the selected group.",
    applies_to="Selected group IDs whose histories contain this record. A shared reading counts once.",
    occurred_at="Performed date or timestamp. A registration records accession. See started_at or started_on for the culture start.",
    recorded_at="Audit timestamp for recording the entry.",
    time_zone="Use this IANA zone for local dates. Timestamps ending in Z are UTC. A date alone has no recorded time.",
    missing="Null or an absent field means unknown, inapplicable or excluded. Zero is a recorded value. See selection.fields for exclusions."
  ), export_field_definitions())
}

export_snapshot <- function(db, ids, scope="current", passages=NULL, fields=export_defaults(), zone="UTC") {
  if (!is.character(ids) || !length(ids) || anyNA(ids) || any(!nzchar(ids)))
    invalid("groups","Select at least one group.")
  ids <- unique(unname(ids))
  if (!scalar_text(scope) || !scope %in% c("current","previous","ancestors"))
    invalid("scope","Choose a history scope.")
  if (scope=="previous") {
    if (!is.numeric(passages) || length(passages)!=1L || !is.finite(passages) ||
        passages<1 || passages!=floor(passages))
      invalid("passages","Enter a whole number of passages (1 or more).")
  } else passages <- NULL
  keys <- names(export_defaults())
  valid_flag <- function(x) is.logical(x) && length(x)==1L && !is.na(x)
  if (!is_object(fields) || !setequal(names(fields),keys) || !all(vapply(fields,valid_flag,TRUE)))
    invalid("fields","Check the selected export fields.")
  selection <- list(group_ids=as.list(ids),scope=scope,passages=passages,fields=fields[keys])
  DBI::dbWithTransaction(db,{
    data <- export_scope(db,ids,scope,passages)
    group_ids <- vapply(data$groups,'[[',"","id")
    if (!all(ids %in% group_ids)) invalid("groups","A selected group was not found. Check the group IDs.")
    rows <- export_records(db,data$events,group_ids,selection$fields)
    list(format_version="1.0",exported_at=utc_now(),time_zone=zone,selection=selection,
         guide=export_guide(),groups=unname(data$groups),links=unname(data$links),records=unname(rows))
  })
}

# A source-only export can omit every destination of a real split. Use the
# recorded balance for display, keeping the original kind in JSON and MCP.
export_display_kind <- function(e) {
  if (isTRUE(e$rename_only)) return("rename")
  if (e$kind=="passage" && !is.null(e$freeze)) return("freeze_passage")
  if (e$kind!="split_group" || is.null(e$rename)) return(e$kind)
  if (e$remaining==e$target_quantity) "rename" else "regroup"
}

export_summary <- function(snapshot,display=FALSE) {
  events <- snapshot$records
  dates <- vapply(events,'[[',"","occurred_at")
  days <- local_day(dates,snapshot$time_zone)
  counts <- table(if (display) vapply(events,export_display_kind,"") else vapply(events,'[[',"","kind"))
  list(groups=lapply(snapshot$groups,function(g) g[c("id","label","cell_line","clone","passage")]),
       count=length(events),dates=if (length(days)) as.list(range(days)) else list(),
       breakdown=lapply(names(counts),function(k) list(kind=k,count=as.integer(counts[[k]]))))
}

# Only field names supplied by the exporter become markup. Treat recorded
# labels and free text as literal data, including newlines and Markdown syntax.
export_markdown <- function(snapshot) {
  literal <- function(value) {
    if (is.null(value)) return("Unknown")
    if (is.numeric(value) && value>=1000 && value==floor(value))
      return(format(value,scientific=FALSE,big.mark=",",trim=TRUE))
    if (!is.character(value)) return(json(value))
    # Keep punctuation in dates, numbers and labels readable in plain text.
    text <- gsub("([\\\\*_\x60\\[\\]|~#])","\\\\\\1",value,perl=TRUE)
    text <- gsub("&","&amp;",text,fixed=TRUE)
    text <- gsub("<","&lt;",text,fixed=TRUE)
    text <- gsub(">","&gt;",text,fixed=TRUE)
    text <- gsub("\r\n?","\n",text)
    gsub("\n","<br>",text,fixed=TRUE)
  }
  title <- function(key) {
    if (key=="freeze_passage") return("Freeze & Passage")
    label <- gsub("_"," ",key,fixed=TRUE)
    label <- paste0(toupper(substr(label,1L,1L)),substring(label,2L))
    gsub("\\bId(s?)\\b","ID\\1",label,ignore.case=TRUE)
  }
  fields <- function(x,level=0L) {
    pad <- strrep("    ",level)
    unlist(lapply(seq_along(x),function(i) {
      item <- x[[i]]
      key <- if (is.null(names(x))) paste("Item",i) else title(names(x)[i])
      line <- paste0(pad,"- **",key,"**")
      if (!is.list(item)) return(paste(line,literal(item)))
      if (!length(item)) return(paste(line,"None"))
      if (is.null(names(item)) && all(vapply(item,scalar_text,TRUE)))
        return(paste(line,paste(vapply(item,literal,""),collapse=", ")))
      c(line,fields(item,level+1L))
    }),use.names=FALSE)
  }
  section <- function(heading,rows,caption) {
    body <- if (!length(rows)) "None" else unlist(lapply(seq_along(rows),function(i) {
      row <- rows[[i]]
      c(paste("###",i,caption(row)),"",fields(row),"")
    }),use.names=FALSE)
    c(paste("##",heading),"",body,"")
  }
  labels <- stats::setNames(vapply(snapshot$groups,function(g) literal(g$label),""),
                            vapply(snapshot$groups,'[[',"","id"))
  group_name <- function(id) if (id %in% names(labels)) labels[[id]] else id
  lines <- c("# Cultr export","",fields(snapshot[c("format_version","exported_at","time_zone")]),"",
    "## Selection","",fields(snapshot$selection),"",
    section("Groups",snapshot$groups,function(g) literal(g$label)),
    section("Lineage links",snapshot$links,function(edge)
      paste(group_name(edge$parent_id),"→",group_name(edge$child_id),"·",title(edge$relation))),
    section("Records",snapshot$records,function(e) {
      label <- if (is.null(e$rename)) group_name(e$group_id) else
        paste(literal(e$rename$previous),"→",literal(e$rename$replacement))
      if (e$kind=="passage" && !is.null(e$rename) && !isTRUE(e$rename_only))
        label <- paste0("Source ",label," (",e$sources[[1]]$remaining," remaining)")
      paste(title(export_display_kind(e)),"·",label,"·",literal(e$occurred_at))
    }),
    "## Reading this file","",fields(snapshot$guide),"")
  paste(lines,collapse="\n")
}

export_text <- function(snapshot,format) {
  if (!scalar_text(format)) invalid("format","Choose JSON or Markdown.")
  switch(format,
    json=paste0(jsonlite::toJSON(snapshot,auto_unbox=TRUE,null="null",na="null",digits=NA,pretty=TRUE),"\n"),
    markdown=export_markdown(snapshot),
    invalid("format","Choose JSON or Markdown."))
}
