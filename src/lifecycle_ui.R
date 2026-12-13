lifecycle_titles <- c(freeze = "Freeze", thaw = "Thaw", harvest_cells = "Harvest cells",
  harvest_supernatant = "Collect supernatant", end = "End or dispose", correct = "Record edit")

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

correction_inputs <- function(target,zone) {
  fields <- target$fields
  choices <- stats::setNames(fields, edit_labels[fields])
  names(choices)[fields=="quantity"] <- if (target$kind %in% c("register_group","thaw")) "Initial vessel quantity" else "Affected vessel quantity"
  names(choices)[fields=="vials"] <- if (target$kind=="freeze") "Vials frozen" else "Vials thawed"
  tagList(
    selectInput("field","Field to edit",choices,selectize=FALSE),
    lapply(fields,function(field) {
      label <- names(choices)[fields==field]
      value <- target[[field]]
      id <- paste0("edit_",field)
      control <- switch(field,
        quantity=,vials=,sampled_quantity=numericInput(id,label,value %||% NA,min=1,step=1),
        passage=numericInput(id,"Passage number of this group",value %||% NA,min=0,step=1),
        source_quantities=,destination_quantities=field_grid(lapply(seq_along(value),function(i) {
          labels <- if (field=="source_quantities") target$source_labels else target$destination_labels
          numericInput(paste0(id,"_",i),labels[[i]],value[[i]]$quantity,min=1,step=1)
        })),
        note=textAreaInput("replacement_note","Revised note",value %||% ""),
        confluence_pct=confluence_slider("replacement_pct","Revised confluence (%)",value),
        occurred_at=field_grid(performed_input(zone,value)),
        value_basis=selectInput(id,label,c("Estimate"="estimate","Measured"="measured"),selected=value,selectize=FALSE),
        disposition=selectInput(id,label,c("Ended"="ended","Disposed"="disposed"),selected=value,selectize=FALSE),
        volume_ml=field_grid(collection_inputs("edit_",value,target$display_volume_unit)),
        sample_label=textInput(id,"Sample label (optional)",value %||% ""),
        vial_contents=field_grid(vial_inputs(value)),
        textInput(id,label,value %||% ""))
      conditionalPanel(sprintf("input.field === '%s'",field),control,class="wide-field")
    }),
    textInput("reason", "Reason for edit (optional)"), textInput("performed_by", "Edited by (optional)"))
}

edit_values <- function(input,zone,target,field) {
  req(field)
  if (field %in% c("source_quantities","destination_quantities"))
    return(list(replacement_quantities=lapply(seq_along(target[[field]]),function(i)
      list(quantity=input[[paste0("edit_",field,"_",i)]]))))
  if (field=="vial_contents") {
    values <- vial_values(input)
    return(if (length(values)) values else list(clear_value=TRUE))
  }
  key <- replacement_key(field)
  value <- switch(field, note=input$replacement_note, confluence_pct=input$replacement_pct,
    occurred_at=performed_value(input,zone), input[[paste0("edit_",field)]])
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

vial_description <- function(record) {
  if (!is.null(record$cells_per_vial))
    return(tagList(cell_count(record$cells_per_vial)," cells per vial"))
  if (!is.null(record$wells_per_vial))
    return(paste0(record$wells_per_vial," well equivalents per vial at ",record$confluence_pct,"% confluence"))
  NULL
}

vial_inputs <- function(values=list()) {
  selected <- if (!is.null(values$cells_per_vial)) "cells" else if (!is.null(values$wells_per_vial)) "wells" else "unknown"
  tagList(
    wide_field(selectInput("vial_mode","Contents per vial (optional)",
      c("Unknown"="unknown","Cell count"="cells","Well equivalents and confluence"="wells"),selected=selected,selectize=FALSE)),
    conditionalPanel("input.vial_mode === 'cells'",class="wide-field",
      count_input("cells_per_vial","Cells per vial",values$cells_per_vial)),
    conditionalPanel("input.vial_mode === 'wells'",class="wide-field",
      field_grid(numericInput("wells_per_vial","Well equivalents per vial",values$wells_per_vial %||% NA,min=0,step="any"),
        numericInput("confluence_pct","Confluence (%)",values$confluence_pct %||% NA,min=0,max=100,step="any"))))
}

vial_values <- function(input) {
  keys <- switch(input$vial_mode, cells="cells_per_vial",wells=c("wells_per_vial","confluence_pct"),character())
  values <- list()
  for (key in keys) {
    if (blank(input[[key]])) invalid(key,"Complete the selected vial contents or choose Unknown.")
    values[[key]] <- input[[key]]
  }
  values
}

lifecycle_inputs <- function(kind, group, zone) {
  units <- unit_name(group$quantity_unit, TRUE)
  quantity_label <- if (kind == "freeze") paste(tools::toTitleCase(units), "harvested for freezing") else paste("Number of", units)
  tagList(
    performed_input(zone),
    numericInput("quantity", quantity_label, if (kind == "end") group$quantity else 1L,
                 min = 1L, max = group$quantity, step = 1L),
    if (kind == "freeze") tagList(
      textInput("label", "Frozen stock label (optional)"), numericInput("vials", "Vials frozen", 1L, min = 1L, step = 1L),
      selectInput("tracking", "Vial tracking", c("Unidentified lot" = "group", "Individually labeled vial" = "individual")),
      textInput("storage_location", "Freezer / box location (optional)"),
      vial_inputs()),
    if (kind %in% harvest_kinds) tagList(
      wide_field(textInput("label","Sample label (optional)")),
      collection_inputs()),
    if (kind == "end") tagList(selectInput("disposition", "Disposition", c("Ended" = "ended", "Disposed" = "disposed"),selectize=FALSE),
      textInput("reason", "Reason for ending (optional)")),
    record_notes())
}

correction_line <- function(ch,zone) {
  show_value <- function(value,unit) {
    if (ch$field=="volume_ml")
      return(collection_volume(list(volume_ml=value,display_volume_unit=unit)) %||% "(empty)")
    if (ch$field %in% c("source_quantities","destination_quantities"))
      return(paste(vapply(seq_along(value),function(i) paste(ch$labels[[i]],value[[i]]$quantity),""),collapse=", "))
    if (ch$field=="vial_contents") return(vial_description(value) %||% "Unknown")
    if (ch$field=="occurred_at") {
      if (day_only(value)) return(value)
      instant <- as.POSIXct(value,format="%Y-%m-%dT%H:%M:%SZ",tz="UTC")
      return(format(instant,"%Y-%m-%d %H:%M %Z",tz=zone))
    }
    value %||% "(empty)"
  }
  tagList(edit_labels[[ch$field]], " · ", show_value(ch$previous,ch$previous_unit), " → ",
          show_value(ch$replacement,ch$replacement_unit))
}

lifecycle_summary <- function(kind, detail, unit="vessel", zone=display_zone(), history=FALSE) {
  ch <- detail$changes
  if (kind == "correct") {
    metric_value <- function(i,value) {
      if (i$metric=="Live cells per unit") return(cell_count(value))
      value %||% "Unknown"
    }
    return(tagList(
      if (!is.null(ch$anchor)) p(paste("Starting group ·",ch$anchor)) else
        p(paste(c(title_for[[ch$target_kind]],if (!is.null(ch$target_at)) local_time(ch$target_at,zone)),collapse=" · ")),
      if (!history) p(correction_line(ch,zone)),
      if (length(ch$impact)) data_table(c("Group","Field","Before","After"),lapply(ch$impact,function(i)
        tags$tr(tags$td(i$label,tags$small(substr(i$group_id,1,8))),tags$td(i$metric),
          tags$td(metric_value(i,i$previous)),tags$td(metric_value(i,i$replacement))))),
      if (!history && !is.null(ch$reason)) p(paste("Reason ·", ch$reason))))
  }
  if (kind == "thaw") {
    origin <- if (identical(ch$source_type, "external"))
      paste(c("External vials",ch$source,paste(ch$vials_used,"thawed")),collapse=" · ") else
      paste(stock_display(ch$stock_label, detail$operation$stock_id), "·", ch$vials_before, "vials before thaw →", ch$vials_after, "remaining")
    return(tagList(p(origin), p(paste(ch$destination, "·", ch$occupied_units,
      unit_name(ch$quantity_unit %||% "vessel", ch$occupied_units != 1)))))
  }
  if (kind == "freeze")
    return(tagList(p(paste(ch$source, "·", ch$affected_units, unit_name(unit, ch$affected_units != 1),
      "harvested for freezing ·", ch$quantity_after, "of", ch$quantity_before, "still active")),
      if (history && !is.null(ch$storage_location)) p(paste("Storage ·",ch$storage_location)),
      if (!history) p(paste(c(paste(ch$vials_frozen, ngettext(ch$vials_frozen,"vial frozen","vials frozen")),
        stock_display(ch$stock_label,detail$stock_id,detail$operation$occurred_at,zone),ch$storage_location),collapse=" · ")),
      if (!history && !is.null(vial_description(ch))) p(vial_description(ch))))
  if (kind %in% harvest_kinds) {
    if (history) return(NULL)
    return(tagList(p(paste(c(ch$source,ch$sample,collection_volume(ch)),collapse=" · ")),
      if (kind=="harvest_cells") p(paste(ch$quantity_before,"→",ch$quantity_after,"active vessels"))))
  }
  tagList(p(paste(ch$source, "·", ch$quantity_before, "→", ch$quantity_after, "active vessels")),
    if (kind == "end" && !history) p(paste(c(detail$operation$disposition,detail$operation$reason),collapse=" · ")))
}
