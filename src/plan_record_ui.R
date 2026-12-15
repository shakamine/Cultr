# Offer a transfer only for the requested item or exact group and operation.
# The ordinary Preview/Save path still validates the record and confirms the link.
plan_record_bar <- function(db,f,scheduled) {
  if (!f$kind %in% names(plan_amount_fields) ||
      (f$kind=="split_group" && f$group$quantity==1L)) return(NULL)
  if (!is.null(scheduled)) {
    if (is.null(scheduled$amounts)) return(NULL)
    items <- list(scheduled)
  } else {
    items <- plan_records(query(db,paste(plan_select,
      "WHERE i.status='pending' AND i.kind=? AND i.group_id IS ? AND i.planned_id IS NULL
       AND i.amounts_json IS NOT NULL ORDER BY i.day IS NULL,i.day,i.time,i.rowid"),
      f$kind,f$group$id))
  }
  if (!length(items)) return(NULL)
  labels <- vapply(items,plan_link_label,"")
  duplicate <- duplicated(labels) | duplicated(labels,fromLast=TRUE)
  keys <- vapply(items,function(i) paste(i$id,i$revision,sep=":"),"")
  if (any(duplicate)) labels[duplicate] <- paste(labels[duplicate],substr(keys[duplicate],1,6),sep=" · ")
  tags$div(class="wide-field plan-transfer",
    div(class="plan-transfer-detail",
        selectInput("planned_choice","Planned quantities",choices=stats::setNames(keys,labels),
                    selected=keys[1],selectize=FALSE,width="100%"),
        tags$span(class="plan-transfer-summary")),
    actionButton("use_planned","As planned",title="Copy the planned quantities into this record"))
}

record_amount_item <- function(db,key,f) {
  if (!scalar_text(key)) invalid("Schedule","Choose a schedule item.")
  parts <- strsplit(key,":",fixed=TRUE)[[1]]
  if (length(parts)!=2L) invalid("Schedule","Reopen the schedule item.")
  i <- plan_item(db,parts[1])
  plan_validate_revision(i,as.integer(parts[2]))
  if (i$status!="pending") invalid("Schedule","Only pending items can supply planned quantities. Reopen the record to choose another item.")
  if (is.null(i$amounts)) invalid("Schedule","This item has no planned quantities. Enter the quantities in the record.")
  if (!is.null(i$planned_id) || (i$kind!=f$kind && !(isTRUE(f$freeze_plan) && i$kind=="freeze")) ||
      !identical(i$group_id,f$group$id))
    invalid("Schedule","The scheduled operation or group differs from this record. Reopen the record to choose a matching item.")
  i
}

# Only fields present in the schedule are copied. In particular, no measured
# values, timestamps, labels or comments are replaced.
apply_record_amounts <- function(session,input,item,ids,add_destination,freeze_plan=FALSE) {
  a <- item$amounts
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
  if (item$kind=="split_group") {
    number(paste0("dest_",ids[1],"_quantity"),a$quantity)
    return(invisible(NULL))
  }
  for (key in c("quantity","vials","sampled_quantity","harvested","seed_live_per_unit",
                "cells_per_vial","wells_per_vial","confluence_pct")) number(key,a[[key]])
  if (!is.null(a$cells_per_vial)) updateRadioButtons(session,"vial_mode",selected="cells")
  if (!is.null(a$wells_per_vial)) updateRadioButtons(session,"vial_mode",selected="wells")
  choice("vessel_id",a$vessel_id)
  choice("volume_unit",a$volume_unit)
  number("volume_ml",a[["volume"]])
  # Reuse named tabs first. A user may have removed one of the original
  # destinations, or entered the labels in a different order in Cultures.
  if (length(item$destinations)) {
    actual <- vapply(ids,function(id) normalize_text(input[[paste0("dest_",id,"_label")]] %||% ""),"")
    labels <- vapply(item$destinations,`[[`,"","label")
    mapped <- ids[match(tolower(labels),tolower(actual))]
    # Several unnamed destinations must never all target the first blank tab.
    # Their display names are local to the plan and cannot become group labels.
    mapped[!nzchar(labels)] <- NA_integer_
    free <- setdiff(ids,mapped)
    available <- head(which(is.na(mapped)),length(free))
    mapped[available] <- head(free,length(available))
    ids <- mapped
  }
  for (j in seq_len(max(length(a$outputs),length(item$destinations)))) {
    out <- if (length(a$outputs)) a$outputs[[j]]
    label <- if (length(item$destinations)) item$destinations[[j]]$label
    if (blank(label)) label <- NULL
    if (j>length(ids) || is.na(ids[j])) {
      add_destination(label,out)
      next
    }
    prefix <- paste0("dest_",ids[j],"_")
    if (!is.null(label) && blank(input[[paste0(prefix,"label")]]))
      updateTextInput(session,paste0(prefix,"label"),value=label)
    number(paste0(prefix,"quantity"),out$quantity)
    choice(paste0(prefix,"vessel_id"),out$vessel_id)
    if (!is.null(out$mode)) {
      updateRadioButtons(session,paste0(prefix,"mode"),selected=out$mode)
      number(paste0(prefix,if (out$mode=="ratio") "ratio" else "cells"),out$dose)
    }
  }
}
