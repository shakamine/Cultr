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

# Keep every branch in reading order. The connectors are decorative and the
# summaries stay in the normal tab order even when the layout stacks.
review_flow <- function(source,outputs) {
  div(class="review-flow",
    div(class="review-origin",source),
    div(class="review-outputs",lapply(outputs,function(node) div(class="review-path",node))))
}

review_node <- function(summary,details=NULL,frozen=FALSE) {
  tags$section(class=if (frozen) "review-card flow-node frozen-node" else "review-card flow-node",
    if (is.null(details)) div(class="flow-summary",summary) else
      tags$details(tags$summary(class="flow-summary",summary),div(class="flow-details",details)))
}

review_heading <- function(label,passage,quantity=NULL,from=FALSE,frozen=FALSE) {
  div(class="review-card-head",
    div(class="flow-label",if (from) tags$small("From"),
        tags$strong(if (frozen) culture_icon("freeze",inline=TRUE),label),
        tags$small(class="flow-passage",paste0("P",passage %||% "?"))),
    quantity)
}

# A partial measurement may only have a concentration or suspension volume.
review_source <- function(summary,measurement,thaw=FALSE) {
  counts <- measurement$counts
  input <- measurement$input
  live <- !blank(counts$live_cells_ml)
  total <- if (live) counts[["live_cells"]] else counts[["total_cells"]]
  concentration <- if (live) counts$live_cells_ml else counts$total_cells_ml
  units <- if (live) "live cells" else "total cells"
  metric <- if (!blank(total))
    tagList(tags$small(if (thaw) "In suspension" else "Total source"),tags$b(cell_count(total)," ",units))
  else if (!blank(concentration)) tags$b(cell_count(concentration)," ",units,"/mL")
  else if (!is.null(input$volume_ml)) tagList(tags$small("Suspension"),tags$b(paste(input$volume_ml,"mL")))
  data <- if (!is.null(counts) || length(setdiff(names(input),"volume_ml"))) tagList(
    field_pairs(input,review_field_label),
    if (!is.null(counts)) cell_count_table(counts,source=!thaw))
  review_node(tagList(summary,if (!is.null(metric)) div(class="flow-total",metric)),data)
}

review_used <- function(label,group,used,left,rename=NULL,mode=NULL) {
  unit <- group$quantity_unit
  div(class="flow-source",
    review_heading(label,group[["passage"]],from=TRUE),
    if (!is.null(mode)) tags$small(culture_description(list(culture_mode=mode))),
    div(class="flow-balance",
        tags$span(paste("Used",if (left) paste(used,"of",used+left) else used,unit_name(unit,used+left!=1))),
        tags$span(if (!left) "Group ends" else tagList(paste(left,if (left==1L) "remains" else "remain"),
          if (!is.null(rename)) tagList(" as ",tags$b(rename$replacement))))))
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

review_stock <- function(stock,at,zone,culture_mode=stock$culture_mode,passage=NULL) {
  n <- stock$vials %||% stock$initial_vials
  label <- stock_display(stock$label,stock$id,at,zone)
  quantity <- review_quantity(n,"vial",paste(n,ngettext(n,"vial frozen","vials frozen")))
  location <- if (!is.null(stock$storage_location)) tags$small(culture_icon("location",inline=TRUE),stock$storage_location)
  if (!is.null(stock$remaining_vials)) {
    contents <- vial_description(stock)
    return(review_card(label,quantity,
      p(paste(stock$remaining_vials,"remaining · Frozen",local_time(at,zone))),
      if (!is.null(contents)) p(contents),
      if (identical(culture_mode,"suspension")) tags$small("Suspension culture at Freeze"),
      freezing_description(stock,tags$small),location))
  }

  amount <- list("Cells per vial"=if (!is.null(stock$cells_per_vial)) cell_count(stock$cells_per_vial),
    "Well equivalents per vial"=if (!is.null(stock$wells_per_vial))
      paste0(stock$wells_per_vial," at ",stock$confluence_pct,"% confluence"),
    "Volume per vial"=if (!is.null(stock$volume_per_vial_ml)) paste(stock$volume_per_vial_ml,"mL"))
  review_node(tagList(
    review_heading(label,passage,quantity,frozen=TRUE),
    review_metrics(amount)),
    tagList(tags$small(if (identical(culture_mode,"suspension")) "Suspension culture at Freeze" else "Adherent culture at Freeze"),
      if (!is.null(stock$freezing_medium)) tags$small(paste("Freezing medium ·",stock$freezing_medium)),
      location),frozen=TRUE)
}

review_conditions <- function(record) {
  review_metrics(list(Medium=record$medium,Location=record$location))
}

review_destination <- function(a,passage,starts,source_mode) {
  # Reuse History's formatting. A target already shown in the summary
  # does not need to appear again as a calculated value.
  fields <- allocation_values(a)
  label <- switch(a$mode,ratio="Split ratio",live_cells="Live cells",
                  live_cells_ml="Live cells/mL",live_cells_cm2="Live cells/cm²")
  headline <- fields[c("Requested dose","Volume to seed")]
  names(headline)[1] <- label
  if (is.null(a$dose)) headline[[1]] <- "Unknown"
  if (is.null(a$ml_per_unit)) headline[["Volume to seed"]] <- NULL
  extra <- fields[setdiff(names(fields),c("Requested dose","Volume to seed",label))]
  show_mode <- identical(a$culture_mode,"suspension") || !identical(a$culture_mode,source_mode)
  treatment <- destination_treatment(a)
  review_node(tagList(
    review_heading(a$label,passage,review_vessels(a$quantity,a$unit,a$vessel)),
    review_metrics(headline),
    if (show_mode) tags$small(culture_description(a)),
    continued_treatments_ui(starts,a$end_treatment_ids),
    if (!is.null(treatment)) p(treatment)),
    tagList(review_metrics(extra),if (!show_mode) tags$small(culture_description(a)),review_conditions(a)))
}

review_branch <- function(op,ch,group,zone=display_zone()) {
  if (op$kind=="split_group") {
    if (!length(ch$successors)) return(review_card(rename_summary(ch$rename),"Rename",
      p(review_vessels(ch$remaining,group$quantity_unit,group$vessel))))
    label <- if (is.null(ch$rename)) ch$source else rename_summary(ch$rename)
    source <- review_node(tagList(review_heading(label,group[["passage"]],from=TRUE),p(split_balance(ch))))
    return(review_flow(source,lapply(ch$successors,function(s) {
      vessel <- group$vessel %||% unit_name(group$quantity_unit,s$quantity!=1)
      review_node(review_heading(s$label,group[["passage"]],review_vessels(s$quantity,group$quantity_unit,vessel)))
    })))
  }
  separate <- has_treatment_ends(ch$allocations)
  starts <- treatment_display(ch$inherited_treatments,zone)
  mixed <- length(pool_mode_warning(ch$sources))>0L
  sources <- lapply(seq_along(ch$sources),function(i) {
    s <- ch$sources[[i]]
    review_used(s$label,group,s$harvested,s$remaining,if (i==1L) ch$rename,if (mixed) s$culture_mode)
  })
  outputs <- lapply(ch$allocations,function(a)
    review_destination(a,ch$destination_passage,if (separate) starts,if (!mixed) ch$sources[[1]]$culture_mode))
  if (!is.null(op$freeze))
    outputs[[length(outputs)+1L]] <- review_stock(op$freeze,op$occurred_at,zone,ch$stock_culture_mode,group[["passage"]])
  tagList(if (!separate) continued_treatments_ui(starts),
    review_flow(review_source(sources,ch$measurement),outputs))
}

review_lifecycle <- function(op,ch,group,values,zone) {
  if (op$kind=="freeze") {
    source <- review_used(ch$source,group,ch$affected_units,ch$quantity_after)
    stock <- review_stock(op,op$occurred_at,zone,ch$stock_culture_mode,group[["passage"]])
    return(review_flow(review_source(source,ch$measurement),list(stock)))
  }
  if (op$kind=="thaw") {
    managed <- !is.null(op$stock_id)
    source <- tagList(
      div(class="review-card-head",tags$strong(if (managed) stock_display(ch$stock_label,op$stock_id) else "External vials")),
      if (!is.null(ch$source)) tags$small(if (managed) paste("From",ch$source) else ch$source),
      review_metrics(list("Vials thawed"=review_quantity(ch$vials_used,"vial"),
        "Vials remaining"=if (managed) paste(ch$vials_after,"of",ch$vials_before),
        "Cells/vial (label)"=if (!is.null(ch$cells_per_vial)) cell_count(ch$cells_per_vial))))
    target <- review_node(tagList(
      review_heading(ch$destination,ch[["passage"]],review_vessels(ch$occupied_units,ch$quantity_unit,values$vessel)),
      p(values$cell_line),tags$small(culture_description(ch)),if (!is.null(op$treatment)) p(op$treatment)),
      review_conditions(op))
    return(review_flow(review_source(source,ch$measurement,thaw=TRUE),list(target)))
  }
  action <- switch(op$kind,end="Ended",harvest_supernatant="Sampled","Harvested")
  units <- paste(ch$affected_units,unit_name(group$quantity_unit,ch$affected_units!=1))
  balance <- if (op$kind!="harvest_supernatant") paste(ch$quantity_after,"of",ch$quantity_before)
  review_grid(
    review_card(ch$source,if (identical(ch$status_after,"ended")) "Group ends" else "Source",
      review_metrics(stats::setNames(list(review_quantity(ch$affected_units,group$quantity_unit,units),balance),
                                    c(action,"Still active"))),
      if (!is.null(op$reason)) p(paste("Reason ·",op$reason))),
    if (op$kind %in% harvest_kinds && (!is.null(ch$sample) || !is.null(ch$volume_ml)))
      review_card(ch$sample %||% "Sample",collection_volume(ch)))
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

  hidden <- c("kind","group_id","cell_line_id","vessel_id","occurred_at","performed_by","event_id","reference_id")
  values <- op[setdiff(names(op),hidden)]
  if (kind %in% c("register_group","thaw")) {
    line_id <- op$cell_line_id %||% ch$cell_line_id
    line <- Filter(function(x) x$id==line_id,masters$cell_lines)[[1]]
    vessel <- Filter(function(x) x$id==op$vessel_id,masters$vessels)[[1]]
    values <- c(list(cell_line=paste(c(line$name,line$clone),collapse=" / "),vessel=vessel$name),values)
  }
  context <- review_context(op$occurred_at,op$performed_by,zone)
  if (kind %in% c(branch_kinds,lifecycle_kinds)) return(tagList(context,
    if (kind %in% branch_kinds) review_branch(op,ch,f$group,zone)
    else review_lifecycle(op,ch,f$group,values,zone),
    if (!blank(op$note)) tags$details(class="extra-fields",tags$summary("Note"),p(op$note))))
  if (!is.null(values$started_at)) values$started_at <- local_time(values$started_at,zone,disambiguate=TRUE)
  if (!is.null(f$group)) values$revision <- draft$expected_revision
  tagList(context,field_pairs(values))
}

review_field_label <- function(key) {
  switch(key,volume_ml="Suspension (mL)",concentration="Cells/mL",consumed_ml="Taken for counting (mL)",
         uncorrected_dilution="Dilution factor",count_mode="Counter reading",change_label(key))
}

review_impact <- function(impact,zone,show_ids=FALSE) {
  if (length(impact)) tags$section(class="review-impact",tags$strong("Affected records"),
    impact_ui(impact,show_ids,zone))
}
