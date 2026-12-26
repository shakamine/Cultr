search_excerpt <- function(note,search) {
  pos <- if (is.null(search)) 1L else regexpr(tolower(search),tolower(note),fixed=TRUE)
  start <- pmax(1L,pos-60L)
  end <- start+max(159L,nchar(search %||% "")+119L)
  ifelse(is.na(note),NA_character_,paste0(ifelse(start>1L,"…",""),substring(note,start,end),
    ifelse(end<nchar(note),"…","")))
}

search_records <- function(db,a) {
  for (key in intersect(c("day_from","day_to"),names(a))) calendar_date(a[[key]],key)
  if (isTRUE(a$day_from>a$day_to)) invalid("day_to","The end of the date range cannot be before its start.")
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
      "group_label","linked_labels","source_labels",
      "cell_line","clone","medium","freezing_medium","treatment","note","performed_by","editor",
      "field","previous","replacement","reason","stock_label","sample_label","storage_location","external_source",
      "plan_name","title","destinations","material","source","unit","area_source"))
    term <- tolower(a$search)
    matches <- lapply(rows[text],function(x) grepl(term,tolower(x),fixed=TRUE))
    rows <- rows[Reduce(`|`,matches),,drop=FALSE]
  }

  available <- c(names(rows),if ("note" %in% names(rows)) "excerpt")
  fields <- if (is.null(a$fields)) c("id",search_defaults[[a$domain]]) else unique(unlist(a$fields))
  if (!all(fields %in% available))
    invalid("fields",paste("Available fields for",a$domain,"are",paste(available,collapse=", ")))
  total <- nrow(rows)
  if (isTRUE(a$summary_only)) return(list(total_records=total,available_fields=as.list(available)))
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
  list(total_records=total,offset=offset,has_more=end<total,next_offset=if (end<total) end,records=result)
}
