# Shared form controls. Vessel units come from the selected master record.
counting_volume_label <- "Volume taken for counting (µL)"
group_label_input <- function(id="label", title="Group label", base=NULL, reuse=NULL,value=NULL) {
  status <- paste0(id, "_status")
  div(class="group-label-field form-group shiny-input-container", `data-source-label`=base,
    div(class="label-heading",
      tags$label(class="control-label", id=paste0(id,"-label"), `for`=id, title),
      tags$button(type="button", class="group-link auto-label", title="Increment the final number or append -1", "Auto")),
    tags$input(type="text", class="form-control", id=id, value=value, maxlength=120, `aria-describedby`=status),
    tags$small(id=status, class="label-status", role="status", `aria-live`="polite"),
    if (!is.null(reuse)) conditionalPanel(sprintf("input.harvested === %d",reuse$quantity),
      tags$button(type="button",class="group-link reuse-label",`data-reuse-label`=reuse$label,"Use source label")))
}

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

cell_count <- function(value) {
  if (blank(value)) return("Unknown")
  tags$span(class="cell-count",`data-count`=json(value))
}
count_input <- function(id,label,value=NULL) {
  div(class="form-group shiny-input-container",
    tags$label(class="control-label",id=paste0(id,"-label"),`for`=id,label),
    tags$input(id=id,type="text",class="form-control cell-count",autocomplete="off",
      value=if (!is.null(value)) json(value)))
}

history_scope <- function(event, group) {
  if (event$kind == "observe")
    return(paste(gsub("_", " ", event$scope),
      if (!is.null(event$sampled_quantity)) paste0(" · ",event$sampled_quantity," sampled out of ",event$target_quantity)))
  ch <- event$details$changes
  if (event$kind == "correct") return(edit_labels[[ch$field]])
  if (event$kind %in% c("passage","seed_more","split_group")) {
    n <- length(event$details$children)
    return(paste(n,ngettext(n,"destination","destinations")))
  }
  if (event$kind=="identify") return("1 identified vessel")
  if (event$group_id != (event$history_group_id %||% group$id)) return("Related group")
  n <- event$details$changes$affected_units %||% event$target_quantity
  paste(n,unit_name(group$quantity_unit,n != 1))
}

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

time_choices <- function(choices) {
  times <- substr(names(choices),1,5)
  repeated <- duplicated(times) | duplicated(times, fromLast=TRUE)
  names(choices)[!repeated] <- times[!repeated]
  choices
}

performed_input <- function(zone, initial=NULL) {
  clock <- if (is.null(initial)) Sys.time() else as.POSIXct(initial,format="%Y-%m-%dT%H:%M:%SZ",tz="UTC")
  today <- format(clock, "%Y-%m-%d", tz=zone)
  choices <- quarter_hours(today, zone)
  tagList(selectInput("performed_mode", "Performed at",
    c("Now"="now","Choose date and time…"="pick"), selected=if (is.null(initial)) "now" else "pick",selectize=FALSE),
    conditionalPanel("input.performed_mode === 'pick'", class="wide-field",
      field_grid(dateInput("performed_day","Date",value=today,format="yyyy-mm-dd",autoclose=TRUE),
        selectInput("performed_slot","Time",time_choices(choices),
                    selected=time_slot(choices,initial,zone),selectize=FALSE))))
}

performed_value <- function(input, zone) {
  if (identical(input$performed_mode, "now")) return(utc_now())
  if (!identical(input$performed_mode, "pick") || blank(input$performed_day) ||
      blank(input$performed_slot) || !input$performed_slot %in% quarter_hours(input$performed_day, zone))
    invalid("occurred_at","Choose a date and a time on that date.")
  input$performed_slot
}
