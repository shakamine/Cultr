# Shared form controls. Vessel units come from the selected master record.
counting_volume_label <- "Volume taken for counting (µL)"
medium_input <- function(media,id="medium",label="Medium",value=NULL,recent_label="Recent media") {
  field <- textInput(id,label,value %||% "")
  if (!length(media)) return(field)
  htmltools::tagAppendChild(field,div(class="recent-media",role="group",`aria-label`=recent_label,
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
      div(class="modal-footer",if (is.null(omission)) modalButton("Cancel"),
          actionButton("edit_record","Back to edit",class=if (!is.null(omission)) "btn-primary"),
          confirm %||% actionButton("commit",omission$save %||% "Save record",
                                   class=if (is.null(omission)) "btn-primary" else "btn-warning"))))
}
field_grid <- function(...) div(class="field-grid", ...)
thaw_label_input <- function(value) count_input("cells_per_vial","Cells per vial (label)",value)

counter_inputs <- function(op,presets,editing=FALSE,passage=FALSE) {
  volume <- numericInput("volume_ml","Cell suspension (mL, total)",op$volume_ml %||% NA,min=0,step="any")
  tagList(
    wide_field(radioButtons("count_mode","Counter reading",
      c("Uncounted"="", "Live"="live","Total"="total"),selected=op$count_mode %||% "",inline=TRUE)),
    if (passage) conditionalPanel("input.count_mode === ''",class="wide-field",
      extra_fields("More options",div(id="uncounted_volume",class="wide-field",volume))),
    conditionalPanel("input.count_mode === 'live' || input.count_mode === 'total'",class="wide-field",
      field_grid(count_input("concentration","Concentration (cells/mL)",op$concentration),
        numericInput("viability_pct","Viability (%)",op$viability_pct %||% NA,min=0,max=100),
        div(id="counted_volume",class="wide-field",if (!passage) volume),
        extra_fields("Counting details",
          div(class="wide-field preset-row",
            selectInput("counter_preset","Counting preset",choices=presets,selectize=FALSE),
            actionButton("apply_preset","Apply")),
          wide_field(numericInput("consumed_ul",counting_volume_label,ml_to_microliters(op$consumed_ml %||% NA),min=0,step="any"),
            tags$small(class="field-hint","Amount used up by the count.")),
          numericInput("uncorrected_dilution","Dilution multiplier to apply",
            if (editing && !is.null(op$count_mode)) op$uncorrected_dilution %||% NA else 1,min=1,step="any"),
          textInput("instrument","Counter or method",op$instrument %||% ""),
          wide_field(tags$small(class="field-hint","Use 1 if the counter already corrected the reading for dilution.")),
          div(class="wide-field preset-row",textInput("preset_name","New preset name"),
            actionButton("save_preset","Save preset")),
          wide_field(tags$small(class="field-hint","Saves the counting volume, multiplier and counter or method."))))))
}

counter_values <- function(input,passage=FALSE) {
  counted <- !blank(input$count_mode)
  keys <- if (counted) setdiff(names(counter_fields),"consumed_ml") else if (passage) "volume_ml"
  values <- object()
  for (key in keys) if (!blank(input[[key]])) values[[key]] <- input[[key]]
  if (counted && !blank(input$consumed_ul)) values$consumed_ml <- microliters_to_ml(input$consumed_ul)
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
record_notes <- function(...,draft=NULL) tagList(wide_field(textAreaInput("note","Note",draft$note %||% "",rows=2)),
  extra_fields("More options",...,if (is.null(draft)) operator_input() else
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
cell_density <- function(value) {
  if (blank(value)) return("Unknown")
  tagList(cell_count(value)," / cm²")
}
count_input <- function(id,label,value=NULL) {
  div(class="form-group shiny-input-container",
    tags$label(class="control-label",id=paste0(id,"-label"),`for`=id,label),
    tags$input(id=id,type="text",class="form-control cell-count",autocomplete="off",
      value=if (is.numeric(value)) json(value) else value))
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
