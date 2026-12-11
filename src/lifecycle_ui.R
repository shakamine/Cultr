lifecycle_titles <- c(freeze = "Freeze", thaw = "Thaw", harvest_cells = "Harvest cells",
  harvest_supernatant = "Collect supernatant", end = "End or dispose", correct = "Correct record")

lifecycle_inputs <- function(kind, group, zone) {
  tagList(
    performed_input(zone),
    numericInput("quantity", paste("Number of", unit_name(group$quantity_unit,TRUE)), if (kind == "end") group$quantity else 1L,
                 min = 1L, max = group$quantity, step = 1L),
    if (kind == "freeze") tagList(
      textInput("label", "Frozen stock label"), numericInput("vials", "Vials frozen", 1L, min = 1L, step = 1L),
      selectInput("tracking", "Vial tracking", c("Unidentified lot" = "group", "Individually labeled vial" = "individual")),
      textInput("storage_location", "Freezer / box location")),
    if (kind %in% c("harvest_cells", "harvest_supernatant")) tagList(
      textInput("label", "Sample label"),
      numericInput("volume_ml", if (kind == "harvest_supernatant") "Collected volume (mL)" else "Collected volume (mL, optional)", NA, min = 0)),
    if (kind == "end") tagList(selectInput("disposition", "Disposition", c("Ended" = "ended", "Disposed" = "disposed")),
      textInput("reason", "Reason for ending")),
    record_notes())
}

lifecycle_summary <- function(kind, detail) {
  ch <- detail$changes
  if (kind == "correct")
    return(tagList(p(paste(gsub("_", " ", ch$field), "·", ch$previous %||% "(empty)", "→", ch$replacement)),
                   p(paste("Reason:", ch$reason))))
  if (kind == "thaw") {
    origin <- if (identical(ch$source_type, "external"))
      paste("External vials ·", ch$source, "·", ch$vials_used, "thawed") else
      paste(ch$stock_label, "·", ch$vials_before, "vials before thaw →", ch$vials_after, "remaining")
    return(tagList(p(origin), p(paste(ch$destination, "·", ch$occupied_units,
      unit_name(ch$quantity_unit %||% "vessel", ch$occupied_units != 1)))))
  }
  tagList(p(paste(ch$source, "·", ch$quantity_before, "→", ch$quantity_after, "active vessels")),
    if (kind == "freeze") p(paste(ch$vials_frozen, "vials ·", ch$stock_label, "·", ch$storage_location)),
    if (!is.null(ch$sample)) p(paste(ch$sample, if (!is.null(ch$volume_ml)) paste("·", ch$volume_ml, "mL"))),
    if (kind == "end") p(paste(detail$operation$disposition, "·", detail$operation$reason)))
}
