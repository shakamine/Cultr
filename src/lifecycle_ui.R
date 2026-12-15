lifecycle_titles <- c(freeze = "Freeze", thaw = "Thaw", harvest_cells = "Harvest cells",
  harvest_supernatant = "Collect supernatant", end = "End", correct = "Record edit")

volume_in_unit <- function(ml,unit) {
  if (is.null(ml)) return(NA_real_)
  if (identical(unit,"uL")) ml_to_microliters(ml) else ml
}

volume_in_ml <- function(amount,unit) {
  if (identical(unit,"uL")) microliters_to_ml(amount) else amount
}

collection_volume <- function(record) {
  if (is.null(record$volume_ml)) return(NULL)
  unit <- record$display_volume_unit %||% "mL"
  paste(format(volume_in_unit(record$volume_ml,unit),scientific=FALSE,trim=TRUE),
        if (unit=="uL") "μL" else "mL")
}

collection_inputs <- function(prefix="",ml=NULL,unit="mL") {
  tagList(numericInput(paste0(prefix,"volume_ml"),"Collected volume (optional)",volume_in_unit(ml,unit),min=0,step="any"),
          selectInput(paste0(prefix,"volume_unit"),"Unit",c("mL"="mL","μL"="uL"),selected=unit,selectize=FALSE))
}

stock_input_value <- function(field,value) {
  if (blank(value)) return(NULL)
  if (field=="freezing_medium") return(checked_text(value,field,freezing_fields[[field]]$maxLength))
  if (field=="volume_per_vial_ml" && value<=0)
    input_error(field,"Enter a value greater than 0 or leave it blank.")
  value
}

edit_values <- function(input,zone,field) {
  req(field)
  if (field=="vial_contents") {
    values <- vial_values(input)
    return(if (length(values)) values else list(clear_value=TRUE))
  }
  key <- replacement_key(field)
  value <- switch(field, confluence_pct=input$replacement_pct,
    occurred_at=performed_value(input,zone), input[[paste0("edit_",field)]])
  if (field %in% names(freezing_fields)) value <- stock_input_value(field,value)
  if (blank(value)) return(list(clear_value=TRUE))
  if (field=="volume_ml")
    return(list(replacement_volume_ml=volume_in_ml(value,input$edit_volume_unit),
                replacement_volume_unit=input$edit_volume_unit))
  stats::setNames(list(value),key)
}

stock_names <- function(db,zone) {
  rows <- query(db,"SELECT s.id,s.label,e.occurred_at FROM frozen_stocks s JOIN events e ON e.id=s.freeze_event_id")
  unnamed <- is.na(rows$label)
  if (any(unnamed)) rows$label[unnamed] <- paste("Unlabeled",local_time(rows$occurred_at[unnamed],zone))
  duplicates <- duplicated(rows$label) | duplicated(rows$label,fromLast=TRUE)
  if (any(duplicates)) {
    width <- 8L
    while (anyDuplicated(substr(rows$id[duplicates],1,width))) width <- width+1L
    rows$label[duplicates] <- paste(rows$label[duplicates],substr(rows$id[duplicates],1,width),sep=" · ")
  }
  stats::setNames(rows$label,rows$id)
}

stock_display <- function(label, id, frozen_at=NULL,zone=display_zone()) {
  lookup <- getDefaultReactiveDomain()$userData$stock_names
  if (!is.null(id) && !is.null(lookup) && id %in% names(lookup())) return(unname(lookup()[id]))
  label %||% paste("Unlabeled",local_time(frozen_at,zone))
}

# Resolve current group labels for the visible page, including archived sources.
stock_pool_sources <- function(db,stocks) {
  ids <- lapply(stocks,`[[`,"freeze_event_id")
  rows <- query(db,"SELECT s.event_id,g.id,g.label FROM suspensions s
    JOIN suspension_sources ss ON ss.suspension_id=s.id
    JOIN culture_groups g ON g.id=ss.group_id
    WHERE s.event_id IN (SELECT value FROM json_each(?)) ORDER BY ss.rowid",json(ids))
  split(records(rows),rows$event_id)
}

stock_source <- function(stock,zone,sources=NULL) {
  day <- substr(local_time(stock$frozen_at,zone),1,10)
  link <- function(id,label) tags$button(type="button",class="group-link",`data-source-id`=id,label)
  # A correction to one parent can change the pool without changing the other parents.
  pooled <- length(sources)>1L
  tagList(
    if (pooled) div(lapply(seq_along(sources),function(i)
      tagList(if (i>1L) " + ",link(sources[[i]]$id,sources[[i]]$label))))
    else link(stock$source_group_id,stock$source_label),
    tags$span(title="Passage at freezing",paste(if (pooled) "Pooled ·" else "·",short_passage(stock))),
    tags$small("Frozen ",tags$time(datetime=day,date_with_weekday(day))))
}

vial_description <- function(record) {
  if (!is.null(record$cells_per_vial))
    return(tagList(cell_count(record$cells_per_vial)," cells per vial"))
  if (!is.null(record$wells_per_vial))
    return(paste0(record$wells_per_vial," well equivalents per vial at ",record$confluence_pct,"% confluence"))
  NULL
}

freezing_description <- function(stock,tag=p) {
  details <- c(if (!is.null(stock$freezing_medium)) paste("Freezing medium ·",stock$freezing_medium),
               if (!is.null(stock$volume_per_vial_ml)) paste(stock$volume_per_vial_ml,"mL per vial"))
  if (length(details)) tag(paste(details,collapse=" · "))
}

vial_count_summary <- function(kind,ch) {
  contents <- if (kind=="freeze") vial_description(ch) else if (!is.null(ch$cells_per_vial))
    tagList(cell_count(ch$cells_per_vial)," cells per vial (label)")
  # Prefer a count for the whole suspension. A partial reading may give only a concentration.
  labels <- c(live_cells=" live cells",total_cells=" total cells",
              live_cells_ml=" live cells/mL",total_cells_ml=" total cells/mL")
  for (key in names(labels)) {
    value <- ch$measurement$counts[[key]]
    if (!blank(value)) {
      when <- if (kind=="freeze") " at freezing" else " after thaw"
      return(tagList(if (!is.null(contents)) tagList(contents," · "),cell_count(value),paste0(labels[[key]],when)))
    }
  }
  contents
}

vial_count_details <- function(kind,ch,history) {
  summary <- if (!history) vial_count_summary(kind,ch)
  counts <- ch$measurement$counts
  input <- measurement_input(ch$measurement$input)
  tagList(
    if (!is.null(summary)) p(summary),
    if (!history && !is.null(input$consumed_ml))
      p(paste(ml_to_microliters(input$consumed_ml), "µL taken for counting")),
    if (!is.null(counts) || (history && length(input))) tags$details(class="extra-fields",
      tags$summary("Counter reading"),
      if (!is.null(counts)) cell_count_table(counts),
      if (history && length(input)) tagList(tags$strong("Entered values"),field_pairs(input))))
}

vial_inputs <- function(values=list()) {
  selected <- values$vial_mode %||% if (!is.null(values$cells_per_vial)) "cells" else if (!is.null(values$wells_per_vial)) "wells" else "unknown"
  pct <- numericInput("confluence_pct","Confluence (%)",values$confluence_pct %||% NA,min=0,max=100,step="any")
  tagList(
    wide_field(selectInput("vial_mode","Contents per vial",
      c("Unknown"="unknown","Cell count"="cells","Well equivalents and confluence"="wells"),selected=selected,selectize=FALSE)),
    conditionalPanel("input.vial_mode === 'cells'",class="wide-field",
      count_input("cells_per_vial","Cells per vial",values$cells_per_vial)),
    conditionalPanel("input.vial_mode === 'wells'",class="wide-field",
      field_grid(numericInput("wells_per_vial","Well equivalents per vial",values$wells_per_vial %||% NA,min=0,step="any"),
        htmltools::tagQuery(pct)$find("input")$addAttrs(placeholder="0–100")$allTags())))
}

vial_values <- function(input) {
  keys <- switch(input$vial_mode, cells="cells_per_vial",wells=c("wells_per_vial","confluence_pct"),character())
  values <- list()
  for (key in keys) {
    if (blank(input[[key]])) input_error(key,"Enter a value or choose Unknown under Contents per vial.")
    values[[key]] <- input[[key]]
  }
  values
}

frozen_destination_summary <- function(stock,at,zone,id=NULL) {
  contents <- vial_description(stock)
  tagList(p(tags$strong(culture_icon("freeze",inline=TRUE),"Freeze · "),
    stock_display(stock$label,id,at,zone)," · ",stock$vials,ngettext(stock$vials," vial"," vials"),
    if (!is.null(contents)) tagList(" · ",contents),
    if (!is.null(stock$storage_location)) paste(" ·",stock$storage_location)),
    freezing_description(stock))
}

stock_inputs <- function(stock=NULL,freezing_media=character()) {
  tagList(textInput("label","Frozen stock label (optional)",stock$label %||% ""),
    numericInput("vials","Vials frozen",stock$vials %||% 1L,min=1L,step=1L),
    wide_field(textInput("storage_location","Storage location (optional)",stock$storage_location %||% "")),
    medium_input(freezing_media,"freezing_medium","Freezing medium (optional)",stock$freezing_medium,"Recent freezing media"),
    numericInput("volume_per_vial_ml","Volume per vial (mL, optional)",stock$volume_per_vial_ml %||% NA,min=0,step="any"),
    vial_inputs(stock))
}

stock_values <- function(input) {
  stock <- vial_values(input)
  for (key in setdiff(names(stock_fields),names(vial_fields)))
    stock[[key]] <- stock_input_value(key,input[[key]])
  if (is.null(stock$vials)) invalid("vials","Enter the number of vials frozen.")
  stock
}

lifecycle_inputs <- function(kind, group, zone, presets=character(), freezing_media=character()) {
  units <- unit_name(group$quantity_unit, TRUE)
  quantity_label <- if (kind == "freeze") paste(tools::toTitleCase(units), "harvested for freezing") else paste("Number of", units)
  tagList(
    performed_input(zone),
    numericInput("quantity", paste0(quantity_label," (",group$quantity," available)"), if (kind == "end") group$quantity else 1L,
                 min = 1L, max = group$quantity, step = 1L),
    if (kind == "freeze") tagList(
      wide_field(actionLink("freeze_to_passage",tagList(culture_icon("passage")," Switch to Freeze & Passage"))),
      stock_inputs(freezing_media=freezing_media),counter_inputs(NULL,presets)),
    if (kind %in% harvest_kinds) tagList(
      wide_field(textInput("label","Sample label (optional)")),
      collection_inputs()),
    record_notes())
}

correction_line <- function(ch,zone) {
  show_value <- function(side) {
    value <- ch[[side]]
    if (ch$field %in% c("source_quantities","destination_quantities"))
      return(paste(vapply(seq_along(value),function(i) paste(ch$labels[[i]],value[[i]]$quantity),""),collapse=", "))
    if (ch$field=="vial_contents") return(vial_description(value) %||% "Unknown")
    change_display(ch,side,zone)
  }
  tagList(change_label(ch$field), " · ", show_value("previous"), " → ", show_value("replacement"))
}

lifecycle_summary <- function(kind, detail, unit="vessel", zone=display_zone(), history=FALSE) {
  ch <- detail$changes
  if (kind == "correct") {
    return(tagList(
      if (!is.null(ch$anchor)) p(paste("Starting group ·",ch$anchor)) else
        p(paste(c(title_for[[ch$target_kind]],if (!is.null(ch$target_at)) local_time(ch$target_at,zone)),collapse=" · ")),
      if (!history) p(correction_line(ch,zone)),
      impact_ui(ch$impact,show_ids=TRUE),
      if (!history && !is.null(ch$reason)) p(paste("Reason ·", ch$reason))))
  }
  if (kind == "thaw") {
    origin <- if (identical(ch$source_type, "external"))
      paste(c("External vials",ch$source,paste(ch$vials_used,"thawed")),collapse=" · ") else
      paste(stock_display(ch$stock_label, detail$operation$stock_id), "·", ch$vials_before, "vials before thaw →", ch$vials_after, "remaining")
    return(tagList(p(origin), p(paste(ch$destination, "·", ch$occupied_units,
      unit_name(ch$quantity_unit, ch$occupied_units != 1))),
      vial_count_details(kind,ch,history)))
  }
  if (kind == "freeze")
    return(tagList(p(paste(ch$source, "·", ch$affected_units, unit_name(unit, ch$affected_units != 1),
      "harvested for freezing ·", ch$quantity_after, "of", ch$quantity_before, "still active")),
      if (history && !is.null(ch$storage_location)) p(paste("Storage ·",ch$storage_location)),
      if (!history) p(paste(c(paste(ch$vials_frozen, ngettext(ch$vials_frozen,"vial frozen","vials frozen")),
        stock_display(ch$stock_label,detail$stock_id,detail$operation$occurred_at,zone),ch$storage_location),collapse=" · ")),
      freezing_description(ch),
      vial_count_details(kind,ch,history)))
  if (kind %in% harvest_kinds) {
    if (history) return(NULL)
    return(tagList(p(paste(c(ch$source,ch$sample,collection_volume(ch)),collapse=" · ")),
      if (kind=="harvest_cells") p(paste(ch$quantity_before,"→",ch$quantity_after,"active vessels"))))
  }
  p(paste(ch$source, "·", ch$quantity_before, "→", ch$quantity_after, "active vessels"))
}
