has_planned_entries <- function(item) !is.null(item$amounts) || length(item$destinations)>0L

record_plan_date <- function(class,item=NULL) {
  div(class=paste("record-plan-date",class),hidden=NA,`data-day`=item$day,`data-time`=item$time,
      `data-detail`=if (!has_planned_entries(item)) item$plan_name,
      tags$span(tags$strong(),tags$span()),
      tags$button(type="button",class="group-link",`data-performed-day`="","Use date"))
}

passage_date <- function(performed,scheduled) {
  div(class="passage-date wide-field",performed,
      if (!is.null(scheduled)) record_plan_date("plan-date-hint",scheduled))
}

planned_date_hint <- function(scheduled) {
  day <- scheduled$day
  if (is.null(day)) return(NULL)
  div(class="wide-field plan-date-hint",
      tags$span("Planned ",tags$strong(date_with_weekday(day)),scheduled$time),
      tags$span("Performed ",tags$strong(class="plan-performed-day")),
      tags$button(type="button",class="group-link",`data-performed-day`=day,"Use planned date"))
}

# Offer a transfer only for the requested item or exact group and operation.
# The ordinary Preview/Save path still validates the record and confirms the link.
plan_record_bar <- function(db,f,scheduled) {
  if (!f$kind %in% names(plan_amount_fields)) return(NULL)
  if (f$kind=="split_group" && f$group$quantity==1L) return(NULL)
  if (!is.null(scheduled)) {
    if (!has_planned_entries(scheduled)) return(NULL)
    items <- list(scheduled)
  } else {
    items <- plan_records(query(db,paste(plan_select,
      "WHERE i.status='pending' AND i.kind=? AND i.group_id IS ? AND i.planned_id IS NULL
       AND (i.amounts_json IS NOT NULL OR EXISTS (SELECT 1 FROM plan_destinations d WHERE d.item_id=i.id)) ORDER BY i.day IS NULL,i.day,i.time,i.rowid"),
      f$kind,f$group$id))
  }
  if (!length(items)) return(NULL)
  single <- length(items)==1L
  labels <- if (single && f$kind=="passage") {
    item <- items[[1]]
    when <- if (is.null(scheduled)) {
      day <- if (is.null(item$day)) "Date open" else date_with_weekday(item$day)
      paste(c(day,item$time),collapse=" ")
    }
    paste(c(when,if (item$kind=="freeze") "Freeze",item$plan_name),collapse=" · ")
  } else plan_link_labels(items)
  keys <- vapply(items,function(i) paste(i$id,i$revision,sep=":"),"")
  tags$div(class="wide-field plan-transfer",
    div(class="plan-transfer-detail",
        if (single) tagList(
          if (nzchar(labels[[1]])) tags$strong(labels[[1]]),
          # Keep the same Shiny value and revision check as the multi-item picker.
          tags$input(id="planned_choice",type="text",hidden=NA,readonly=NA,value=keys[[1]])
        ) else selectInput("planned_choice","Planned entries",choices=stats::setNames(keys,labels),
                           selected=keys[1],selectize=FALSE,width="100%"),
        tags$span(class="plan-transfer-summary")),
    actionButton("use_planned","As planned",title="Copy planned entries into this record"))
}

record_amount_item <- function(db,key,f) {
  if (!scalar_text(key)) invalid("Schedule","Choose a schedule item.")
  parts <- strsplit(key,":",fixed=TRUE)[[1]]
  if (length(parts)!=2L) invalid("Schedule","Reopen the schedule item.")
  i <- plan_item(db,parts[1])
  plan_validate_revision(i,as.integer(parts[2]))
  if (i$status!="pending") invalid("Schedule","Only pending items can supply planned entries. Reopen the record to choose another item.")
  if (!has_planned_entries(i)) invalid("Schedule","This item has no planned entries to copy.")
  if (!is.null(i$planned_id) || (i$kind!=f$kind && !(isTRUE(f$freeze_plan) && i$kind=="freeze")) ||
      !identical(i$group_id,f$group$id))
    invalid("Schedule","The scheduled operation or group differs from this record. Reopen the record to choose a matching item.")
  i
}

# Reserve matching tabs before filling blanks. An unmatched name needs a new
# tab (NA) if the operator has already named all the remaining destinations.
plan_destination_tabs <- function(ids,actual,labels) {
  actual <- label_keys(actual)
  labels <- label_keys(labels)
  named <- nzchar(labels)
  mapped <- rep(NA_integer_,length(labels))
  mapped[named] <- ids[match(labels[named],actual)]
  missing <- which(named & is.na(mapped))
  mapped[missing] <- ids[!nzchar(actual)][seq_along(missing)]
  # Unnamed plans follow the remaining tabs in order, including any labels
  # the operator entered when recording the passage.
  unnamed <- which(!named)
  mapped[unnamed] <- setdiff(ids,mapped)[seq_along(unnamed)]
  if (length(ids)+sum(is.na(mapped))>50L)
    invalid("Destination","Copying the plan would exceed 50 destinations. Match or remove extra tabs first.")
  mapped
}

# Only fields present in the schedule are copied. In particular, no measured
# values, timestamps, labels or comments are replaced.
apply_record_amounts <- function(session,input,item,ids,add_destination,freeze_plan=FALSE) {
  a <- item$amounts
  if (item$kind %in% plan_starts && length(item$destinations)) {
    label <- item$destinations[[1]]$label
    if (blank(input$label) && !blank(label)) updateTextInput(session,"label",value=label)
    item$destinations <- NULL
  }
  if (length(item$destinations)) {
    actual <- vapply(ids,function(id) input[[paste0("dest_",id,"_label")]] %||% "","")
    labels <- vapply(item$destinations,`[[`,"","label")
    ids <- plan_destination_tabs(ids,actual,labels)
  }
  if (freeze_plan) {
    updateCheckboxInput(session,"include_freeze",value=TRUE)
    a$harvested <- a$quantity
    a$quantity <- NULL
  }
  number <- function(key,value) {
    if (!is.null(value)) updateNumericInput(session,key,value=value)
  }
  choice <- function(key,value) {
    if (!is.null(value)) updateSelectInput(session,key,selected=value)
  }
  treatment <- function(values,prefix="") {
    if (is.null(values$treatment)) return()
    updateTextInput(session,paste0(prefix,"treatment"),value=values$treatment)
    updateCheckboxInput(session,paste0(prefix,"ongoing"),value=isTRUE(values$ongoing))
  }
  treatment(a)
  if (item$kind=="split_group") {
    if (!length(ids)) add_destination(NULL,a)
    else number(paste0("dest_",ids[1],"_quantity"),a$quantity)
    return(invisible(NULL))
  }
  conditions <- function(value,prefix="") {
    mode <- if (identical(value$seed_method,"density")) value$culture_mode %||% "adherent" else
      if (!is.null(value$seed_live_per_cm2)) "adherent" else if (!is.null(value$seed_live_per_ml)) "suspension" else
      switch(value$mode %||% "",live_cells_ml="suspension",live_cells_cm2="adherent",value$culture_mode)
    if (!is.null(mode)) updateCheckboxInput(session,paste0(prefix,"culture_mode"),value=mode=="suspension")
    number(paste0(prefix,"volume_per_vessel_ml"),value$volume_per_vessel_ml)
  }
  if (item$kind=="register_group") {
    conditions(a)
    seed <- intersect(seed_keys,names(a))
    if (length(seed) || !is.null(a$seed_method))
      updateRadioButtons(session,"seed_mode",selected=if (identical(seed,"seed_live_per_unit")) "unit" else "density")
  }
  for (key in c("quantity","vials","harvested",seed_keys,
                "cells_per_vial","wells_per_vial","confluence_pct")) number(key,a[[key]])
  if (!is.null(a$cells_per_vial)) updateRadioButtons(session,"vial_mode",selected="cells")
  if (!is.null(a$wells_per_vial)) updateRadioButtons(session,"vial_mode",selected="wells")
  choice("vessel_id",a$vessel_id)
  choice("volume_unit",a$volume_unit)
  number("volume_ml",a[["volume"]])
  for (j in seq_len(max(length(a$outputs),length(item$destinations)))) {
    out <- if (length(a$outputs)) a$outputs[[j]]
    label <- if (length(item$destinations)) item$destinations[[j]]$label
    if (blank(label)) label <- NULL
    if (j>length(ids) || is.na(ids[j])) {
      add_destination(label,out)
      next
    }
    prefix <- paste0("dest_",ids[j],"_")
    treatment(out,prefix)
    if (!is.null(label) && blank(input[[paste0(prefix,"label")]]))
      updateTextInput(session,paste0(prefix,"label"),value=label)
    number(paste0(prefix,"quantity"),out$quantity)
    choice(paste0(prefix,"vessel_id"),out$vessel_id)
    conditions(out,prefix)
    if (!is.null(out$mode)) {
      updateRadioButtons(session,paste0(prefix,"mode"),selected=out$mode)
      number(paste0(prefix,seeding_input(out$mode)),out$dose)
    }
  }
}
