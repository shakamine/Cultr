# Summarize the validated draft. Quantities and balances come from the same
# preview that will be committed, including pooled sources and combined records.
review_grid <- function(...) div(class="review-grid",...)

# Keep the exact text for reading and copying. At most nine icons are
# needed for the units left after grouping complete tens.
review_quantity <- function(n,unit,text=n) {
  if (is.null(unit) || is.null(n) || n<1) return(text)
  icon <- culture_icon(unit)
  if (is.null(icon)) return(text)
  tens <- n - n%%10L
  rest <- n%%10L
  marks <- tags$span(class="quantity-marks",`aria-hidden`="true",
    if (tens) tags$span(class="quantity-bundle",`data-count`=tens,icon),
    if (rest) tags$span(class=if (rest>4L) "quantity-units many" else "quantity-units",
      `data-count`=rest,rep(list(icon),rest)))
  tags$span(class="review-quantity",marks,tags$span(text))
}

review_vessels <- function(n,unit,vessel) review_quantity(n,unit,paste(n,"×",vessel))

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

review_count <- function(measurement,source=FALSE) {
  input <- measurement$input
  counts <- measurement$counts
  if (is.null(counts) && is.null(input$volume_ml) && is.null(input$consumed_ml)) return(NULL)
  live <- !blank(counts$live_cells_ml)
  total <- if (live) counts$live_cells else counts$total_cells
  concentration <- if (live) counts$live_cells_ml else counts$total_cells_ml
  metrics <- list("In suspension"=if (!blank(total)) cell_count(total),
                  "Cells/mL"=if (!blank(concentration)) cell_count(concentration))
  if (source) names(metrics)[1] <- "Total source"
  review_card(if (live) "Live cells" else if (!is.null(counts)) "Total cells" else "Suspension",
    if (!is.null(input$volume_ml)) paste(input$volume_ml,"mL"),
    review_metrics(metrics),
    if (!is.null(input$consumed_ml))
      tags$small(paste(ml_to_microliters(input$consumed_ml),"µL taken for counting")),
    if (!is.null(counts)) tags$details(class="extra-fields",tags$summary("Counter reading"),cell_count_table(counts,source)))
}

review_observation <- function(op,n) {
  if (is.null(op$live_cells_ml))
    return(review_card("Observation",paste0(op$confluence_pct,"% confluence")))
  volume <- op$volume_per_vessel_ml
  total <- if (!is.null(volume)) as.double(op$live_cells_ml) * volume * n
  review_card("Observation",observation_reading(NULL,op$live_cells_ml),
    review_metrics(list("Volume per vessel"=if (is.null(volume)) "Unknown" else paste(volume,"mL"),
                        "Total live cells"=cell_count(total),
                        Viability=if (!is.null(op$viability_pct)) paste0(op$viability_pct,"%"))))
}

review_stock <- function(stock,at,zone,culture_mode=stock$culture_mode) {
  contents <- vial_description(stock)
  n <- stock$vials %||% stock$initial_vials
  review_card(stock_display(stock$label,stock$id,at,zone),
    review_quantity(n,"vial",paste(n,ngettext(n,"vial frozen","vials frozen"))),
    if (!is.null(stock$remaining_vials)) p(paste(stock$remaining_vials,"remaining · Frozen",local_time(at,zone))),
    if (!is.null(contents)) p(contents),
    if (identical(culture_mode,"suspension")) tags$small("Suspension culture at Freeze"),
    freezing_description(stock, tags$small),
    if (!is.null(stock$storage_location)) tags$small(culture_icon("location",inline=TRUE),stock$storage_location))
}

review_branch <- function(kind,ch,group,zone=display_zone()) {
  if (kind=="split_group") {
    successors <- lapply(ch$successors,function(s) {
      vessel <- group$vessel %||% unit_name(group$quantity_unit,s$quantity!=1)
      review_card(s$label,review_vessels(s$quantity,group$quantity_unit,vessel))
    })
    source <- if (is.null(ch$rename)) review_card(ch$source,"Source",p(split_balance(ch))) else
      review_card(rename_summary(ch$rename),"Rename",
        p(if (length(successors)) split_balance(ch) else
          review_vessels(ch$remaining,group$quantity_unit,group$vessel)))
    return(tagList(source,if (length(successors)) review_grid(successors)))
  }
  separate <- has_treatment_ends(ch$allocations)
  starts <- treatment_display(ch$inherited_treatments,zone)
  tagList(
    review_grid(lapply(seq_along(ch$sources),function(i) {
      s <- ch$sources[[i]]
      renamed <- i==1L && !is.null(ch$rename)
      review_card(if (renamed) rename_summary(ch$rename) else s$label,
        if (renamed) "Remaining group renamed" else if (s$remaining) "Source" else "Group ends",
        review_metrics(list(Harvested=review_quantity(s$harvested,group$quantity_unit),"Still in culture"=s$remaining)))
    }),
      review_count(ch$measurement,source=TRUE)),
    div(class="review-section",tags$strong("Destinations"),
        if (!is.null(ch$destination_passage)) tags$span(paste("Destination passage ·",ch$destination_passage))),
    if (!separate) continued_treatments_ui(starts),
    review_grid(lapply(ch$allocations,function(a) {
      conditions <- destination_conditions(a)
      review_card(a$label,review_vessels(a$quantity,a$unit,a$vessel),
        if (nzchar(conditions)) tags$small(conditions),
        if (separate) continued_treatments_ui(starts,a$end_treatment_ids),
        review_metrics(allocation_values(a)))
    })))
}

review_lifecycle <- function(op,ch,group,values,zone) {
  if (op$kind=="thaw") {
    managed <- !is.null(op$stock_id)
    return(review_grid(
      review_card(if (managed) stock_display(ch$stock_label,op$stock_id) else "External vials",
        if (managed) paste("From",ch$source) else ch$source,
        review_metrics(list("Vials thawed"=review_quantity(ch$vials_used,"vial"),
          "Vials remaining"=if (managed) paste(ch$vials_after,"of",ch$vials_before),
          "Cells/vial (label)"=if (!is.null(ch$cells_per_vial)) cell_count(ch$cells_per_vial)))),
      review_card(ch$destination,review_vessels(ch$occupied_units,ch$quantity_unit,values$vessel),
        p("New culture · ",culture_description(ch)),
        tags$small(paste(c(values$cell_line,if (!is.null(ch$passage)) short_passage(ch)),collapse=" · "))),
      review_count(ch$measurement)))
  }
  action <- switch(op$kind,end="Ended",harvest_supernatant="Sampled","Harvested")
  units <- paste(ch$affected_units,unit_name(group$quantity_unit,ch$affected_units!=1))
  balance <- if (op$kind!="harvest_supernatant") paste(ch$quantity_after,"of",ch$quantity_before)
  review_grid(
    review_card(ch$source,if (identical(ch$status_after,"ended")) "Group ends" else "Source",
      review_metrics(stats::setNames(list(review_quantity(ch$affected_units,group$quantity_unit,units),balance),
                                    c(action,"Still active"))),
      if (!is.null(op$reason)) p(op$reason)),
    if (op$kind=="freeze") review_stock(op,op$occurred_at,zone,ch$stock_culture_mode),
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
    edit_diff(list(ch),zone,f),
    review_impact(ch$impact,zone,show_ids=TRUE),
    if (!is.null(ch$reason)) p(paste("Reason ·",ch$reason))))

  hidden <- c("kind","group_id","cell_line_id","vessel_id","outputs","retained_label","freeze","additional_pooled_sources",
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
    if (kind %in% branch_kinds) review_branch(kind,ch,f$group,zone)
    else if (kind %in% lifecycle_kinds) review_lifecycle(op,ch,f$group,values,zone),
    if (!is.null(op$freeze)) review_stock(op$freeze,op$occurred_at,zone,ch$stock_culture_mode),
    if (kind %in% c(branch_kinds,lifecycle_kinds))
      tags$details(class="extra-fields",tags$summary("Entered values"),field_pairs(values,review_field_label))
    else field_pairs(values))
}

review_field_label <- function(key) {
  switch(key,volume_ml="Suspension (mL)",concentration="Cells/mL",
         uncorrected_dilution="Dilution factor",count_mode="Counter reading",change_label(key))
}

review_impact <- function(impact,zone,show_ids=FALSE) {
  if (length(impact)) tags$section(class="review-impact",tags$strong("Affected records"),
    impact_ui(impact,show_ids,zone))
}
