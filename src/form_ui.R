# Shared form controls. Vessel units come from the selected master record.
volume_per_vessel_input <- function(id="volume_per_vessel_ml",value=NULL) {
  field <- numericInput(id,"Volume per vessel (mL)",value %||% NA,min=0,step="any")
  htmltools::tagQuery(field)$find("input")$addAttrs(placeholder="Optional")$allTags()
}

culture_inputs <- function(prefix="",values=NULL,source=NULL) {
  mode <- paste0(prefix,"culture_mode")
  volume <- paste0(prefix,"volume_per_vessel_ml")
  default <- source$volume_per_vessel_ml
  div(class="wide-field culture-settings",
    `data-source-vessel`=source$vessel_id,`data-source-volume`=default,
    field_grid(
      checkboxInput(mode,"Suspension culture",identical(values$culture_mode,"suspension")),
      conditionalPanel(sprintf("input.%s === true",mode),
        volume_per_vessel_input(volume,values$volume_per_vessel_ml),
        if (!is.null(default)) tags$button(type="button",class="group-link use-source-volume",
          `aria-controls`=volume,hidden=NA,paste("Use source volume ·",default,"mL")))))
}

culture_values <- function(input,prefix="",inherit=FALSE,editing=FALSE) {
  checked <- input[[paste0(prefix,"culture_mode")]]
  if (is.null(checked)) return(object())
  suspension <- isTRUE(checked)
  settings <- list(culture_mode=if (suspension) "suspension" else "adherent")
  volume <- input[[paste0(prefix,"volume_per_vessel_ml")]]
  if (suspension && !blank(volume)) settings$volume_per_vessel_ml <- volume
  else if (editing) settings["volume_per_vessel_ml"] <- list(NULL)
  else if (suspension && inherit) settings$clear_volume_per_vessel_ml <- TRUE
  settings
}

registration_inputs <- function(unit,detail=NULL,prefix="") {
  mode <- paste0(prefix,"seed_mode")
  density <- !is.null(detail$seed_live_per_ml) || !is.null(detail$seed_live_per_cm2)
  wide_field(
    radioButtons(mode,"Initial seeding",c("Per vessel"="unit","Density"="density"),
                 selected=if (density) "density" else "unit",inline=TRUE),
    conditionalPanel(sprintf("input.%s === 'unit'",mode),
      count_input(if (prefix=="") "seed_live_per_unit" else "edit_initial",
                  tagList("Initial live cells per ",unit_text(unit)),detail$seed_live_per_unit)),
    conditionalPanel(sprintf("input.%s === 'density' && !input.%sculture_mode",mode,prefix),
      count_input(paste0(prefix,"seed_live_per_cm2"),"Initial live cells/cm²",detail$seed_live_per_cm2)),
    conditionalPanel(sprintf("input.%s === 'density' && input.%sculture_mode",mode,prefix),
      count_input(paste0(prefix,"seed_live_per_ml"),"Initial live cells/mL",detail$seed_live_per_ml)))
}

registration_key <- function(input,prefix="") {
  if (!identical(input[[paste0(prefix,"seed_mode")]],"density")) return("seed_live_per_unit")
  if (isTRUE(input[[paste0(prefix,"culture_mode")]])) "seed_live_per_ml" else "seed_live_per_cm2"
}

culture_description <- function(group) {
  if (!identical(group$culture_mode,"suspension")) return("Adherent")
  volume <- group$volume_per_vessel_ml
  if (is.null(volume)) return("Suspension")
  paste("Suspension ·",volume,"mL per vessel")
}

medium_input <- function(media,id="medium",label="Medium",value=NULL,recent_label="Medium suggestions") {
  field <- textInput(id,label,value %||% "")
  initial <- if (is.list(media)) head(media$default,3L) else media
  if (!length(initial)) return(field)
  if (is.list(media)) field <- htmltools::tagAppendAttributes(field,class="medium-field")
  htmltools::tagAppendChild(field,div(class="recent-media",role="group",`aria-label`=recent_label,
    `data-media-by-line`=if (is.list(media)) json(lapply(media,as.list)),
    lapply(initial,function(name) tags$button(type="button",`aria-controls`=id,name))))
}

group_label_input <- function(id="label", title="Group label", base=NULL, value=NULL,locked=FALSE,suggest=TRUE) {
  status <- paste0(id, "_status")
  div(class="group-label-field form-group shiny-input-container", `data-source-label`=base,
    div(class="label-heading",
      tags$label(class="control-label", id=paste0(id,"-label"), `for`=id, title),
      if (!locked && suggest) tags$span(class="label-suggestions")),
    tags$input(type="text", class="form-control", id=id, value=value, maxlength=120,
               readonly=if (locked) NA, `aria-describedby`=status),
    if (locked) tags$small("This label is part of a recorded name change."),
    tags$small(id=status, class="label-status", role="status", `aria-live`="polite"))
}

confluence_slider <- function(id, label, recorded=NULL, optional=FALSE) {
  div(class=paste("form-group confluence-field",if (!optional) "wide-field"),
    div(class="confluence-heading",
      tags$label(class="control-label", `for`=id, label),
      if (optional) tags$button(type="button",class="group-link confluence-clear",
        `aria-label`="Clear confluence",disabled=NA,"Clear")),
    div(class="confluence-inputs",
      tags$input(type="range", id=id, class="confluence-slider", min=0, max=100, step=5,
        value=if (is.null(recorded)) 50 else 5*round(recorded/5),
        `aria-valuetext`=if (is.null(recorded)) "Unset" else paste0(recorded,"%")),
      tags$label(class="confluence-value",
        tags$input(type="number", class="confluence-number", inputmode="decimal",
          `aria-label`=paste(label,"in percent"), min=0, max=100, step="any",
          required=if (!optional) NA, value=recorded, placeholder="—"), "%")))
}
important_omission <- function(op) {
  stock <- if (op$kind=="freeze") op else op$freeze
  unknown <- !is.null(stock) && is.null(stock$cells_per_vial) && is.null(stock$wells_per_vial)
  if (op$kind=="passage") {
    labels <- missing_seeding_amounts(op)
    if (length(labels) && unknown)
      return(list(title="Missing seeding amount and unknown contents per vial",labels=labels,save="Save anyway"))
    if (length(labels)) return(list(title="Missing seeding amount",labels=labels,
                                    save="Save without seeding amount"))
  }
  if (unknown)
    return(list(title="Unknown contents per vial",save="Save with unknown contents"))
  NULL
}

clear_record_error <- function() removeUI("#record-error",immediate=TRUE)

record_error <- function(e,review=FALSE) {
  clear_record_error()
  container <- if (review) "#record-review" else "#shiny-modal .modal-content"
  insertUI(selector=paste(container,"> .modal-footer"),where="beforeBegin",immediate=TRUE,
    ui=div(id="record-error",class="alert shiny-notification shiny-notification-error",role="alert",
      tags$button(type="button",class="close",`data-dismiss`="alert",`aria-label`="Dismiss error","×"),
      e$message))
  if (!review && scalar_text(e$field))
    getDefaultReactiveDomain()$sendCustomMessage("cultr-record-error",
      list(field=e$correction %||% e$field,destination=e$destination,source=e$source))
}

show_review <- function(title, ..., omission=NULL,confirm=NULL,topic="preview") {
  clear_record_error()
  insertUI(selector="#shiny-modal .modal-content", where="afterBegin",
    ui=div(id="record-review", role="region", `aria-labelledby`="review-title",
      div(class="modal-header", tags$h4(class="modal-title",id="review-title",tabindex="-1",help_title(title,topic))),
      div(class="modal-body",
        if (!is.null(omission)) div(class="important-omission",role="alert",
          tags$strong(icon("triangle-exclamation"),omission$title),
          if (length(omission$labels)) div(paste(omission$labels,collapse=", "))),
        ...),
      div(class="modal-footer",
          actionButton("edit_record","Back to edit",class=if (!is.null(omission)) "btn-primary"),
          confirm %||% actionButton("commit",omission$save %||% "Save record",
                                   class=if (is.null(omission)) "btn-primary" else "btn-warning"))))
}
field_grid <- function(...) div(class="field-grid", ...)
thaw_label_input <- function(value) count_input("cells_per_vial","Cells per vial (label)",value)

# Earlier records and MCP inputs can have a separate multiplier. Show the
# concentration used in the calculations, just as for a new reading.
counter_concentration <- function(op) {
  if (is.null(op$concentration) || is.null(op$uncorrected_dilution)) return(op$concentration)
  corrected_concentration(op$concentration,op$uncorrected_dilution)
}

counter_inputs <- function(op=NULL,passage=FALSE) {
  volume <- wide_field(numericInput("volume_ml","Cell suspension (mL, total)",op$volume_ml %||% NA,min=0,step="any"))
  tagList(
    wide_field(radioButtons("count_mode","Counter reading",
      c("Uncounted"="", "Live"="live","Total"="total"),selected=op$count_mode %||% "",inline=TRUE)),
    conditionalPanel("input.count_mode === 'live' || input.count_mode === 'total'",class="wide-field",
      field_grid(count_input("concentration","Concentration (cells/mL)",counter_concentration(op)),
        numericInput("viability_pct",edit_labels[["viability_pct"]],op$viability_pct %||% NA,min=0,max=100,step="any"),
        if (!passage) volume)),
    if (passage) volume)
}

counter_values <- function(input,passage=FALSE,original=NULL) {
  counted <- !blank(input$count_mode)
  keys <- if (counted) c("count_mode","concentration","volume_ml","viability_pct") else if (passage) "volume_ml"
  values <- object()
  for (key in keys) if (!blank(input[[key]])) values[[key]] <- input[[key]]
  if (passage && !counted && is.null(original$count_mode)) values$consumed_ml <- original$consumed_ml
  if (counted && !is.null(original)) {
    # Preserve recorded details on unrelated edits. A replacement concentration
    # is already the final value and must not be multiplied a second time.
    if (json(values$concentration)==json(counter_concentration(original))) {
      values$concentration <- original$concentration
      values$uncorrected_dilution <- original$uncorrected_dilution
    }
    values$instrument <- original$instrument
    values$consumed_ml <- original$consumed_ml
  }
  values
}

wide_field <- function(...) div(class="wide-field", ...)
extra_fields <- function(title, ...) tags$details(class="extra-fields",
  tags$summary(title), field_grid(...))
operator_input <- function(label="Performed by",id="performed_by") {
  session <- getDefaultReactiveDomain()
  name <- if (!is.null(session)) isolate(session$input$operator_name)
  textInput(id,label,name %||% "")
}
record_notes <- function(...,draft=NULL,options_title="More options") tagList(wide_field(textAreaInput("note","Note",draft$note %||% "",rows=2)),
  extra_fields(options_title,...,if (is.null(draft)) operator_input() else
    textInput("performed_by","Performed by",draft$performed_by %||% "")))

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
cell_density <- function(value,unit="cm²") {
  if (blank(value)) return("Unknown")
  tagList(cell_count(value),paste(" /",unit))
}
count_input <- function(id,label,value=NULL) {
  div(class="form-group shiny-input-container",
    tags$label(class="control-label",id=paste0(id,"-label"),`for`=id,label),
    tags$input(id=id,type="text",class="form-control cell-count",autocomplete="off",
      value=if (is.numeric(value)) json(value) else value))
}

# Choose the display from the recorded metric, including after a mode change.
observation_reading <- function(pct,live) {
  if (!is.null(live)) tagList(cell_count(live)," ",tags$span(class="reading-unit","live cells/mL")) else paste0(pct,"%")
}

observation_viability_input <- function(id="viability_pct",value=NULL) {
  field <- numericInput(id,edit_labels[["viability_pct"]],value %||% NA,min=0,max=100,step="any")
  htmltools::tagQuery(field)$find("input")$addAttrs(placeholder="Optional")$allTags()
}

suspension_inputs <- function(volume=NULL) {
  div(class="suspension-reading wide-field",
    field_grid(count_input("live_cells_ml","Live cells/mL"),
               volume_per_vessel_input(value=volume),
               observation_viability_input()))
}

history_scope <- function(event, group) {
  if (event$kind %in% branch_kinds) {
    if (is_rename_only(event$details)) {
      n <- event$details$changes$remaining
      return(paste(n,unit_name(group$quantity_unit,n!=1L)))
    }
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

quantity_input <- function(id,label,value,maximum=NULL,row_id=NULL) {
  if (is.null(maximum)) return(numericInput(id,label,value,min=1L,step=1L))
  maximum <- as.integer(maximum)
  limit <- paste0(id,"-limit")
  heading <- paste0(id,"-label")
  div(id=row_id,class="form-group shiny-input-container",
    tags$label(class="control-label",id=heading,`for`=id,label),
    div(class="limited-quantity",
      tags$input(type="number",class="form-control",id=id,value=if (!blank(value)) value,
        min=1L,max=maximum,step=1L,`aria-describedby`=limit),
      tags$button(type="button",class="quantity-max",id=limit,`aria-controls`=id,
        `aria-describedby`=heading,paste("Max",maximum))))
}

vessel_quantity <- function(id, unit, value=1L, maximum=NULL) quantity_input(id,
  tagList("Number of ", unit_text(unit, TRUE)), value, maximum)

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

performed_clock <- function(day, zone, text=NULL) {
  choices <- time_choices(quarter_hours(day,zone))
  if (is.null(text)) {
    # Start near the current time, even when switching from date only.
    now <- Sys.time()
    clock <- now - as.numeric(now) %% 900
    text <- format(clock,"%H:%M %Z",tz=zone)
    if (!text %in% names(choices)) text <- substr(text,1,5)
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

performed_input <- function(zone, initial=NULL, registration=FALSE) {
  unknown <- registration && is.null(initial)
  session <- getDefaultReactiveDomain()
  previous <- if (!registration && is.null(initial)) session$userData$last_record_day
  if (is.null(initial)) initial <- format(Sys.time(), "%Y-%m-%d", tz=zone)
  timed <- !day_only(initial)
  shown <- local_time(initial,zone,disambiguate=TRUE)
  day <- substr(shown,1,10)
  date <- calendar_input("performed_day","Date",day)
  if (!is.null(previous) && previous!=day)
    date <- htmltools::tagAppendChild(date,tags$button(type="button",class="group-link previous-day",
      `data-performed-day`=previous,paste("Use",date_with_weekday(previous))))
  time <- performed_clock(day,zone,if (timed) substring(shown,12))
  fields <- field_grid(date,
    tags$details(id="performed_mode",class="optional-time",open=if (timed) NA,
      tags$summary(tags$span(class="add-time","+ Time"),tags$span(class="remove-time","Remove time")),
      time))
  if (!registration) return(wide_field(fields))
  tagList(div(class="start-unknown",checkboxInput("start_unknown","Start date unknown",unknown)),
          conditionalPanel("!input.start_unknown",class="wide-field",fields))
}

performed_value <- function(input, zone) {
  if (blank(input$performed_day)) invalid("occurred_at","Choose a date.")
  day <- calendar_date(as.character(input$performed_day),"occurred_at")
  if (identical(input$performed_mode,"day")) return(day)
  if (!identical(input$performed_mode,"pick")) invalid("occurred_at","Check the date and time.")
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
