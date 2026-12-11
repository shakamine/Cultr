# Shared form controls. Vessel units come from the selected master record.
counting_volume_label <- "Volume taken for counting (µL)"
confluence_slider <- function(id, label, recorded=NULL) {
  prompt <- if (is.null(recorded)) "Choose a value" else paste0("Recorded ", recorded, "%")
  div(class="form-group confluence-field",
    tags$label(class="control-label", `for`=id, label),
    tags$output(`for`=id, prompt),
    tags$input(type="range", id=id, class="confluence-slider", min=0, max=100, step=5,
      value=if (is.null(recorded)) 50 else 5*round(recorded/5), `aria-valuetext`=prompt))
}

show_review <- function(title, ...) {
  insertUI(selector="#shiny-modal .modal-content", where="afterBegin",
    ui=div(id="record-review", role="region", `aria-labelledby`="review-title",
      div(class="modal-header", tags$h4(class="modal-title",id="review-title",tabindex="-1",title)),
      div(class="modal-body", ...),
      div(class="modal-footer", modalButton("Cancel"), actionButton("edit_record","Back to edit"),
          actionButton("commit","Save record",class="btn-primary"))))
}
field_grid <- function(...) div(class="field-grid", ...)
wide_field <- function(...) div(class="wide-field", ...)
extra_fields <- function(title, ...) tags$details(class="extra-fields",
  tags$summary(title), field_grid(...))
record_notes <- function() extra_fields("Operator and note",
  textInput("performed_by", "Performed by"), textAreaInput("note", "Note", rows=1))

unit_name <- function(unit, plural=FALSE) {
  if (!plural) return(unit)
  switch(unit, dish="dishes", well="wells", flask="flasks", "vessels")
}
unit_text <- function(unit, plural=FALSE) tags$span(class=if (plural) "unit-plural" else "unit-singular",
  unit_name(unit, plural))

vessel_picker <- function(id, vessels, label="Vessel", selected=NULL) {
  # Retain the actual unit alongside each option, including after a dynamic tab is added.
  tags$div(class="form-group shiny-input-container",
    tags$label(class="control-label", `for`=id, label),
    tags$select(id=id, class="form-control shiny-input-select vessel-picker",
      lapply(vessels, function(v) tags$option(value=v$id, `data-unit`=v$unit,
        selected=if (identical(v$id,selected)) "selected", v$name))))
}

vessel_quantity <- function(id, unit, value=1L) numericInput(id,
  tagList("Number of ", unit_text(unit, TRUE)), value, min=1L, step=1L)

# Build actual instants on this local day. DST gaps drop out and repeated times
# have distinct offsets, even when the browser uses a different time zone.
quarter_hours <- function(day, zone) {
  noon <- as.POSIXct(paste(day,"12:00"), format="%Y-%m-%d %H:%M", tz=zone)
  if (is.na(noon)) return(character())
  instants <- noon + seq(-86400, 86400, by=900)
  instants <- instants[format(instants, "%Y-%m-%d", tz=zone) == as.character(day)]
  stats::setNames(utc_now(instants), format(instants, "%H:%M %Z", tz=zone))
}

time_slot <- function(choices, previous, zone) {
  clock <- if (blank(previous)) Sys.time() else as.POSIXct(previous, format="%Y-%m-%dT%H:%M:%SZ", tz="UTC")
  if (is.na(clock)) clock <- Sys.time()
  clock <- as.POSIXct(floor(as.numeric(clock)/900)*900, origin="1970-01-01", tz="UTC")
  same_time <- which(names(choices) == format(clock,"%H:%M %Z",tz=zone))
  if (!length(same_time)) same_time <- which(substr(names(choices),1,5) == format(clock,"%H:%M",tz=zone))
  unname(choices[if (length(same_time)) same_time[1] else 1L])
}

performed_input <- function(zone) {
  today <- format(Sys.time(), "%Y-%m-%d", tz=zone)
  choices <- quarter_hours(today, zone)
  tagList(selectInput("performed_mode", "Performed at",
    c("Now"="now","Choose date and time…"="pick"), selectize=FALSE),
    conditionalPanel("input.performed_mode === 'pick'", class="wide-field",
      field_grid(dateInput("performed_day","Date",value=today,format="yyyy-mm-dd",autoclose=TRUE),
        selectInput("performed_slot",paste0("Time (",zone,")"),choices,
                    selected=time_slot(choices,NULL,zone),selectize=FALSE))))
}

performed_value <- function(input, zone) {
  if (identical(input$performed_mode, "now")) return(utc_now())
  if (!identical(input$performed_mode, "pick") || blank(input$performed_day) ||
      blank(input$performed_slot) || !input$performed_slot %in% quarter_hours(input$performed_day, zone))
    invalid("occurred_at","Choose a date and a time on that date.")
  input$performed_slot
}
