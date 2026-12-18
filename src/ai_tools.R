# Use the same argument schemas and validation as read-only MCP calls.
ai_tools <- function() {
  unname(lapply(read_catalog,function(tool) {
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
    list(content=content,references=list(),incomplete=TRUE,field=error$field)
  }
  if (!scalar_text(name) || !name %in% names(read_catalog)) return(fail("Unknown read tool."))
  if (!is_object(args)) return(fail("Use a JSON object with unique argument names."))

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
    list_cultures=if (is.null(args[["group_id"]])) "cultures",
    get_culture_history="events",
    get_reference_data=c("cell_lines","vessels","frozen_stocks"))
  if (length(pages) && !"limit" %in% names(args)) args$limit <- if (name=="list_cultures") 20L else 5L
  tryCatch({
    result <- dispatch_read_tool(db,name,args)
    if (length(pages) && any(lengths(result[pages])==args$limit))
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
    list(content=content,references=ai_group_references(result,name,domain),incomplete=FALSE)
  },cultr_error=function(e) fail(e$message,e$field),
     error=function(e) fail("Could not read these records."))
}
