search_excerpt <- function(note,search) {
  pos <- if (is.null(search)) 1L else regexpr(tolower(search),tolower(note),fixed=TRUE)
  start <- pmax(1L,pos-60L)
  end <- start+max(159L,nchar(search %||% "")+119L)
  ifelse(is.na(note),NA_character_,paste0(ifelse(start>1L,"…",""),substring(note,start,end),
    ifelse(end<nchar(note),"…","")))
}

# Suggest names separately. A partial name or a group label must never
# silently broaden an exact cell line filter or change the record count.
cell_line_hint <- function(db,term) {
  lines <- query(db,"SELECT DISTINCT name FROM cell_lines ORDER BY name")$name
  key <- tolower(term)
  if (key %in% tolower(lines)) return(NULL)
  candidates <- lines[grepl(key,tolower(lines),fixed=TRUE)]
  list(message="Unknown exact cell_line. Check the registered name or look up a group by label with list_cultures (status all).",
       candidates=as.list(head(candidates,5L)),more=length(candidates)>5L)
}

search_records <- function(db,a) {
  for (key in intersect(c("day_from","day_to"),names(a))) calendar_date(a[[key]],key)
  if (isTRUE(a$day_from>a$day_to)) invalid("day_to","The end of the date range cannot be before its start.")
  if (a$domain=="plans" && !is.null(a$kind) && !tolower(a$kind) %in% names(plan_kinds))
    invalid("kind",paste("Choose a planned operation from",paste(names(plan_kinds),collapse=", ")))
  rows <- switch(a$domain,
    events=search_event_rows(db,a),
    corrections=search_correction_rows(db,a),
    voids=search_void_rows(db,a),
    search_inventory_rows(db,a))
  if (!is.null(a$ids)) rows <- rows[rows$id %in% unlist(a$ids),,drop=FALSE]
  if (!is.null(a$day_from) || !is.null(a$day_to)) {
    if (!"day" %in% names(rows)) invalid("day","This domain has no dates.")
    keep <- !is.na(rows$day)
    if (!is.null(a$day_from)) keep <- keep & rows$day>=a$day_from
    if (!is.null(a$day_to)) keep <- keep & rows$day<=a$day_to
    rows <- rows[keep,,drop=FALSE]
  }
  for (key in intersect(c("kind","status","cell_line","clone","plan_id"),names(a))) {
    if (!key %in% names(rows)) invalid(key,paste("This domain has no",key,"filter."))
    keep <- tolower(rows[[key]]) %in% tolower(a[[key]])
    # A combined Freeze & Passage is one Passage that can also fulfill a Freeze.
    if (a$domain=="events" && key=="kind" && tolower(a$kind)=="freeze")
      keep <- keep | (rows$kind=="passage" & !is.na(rows$stock_id))
    rows <- rows[keep,,drop=FALSE]
  }
  if (!is.null(a$search)) {
    # The logbook is small. Match literal text consistently across domains,
    # including UTF-8 notes. IDs and timestamps have their own filters.
    text <- intersect(names(rows),c("label","original_label","previous_label","replacement_label",
      "group_label","linked_labels","source_labels","source_vessel",
      "cell_line","clone","medium","freezing_medium","treatment","note","performed_by","editor",
      "field","previous","replacement","reason","stock_label","sample_label","storage_location","external_source",
      "plan_name","title","destinations","material","source","unit","area_source"))
    term <- tolower(a$search)
    matches <- lapply(rows[text],function(x) grepl(term,tolower(x),fixed=TRUE))
    rows <- rows[Reduce(`|`,matches),,drop=FALSE]
  }

  # Expose the event label alias after matching the text only once.
  if (a$domain=="events") rows$group_label <- rows$label
  available <- c(names(rows),if ("note" %in% names(rows)) "excerpt")
  fields <- if (is.null(a$fields)) c("id",search_defaults[[a$domain]]) else unique(unlist(a$fields))
  unknown <- setdiff(fields,available)
  if (length(unknown))
    invalid("fields",paste0("Unknown ",a$domain," fields: ",paste(head(unknown,4L),collapse=", "),
                             ". Available fields: ",paste(available,collapse=", "),"."))
  total <- nrow(rows)
  info <- list(total_records=total)
  if (a$domain=="events") info$distinct_days <- length(unique(rows$day))
  if (!total && !is.null(a$cell_line)) info$lookup_hint <- cell_line_hint(db,a$cell_line)
  if (!total && is.null(info$lookup_hint) && !is.null(a$search) && is.null(a$kind)) {
    kinds <- switch(a$domain,plans=names(plan_kinds),events=search_event_kinds)
    if (tolower(a$search) %in% kinds)
      info$lookup_hint <- list(message="Use kind instead of text search to filter by operation.")
  }
  if (isTRUE(a$summary_only)) {
    if (total && length(a$fields))
      info$lookup_hint <- list(message=paste("Totals only. No individual fields or breakdowns were returned.",
        "For counts by group or date, repeat with summary_only=false and the selected fields."))
    return(c(info,list(available_fields=as.list(available))))
  }
  offset <- a$offset %||% 0L
  if (offset>total) invalid("offset","The offset exceeds the record count.")
  end <- min(total,offset+(a$limit %||% 20L))
  page <- rows[offset+seq_len(end-offset),,drop=FALSE]
  if ("excerpt" %in% fields) page$excerpt <- search_excerpt(page$note,a$search)
  result <- records(page[fields])
  for (field in intersect(fields,c("amounts","planned_outputs"))) {
    result <- lapply(result,function(item) {
      if (!is.null(item[[field]])) item[[field]] <- decode(item[[field]])
      item
    })
  }
  c(info,list(offset=offset,has_more=end<total,next_offset=if (end<total) end,records=result))
}
