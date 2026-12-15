# Summarize the validated draft. Quantities and balances come from the same
# preview that will be committed, including pooled sources and combined records.
review_grid <- function(...) div(class="review-grid",...)

review_card <- function(title,detail=NULL,...) {
  tags$section(class="review-card",
    div(class="review-card-head",tags$strong(title),if (!is.null(detail)) tags$span(detail)),...)
}

review_metrics <- function(values) {
  values <- Filter(Negate(is.null),values)
  if (length(values)) tags$dl(class="review-metrics",lapply(names(values),function(key)
    div(tags$dt(key),tags$dd(values[[key]]))))
}

review_change <- function(label,before,after) {
  review_card(label,NULL,div(class="edit-comparison",
    div(tags$small("Before"),p(before)),div(tags$small("After"),p(after))))
}

review_context <- function(at,by,zone,kind=NULL) {
  if (!is.null(kind) || !is.null(at) || !blank(by)) div(class="review-context",
    if (!is.null(kind)) tags$span(culture_icon(kind,inline=TRUE),history_kind(kind)),
    if (!is.null(at)) tags$span(culture_icon("clock",inline=TRUE),tags$time(datetime=at,
      local_time(at,zone,disambiguate=TRUE))),
    if (!blank(by)) tags$span(culture_icon("operator",inline=TRUE),by))
}

review_count <- function(measurement) {
  input <- measurement$input
  counts <- measurement$counts
  if (is.null(counts) && is.null(input$volume_ml) && is.null(input$consumed_ml)) return(NULL)
  live <- !blank(counts$live_cells_ml)
  total <- if (live) counts$live_cells else counts$total_cells
  concentration <- if (live) counts$live_cells_ml else counts$total_cells_ml
  review_card(if (live) "Live cells" else if (!is.null(counts)) "Total cells" else "Suspension",
    if (!is.null(input$volume_ml)) paste(input$volume_ml,"mL"),
    review_metrics(list("In suspension"=if (!blank(total)) cell_count(total),
                        "Cells/mL"=if (!blank(concentration)) cell_count(concentration))),
    if (!is.null(input$consumed_ml))
      tags$small(paste(ml_to_microliters(input$consumed_ml),"µL taken for counting")),
    if (!is.null(counts)) tags$details(class="extra-fields",tags$summary("Counter reading"),cell_count_table(counts)))
}

review_stock <- function(stock,at,zone) {
  contents <- vial_description(stock)
  review_card(stock_display(stock$label,NULL,at,zone),
    paste(stock$vials,ngettext(stock$vials,"vial frozen","vials frozen")),
    if (!is.null(contents)) p(contents),
    freezing_description(stock, tags$small),
    if (!is.null(stock$storage_location)) tags$small(culture_icon("location",inline=TRUE),stock$storage_location))
}

review_branch <- function(kind,ch,group) {
  if (kind=="split_group") {
    successors <- lapply(ch$successors,function(s) {
      vessel <- group$vessel %||% unit_name(group$quantity_unit,s$quantity!=1)
      review_card(s$label,paste(s$quantity,"×",vessel))
    })
    return(tagList(review_card(ch$source,"Source",p(split_balance(ch))),review_grid(successors)))
  }
  tagList(
    review_grid(lapply(ch$sources,function(s) review_card(s$label,if (s$remaining) "Source" else "Group ends",
      review_metrics(list(Harvested=s$harvested,"Still in culture"=s$remaining)))),
      review_count(ch$measurement)),
    div(class="review-section",tags$strong("Destinations"),
        if (!is.null(ch$destination_passage)) tags$span(paste("Destination passage ·",ch$destination_passage))),
    review_grid(lapply(ch$allocations,function(a) {
      conditions <- c(a$medium,a$treatment,a$location)
      review_card(a$label,paste(a$quantity,"×",a$vessel),
        if (length(conditions)) tags$small(paste(conditions,collapse=" · ")),
        review_metrics(allocation_values(a)))
    })))
}

review_lifecycle <- function(op,ch,group,values,zone) {
  if (op$kind=="thaw") {
    managed <- !is.null(op$stock_id)
    return(review_grid(
      review_card(if (managed) stock_display(ch$stock_label,op$stock_id) else "External vials",
        if (managed) paste("From",ch$source) else ch$source,
        review_metrics(list("Vials thawed"=ch$vials_used,
          "Vials remaining"=if (managed) paste(ch$vials_after,"of",ch$vials_before),
          "Cells/vial (label)"=if (!is.null(ch$cells_per_vial)) cell_count(ch$cells_per_vial)))),
      review_card(ch$destination,"New culture",
        p(paste(ch$occupied_units,"×",values$vessel)),
        tags$small(paste(c(values$cell_line,if (!is.null(ch$passage)) short_passage(ch)),collapse=" · "))),
      review_count(ch$measurement)))
  }
  action <- switch(op$kind,end="Ended",harvest_supernatant="Sampled","Harvested")
  units <- paste(ch$affected_units,unit_name(group$quantity_unit,ch$affected_units!=1))
  balance <- if (op$kind!="harvest_supernatant") paste(ch$quantity_after,"of",ch$quantity_before)
  review_grid(
    review_card(ch$source,if (identical(ch$status_after,"ended")) "Group ends" else "Source",
      review_metrics(stats::setNames(list(units,balance),c(action,"Still active"))),
      if (!is.null(op$reason)) p(op$reason)),
    if (op$kind=="freeze") review_stock(op,op$occurred_at,zone),
    if (op$kind %in% harvest_kinds && (!is.null(ch$sample) || !is.null(ch$volume_ml)))
      review_card(ch$sample %||% "Sample",collection_volume(ch)),
    review_count(ch$measurement))
}

record_review_ui <- function(f,draft,zone,masters) {
  op <- draft$operation
  ch <- draft$changes
  kind <- f$kind
  if (kind %in% reference_edits) return(tagList(
    div(class="review-section",tags$strong(ch$previous$name),tags$span(paste("Linked groups ·",ch$groups))),
    review_grid(reference_diff(ch$previous,ch$replacement,function(label,before,after)
      review_change(tools::toTitleCase(label),before,after))),
    if (!is.null(op$reason)) p(paste("Reason ·",op$reason))))
  if (kind=="correct") return(tagList(
    div(class="review-section",tags$strong(ch$anchor %||% f$group$label),tags$span(op$performed_by)),
    review_change(change_label(ch$field),change_display(ch,"previous",zone),change_display(ch,"replacement",zone)),
    review_impact(ch$impact,zone,show_ids=TRUE),
    if (!is.null(ch$reason)) p(paste("Reason ·",ch$reason))))

  hidden <- c("kind","group_id","cell_line_id","vessel_id","outputs","freeze","additional_pooled_sources",
              "stock_id","event_id","consumed_ml","replacement_quantities","reference_id")
  values <- op[setdiff(names(op),hidden)]
  if (kind %in% harvest_kinds) {
    values$collected_volume <- collection_volume(values)
    values$volume_ml <- values$display_volume_unit <- NULL
  }
  if (kind %in% c("register_group","thaw")) {
    line_id <- op$cell_line_id %||% ch$cell_line_id
    line <- Filter(function(x) x$id==line_id,masters$cell_lines)[[1]]
    vessel <- Filter(function(x) x$id==op$vessel_id,masters$vessels)[[1]]
    values <- c(list(cell_line=paste(c(line$name,line$clone),collapse=" / "),vessel=vessel$name),values)
  }
  # Time and operator are always visible above the cards.
  values$occurred_at <- values$performed_by <- NULL
  if (!is.null(values$started_at)) values$started_at <- local_time(values$started_at,zone,disambiguate=TRUE)
  if (!is.null(f$group)) values$revision <- draft$expected_revision
  tagList(
    review_context(op$occurred_at,op$performed_by,zone),
    if (kind %in% branch_kinds) review_branch(kind,ch,f$group)
    else if (kind %in% lifecycle_kinds) review_lifecycle(op,ch,f$group,values,zone),
    if (!is.null(op$freeze)) review_stock(op$freeze,op$occurred_at,zone),
    if (kind %in% c(branch_kinds,lifecycle_kinds))
      tags$details(class="extra-fields",tags$summary("Entered values"),field_pairs(values,review_field_label))
    else field_pairs(values))
}

review_field_label <- function(key) {
  switch(key,volume_ml="Suspension (mL)",viability_pct="Viability (%)",concentration="Cells/mL",
         uncorrected_dilution="Dilution factor",count_mode="Counter reading",change_label(key))
}

review_impact <- function(impact,zone,show_ids=FALSE) {
  if (length(impact)) tags$section(class="review-impact",tags$strong("Affected records"),
    impact_ui(impact,show_ids,zone))
}
