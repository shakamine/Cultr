# Shared form controls. Vessel units come from the selected master record.
counting_volume_label <- "Volume taken for counting (µL)"
medium_input <- function(media,id="medium",label="Medium",value=NULL) {
  field <- textInput(id,label,value %||% "")
  if (!length(media)) return(field)
  htmltools::tagAppendChild(field,div(class="recent-media",role="group",`aria-label`="Recent media",
    lapply(media,function(name) tags$button(type="button",`aria-controls`=id,name))))
}

group_label_input <- function(id="label", title="Group label", base=NULL, value=NULL) {
  status <- paste0(id, "_status")
  div(class="group-label-field form-group shiny-input-container", `data-source-label`=base,
    div(class="label-heading",
      tags$label(class="control-label", id=paste0(id,"-label"), `for`=id, title),
      tags$span(class="label-suggestions")),
    tags$input(type="text", class="form-control", id=id, value=value, maxlength=120, `aria-describedby`=status),
    tags$small(id=status, class="label-status", role="status", `aria-live`="polite"))
}

confluence_slider <- function(id, label, recorded=NULL, optional=FALSE) {
  prompt <- if (optional) "—" else if (is.null(recorded)) "Choose a value" else paste0("Recorded ", recorded, "%")
  div(class=paste("form-group confluence-field",if (!optional) "wide-field"),
    div(class="confluence-heading",
      tags$label(class="control-label", `for`=id, label),
      tags$output(`for`=id, `aria-live`="polite", prompt),
      if (optional) tags$button(type="button",class="group-link confluence-clear",
        `aria-label`="Clear confluence",disabled=NA,"Clear"),
      tags$button(type="button",class="group-link confluence-toggle",`aria-controls`=id,"Enter number")),
    tags$input(type="range", id=id, class="confluence-slider", min=0, max=100, step=5,
      `data-recorded`=recorded, inputmode="decimal",
      value=if (is.null(recorded)) 50 else 5*round(recorded/5),
      `aria-valuetext`=if (optional) "Unset" else prompt))
}

important_omission <- function(op) {
  if (op$kind=="passage") {
    labels <- missing_seeding_amounts(op)
    if (length(labels)) return(list(title="Missing seeding amount",labels=labels,
                                    save="Save without seeding amount"))
  }
  if (op$kind=="freeze" && is.null(op$cells_per_vial) && is.null(op$wells_per_vial))
    return(list(title="Unknown contents per vial",save="Save with unknown contents"))
  NULL
}

show_review <- function(title, ..., omission=NULL,confirm=NULL,topic="preview") {
  insertUI(selector="#shiny-modal .modal-content", where="afterBegin",
    ui=div(id="record-review", role="region", `aria-labelledby`="review-title",
      div(class="modal-header", tags$h4(class="modal-title",id="review-title",tabindex="-1",help_title(title,topic))),
      div(class="modal-body",
        if (!is.null(omission)) div(class="important-omission",role="alert",
          tags$strong(icon("triangle-exclamation"),omission$title),
          if (length(omission$labels)) div(paste(omission$labels,collapse=", "))),
        ...),
      div(class="modal-footer",if (is.null(omission)) modalButton("Cancel"),
          actionButton("edit_record","Back to edit",class=if (!is.null(omission)) "btn-primary"),
          confirm %||% actionButton("commit",omission$save %||% "Save record",
                                   class=if (is.null(omission)) "btn-primary" else "btn-warning"))))
}
field_grid <- function(...) div(class="field-grid", ...)
wide_field <- function(...) div(class="wide-field", ...)
extra_fields <- function(title, ...) tags$details(class="extra-fields",
  tags$summary(title), field_grid(...))
operator_input <- function(label="Performed by",id="performed_by") {
  session <- getDefaultReactiveDomain()
  name <- if (!is.null(session)) isolate(session$input$operator_name)
  textInput(id,label,name %||% "")
}
record_notes <- function(...) tagList(wide_field(textAreaInput("note","Note",rows=2)),
  extra_fields("More options",...,operator_input()))

unit_name <- function(unit, plural=FALSE) {
  if (!plural) return(unit)
  switch(unit, dish="dishes", plate="plates", flask="flasks", "vessels")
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
  if (event$kind %in% branch_kinds) {
    n <- length(event$details$children)
    return(paste(n,ngettext(n,"destination","destinations")))
  }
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
  instants <- local_day_instants(day,zone,900L)
  stats::setNames(utc_now(instants), format(instants, "%H:%M %Z", tz=zone))
}

local_clock_choices <- function(day,zone) {
  instants <- local_day_instants(day,zone)
  time_choices(stats::setNames(utc_now(instants),format(instants,"%H:%M %Z",tz=zone)))
}

time_choices <- function(choices) {
  times <- substr(names(choices),1,5)
  repeated <- duplicated(times) | duplicated(times, fromLast=TRUE)
  names(choices)[!repeated] <- times[!repeated]
  choices
}

performed_clock <- function(day, zone, initial) {
  choices <- time_choices(quarter_hours(day,zone))
  if (is.null(initial)) {
    # Start near the current time, even when switching from date only.
    now <- Sys.time()
    clock <- now - as.numeric(now) %% 900
    text <- format(clock,"%H:%M %Z",tz=zone)
    if (!text %in% names(choices)) text <- substr(text,1,5)
  } else {
    # Keep the original minute and disambiguate a repeated local hour.
    minutes <- local_clock_choices(day,zone)
    text <- names(minutes)[match(initial,minutes)]
  }
  div(class="form-group shiny-input-container",
    tags$label(class="control-label",`for`="performed_clock","Time"),
    div(class="performed-clock",
      tags$input(id="performed_clock",type="text",class="form-control",value=text,
        placeholder="HH:MM",autocomplete="off",inputmode="numeric"),
      tags$select(id="performed_slot",class="form-control shiny-input-select",
        `aria-label`="Choose a time in 15-minute steps",title="Choose a time in 15-minute steps",
        lapply(seq_along(choices),function(i) tags$option(value=choices[[i]],
          selected=if (isTRUE(names(choices)[i]==text)) "selected",names(choices)[i])))))
}

calendar_input <- function(id,label,day) {
  # Keep the typed text on blur so it can be checked against the picked date.
  field <- dateInput(id,label,value=day,format="yyyy-mm-dd",autoclose=TRUE)
  htmltools::tagQuery(field)$find("input")$addAttrs(
    `data-date-force-parse`="false",required=NA,placeholder="YYYY-MM-DD")$allTags()
}

performed_input <- function(zone, initial=NULL,registration=FALSE,observation=FALSE) {
  unknown <- registration && is.null(initial)
  if (is.null(initial)) initial <- format(Sys.time(), "%Y-%m-%d", tz=zone)
  mode <- if (day_only(initial)) "day" else "pick"
  day <- if (mode=="day") initial else {
    clock <- as.POSIXct(initial,format="%Y-%m-%dT%H:%M:%SZ",tz="UTC")
    format(clock,"%Y-%m-%d",tz=zone)
  }
  date <- calendar_input("performed_day","Date",day)
  time <- performed_clock(day,zone,if (mode=="pick") initial)
  if (observation) return(wide_field(field_grid(date,
    tags$details(id="performed_mode",class="observation-time",open=if (mode=="pick") NA,
      tags$summary(tags$span(class="add-time","+ Time"),tags$span(class="remove-time","Remove time")),
      time))))
  tagList(selectInput("performed_mode", if (registration) "Culture start" else "Performed",
    c(if (registration) c("Unknown"="unknown"),"Date only"="day","Date and time"="pick","Now"="now"),
    selected=if (unknown) "unknown" else mode,selectize=FALSE),
    conditionalPanel("input.performed_mode === 'day' || input.performed_mode === 'pick'",class="wide-field",
      field_grid(date,conditionalPanel("input.performed_mode === 'pick'",time))))
}

performed_value <- function(input, zone) {
  if (identical(input$performed_mode, "now")) return(utc_minute(utc_now()))
  if (blank(input$performed_day)) invalid("occurred_at","Choose a date.")
  day <- calendar_date(as.character(input$performed_day),"occurred_at")
  if (identical(input$performed_mode,"day")) return(day)
  if (!identical(input$performed_mode,"pick")) invalid("occurred_at","Choose how to record the date.")
  if (blank(input$performed_clock)) invalid("occurred_at","Choose a time on the selected date.")
  clock <- normalize_text(input$performed_clock)
  clock <- sub("^([0-9]{1,2})([0-9]{2})$","\\1:\\2",clock)
  clock <- sub("^([0-9]):","0\\1:",clock)
  choices <- local_clock_choices(day,zone)
  if (clock %in% names(choices)) return(choices[[clock]])
  if (any(startsWith(names(choices),paste0(clock," "))))
    invalid("occurred_at","This time occurs twice. Choose or type the time with its zone abbreviation.")
  invalid("occurred_at","Enter a valid local time (HH:MM) or omit the time.")
}
