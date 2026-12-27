# Use the same static topics as the Help dialog. Only Ask Cultr needs this
# extra tool. The model sees the titles and requests one section at a time.
ai_help_topics <- function() {
  do.call(c,unname(lapply(help_content(),`[[`,"topics")))
}

ai_help_text <- function(tag) {
  if (is.character(tag)) return(tag)
  if (!inherits(tag,"shiny.tag")) return(paste(vapply(tag,ai_help_text,""),collapse=""))
  if (identical(tag$attribs$class,"cell-count"))
    return(format(as.numeric(tag$attribs[["data-count"]]),big.mark=",",scientific=FALSE,trim=TRUE))
  if (identical(tag$attribs$class,"help-mcp-url")) return("<Cultr app address>/mcp")
  text <- ai_help_text(tag$children)
  if (tag$name %in% c("p","li","summary","pre")) paste0(text,"\n") else text
}

ai_tool_allowed <- function(name) scalar_text(name) && (name=="get_cultr_help" || name %in% names(read_catalog))

# A terminal request to the current Shiny session. Never part of the MCP or read catalog.
ai_record_kinds <- c(setdiff(names(plan_kinds),"task"),"note","end_treatment")
ai_draft_fields <- c(list(
  performed_day=date_field,performed_clock=string_field(5,"Local HH:MM",pattern="^([01][0-9]|2[0-3]):[0-5][0-9]$"),
  note=note_fields$note,confluence_pct=confluence_field,medium=string_field(),washed=list(type="boolean")),
  suspension_reading[c("live_cells_ml","volume_per_vessel_ml")],
  counter_fields[c("count_mode","concentration","volume_ml","viability_pct")],
  list(harvested=c(int_field(),list(description="Number of source vessels harvested. One harvested dish means 1.")),outputs=array_field(schema_object(c(
    destination$properties[c("label","quantity","mode","dose")],
    list(vessel=string_field(description="Exact vessel name"),medium=string_field()))),max=12L)))
ai_form_tool <- define_tool("request_form",
  "Request one form. Open for explicit entry, offer for reports. Optional draft for Note, Observe, Feed (including a reading), single-source Passage or edits to Note/Observe/Feed. Never saves. Call alone.",
  list(operation=string_field(values=c(ai_record_kinds,"edit")),intent=string_field(values=c("open","offer")),
       group_label=string_field(description="Exact group label named by the user. Omit for the current group."),
       group_id=id_field,day=date_field,
       stock_label=string_field(200,"Exact frozen stock label for Thaw."),
       source=string_field(values=c("choose","stock","current_group","external"),
         description="Thaw only. Default to choose. Use current_group only for an explicit request for stock from this group."),
       record_kind=string_field(values=ai_record_kinds,description="Operation to edit."),
       latest=list(type="boolean",description="Edit only. True only if the user asked for the latest record."),
       event_id=id_field,draft=schema_object(ai_draft_fields),
       follow_up=string_field(400,"One short question for missing details in the user's language. Also offers Open form.")),c("operation","intent"))

ai_tools <- function() {
  help <- list(name="get_cultr_help",
    description="Read one Cultr Help topic for instructions and UI labels. No logbook data.",
    inputSchema=schema_object(list(topic=string_field(values=ai_values(ai_help_topics(),"title"))),"topic"))
  unname(lapply(c(read_catalog,list(ai_form_tool,help)),function(tool) {
    list(type="function",`function`=list(name=tool$name,description=tool$description,
                                        parameters=tool$inputSchema))
  }))
}

# References come from current group columns. A sample label, a proposed plan
# label or a withdrawn registration must never identify a different culture.
ai_group_references <- function(result,name,domain) {
  groups <- function(rows,id="id",label="label") {
    lapply(rows,function(row) {
      if (scalar_text(row[[id]]) && scalar_text(row[[label]]))
        list(group_id=row[[id]],label=row[[label]])
    })
  }
  refs <- switch(name,
    list_cultures=groups(result$cultures),
    search_records=if (domain!="voids") {
      label <- if (domain %in% c("samples","stocks")) "group_label" else "label"
      groups(result$records,"group_id",label)
    },
    get_reference_data=groups(result$frozen_stocks,"source_group_id","source_label"),
    get_culture_history=c(groups(result$events,"history_group_id","history_group_label"),
                          groups(result$events,"group_id","owner_label"),groups(result$parents)),
    get_review_snapshot=groups(result$groups %||% result$summary$groups))
  refs <- Filter(Negate(is.null),refs %||% list())
  unname(refs[!duplicated(ai_values(refs,"group_id"))])
}

ai_tool_result <- function(db,name,args,max_chars=8000L) {
  fail <- function(message,field=NULL) {
    error <- list(error=message)
    if (scalar_text(field) && grepl("^[a-z_]{1,48}$",field)) error$field <- field
    content <- json(error)
    if (nchar(content)>max_chars) content <- '{"error":"Narrow the request."}'
    if (nchar(content)>max_chars) content <- "{}"
    list(content=content,references=list(),incomplete=TRUE,field=error$field,error=message)
  }
  if (!ai_tool_allowed(name)) return(fail("Unknown read tool."))
  if (!is_object(args)) return(fail("Use a JSON object with unique argument names."))
  if (name=="get_cultr_help") {
    topics <- ai_help_topics()
    if (!identical(names(args),"topic") || !scalar_text(args$topic))
      return(fail("Provide only the Help topic title.","topic"))
    i <- match(args$topic,ai_values(topics,"title"))
    if (is.na(i)) return(fail("Choose a topic from the get_cultr_help list.","topic"))
    text <- trimws(ai_help_text(topics[[i]]$body))
    # sys.source can leave the UTF-8 Help text unmarked in the C locale.
    Encoding(text) <- "UTF-8"
    content <- json(list(topic=args$topic,text=text))
    if (nchar(content)>max_chars) return(fail("Not enough space for this Help topic."))
    return(list(content=content,references=list(),help_id=names(topics)[i],incomplete=FALSE,count=1L))
  }

  # Keep explicit projections exact. Only add defaults to omitted arguments.
  domain <- if (scalar_text(args[["domain"]])) normalize_text(args[["domain"]])
  if (!"fields" %in% names(args)) {
    if (name=="list_cultures")
      args$fields <- list("id","label","cell_line","culture_mode","passage","status","started_on","started_at")
    if (name=="search_records" && !is.null(domain) && domain %in% c("stocks","samples"))
      args$fields <- as.list(c("id",search_defaults[[domain]],"group_label"))
  }
  # A full page may have a successor unless the query targets a single ID.
  pages <- switch(name,
    list_cultures="cultures",
    get_culture_history="events",
    get_reference_data=c("cell_lines","vessels","frozen_stocks"))
  paged <- length(pages)>0L && !(name=="list_cultures" && !is.null(args[["group_id"]]))
  if (paged && !"limit" %in% names(args)) args$limit <- if (name=="list_cultures") 20L else 5L
  tryCatch({
    result <- dispatch_read_tool(db,name,args)
    sizes <- lengths(result[pages])
    if (paged && any(sizes==args$limit))
      result$possible_next_offset <- (args$offset %||% 0L)+args$limit
    # The export field guide is thousands of characters of static file documentation.
    result$guide <- NULL
    content <- json(result)
    if (nchar(content)>max_chars) {
      hint <- switch(name,
        list_cultures="Request fewer fields or a smaller limit.",
        get_culture_history="Use a smaller limit for history or list_cultures with group_id for the latest reading.",
        search_records="Try summary_only, fewer fields or a smaller limit.",
        get_review_snapshot="Try summary_only, fewer groups or a smaller limit.",
        "Use a smaller limit or search_records with selected fields.")
      return(fail(paste("Result too large.",hint)))
    }
    count <- if (length(sizes)) sum(sizes) else if (!is.null(result$records)) length(result$records)
      else result$total_records %||% result$summary$count
    list(content=content,references=ai_group_references(result,name,domain),incomplete=FALSE,count=count)
  },cultr_error=function(e) fail(e$message,e$field),
     error=function(e) fail("Could not read these records."))
}
