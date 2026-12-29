has_planned_entries <- function(item) {
  # A single unnamed destination is a placeholder. Multiple destinations
  # can still supply additional tabs, even without names or quantities.
  targets <- item$destinations
  !is.null(item$amounts) || length(targets)>1L ||
    (length(targets)==1L && nzchar(targets[[1]]$label))
}

record_plan_date <- function(class) {
  div(class=paste("record-plan-date",class),hidden=NA,
      tags$span(tags$strong(),tags$span()),
      tags$button(type="button",class="group-link",`data-performed-day`="","Use date"))
}

passage_date <- function(performed,scheduled) {
  div(class="passage-date wide-field",performed,
      if (!is.null(scheduled)) record_plan_date("plan-date-hint"))
}

planned_date_hint <- function(scheduled) {
  day <- scheduled$day
  if (is.null(day)) return(NULL)
  div(class="wide-field plan-date-hint",hidden=NA,
      tags$span("Planned ",tags$strong(class="plan-scheduled-day")),
      tags$span("Performed ",tags$strong(class="plan-performed-day")),
      tags$button(type="button",class="group-link",`data-performed-day`=day,"Use planned date"))
}

# Switching from Freeze retains its candidates even when the initial day
# has no match. A combined record can still complete just one item.
record_plan_kinds <- function(f) c(f$kind,if (isTRUE(f$from_freeze)) "freeze")

# Record now preselects an item. Keep the other eligible keys so a change
# in Preview has the same ID and revision when the operator returns to edit.
record_plan_items <- function(db,f,scheduled) {
  if (!f$kind %in% names(plan_amount_fields)) return(NULL)
  if (f$kind=="split_group" && f$group$quantity==1L) return(NULL)
  items <- plan_records(query(db,paste(plan_select,
    "WHERE i.status='pending' AND i.kind IN (SELECT value FROM json_each(?))
     AND i.group_id IS ? AND i.planned_id IS NULL
     ORDER BY i.day IS NULL,i.day,i.time,i.rowid"),
    json(as.list(record_plan_kinds(f))),f$group$id))
  if (is.null(scheduled)) return(items)
  c(list(scheduled),Filter(function(i) i$id!=scheduled$id,items))
}

# NULL means the operation cannot link a plan. An empty list can still gain
# a link in Preview, for example from another source or an unassigned item.
plan_record_bar <- function(items,f,scheduled) {
  if (is.null(items)) return(NULL)
  single <- length(items)==1L
  labels <- if (single && f$kind=="passage") {
    item <- items[[1]]
    when <- if (is.null(scheduled)) {
      day <- if (is.null(item$day)) "Date open" else date_with_weekday(item$day)
      paste(c(day,item$time),collapse=" ")
    }
    paste(c(when,if (item$kind=="freeze") "Freeze",item$plan_name),collapse=" · ")
  } else if (single && !is.null(scheduled$day)) plan_link_label(scheduled,include_date=FALSE)
  else f$plan_labels
  keys <- vapply(items,plan_link_key,"")
  copyable <- keys[vapply(items,function(i)
    identical(i$group_id,f$group$id) && has_planned_entries(i),TRUE)]
  freezes <- if (isTRUE(f$from_freeze)) keys[vapply(items,function(i) i$kind=="freeze",TRUE)]
  bar <- tags$div(class="wide-field plan-transfer",`data-operation`=f$kind,hidden=if (!length(items)) NA,
    `data-freeze-keys`=if (length(freezes)) paste(freezes,collapse=" "),
    `data-scheduled`=scheduled$id,
    div(class="plan-transfer-detail",
        if (length(keys)<=1L) tagList(
          if (single && nzchar(labels[[1]])) tags$strong(labels[[1]]),
          tags$input(id="planned_choice",type="text",hidden=NA,readonly=NA,value=if (single) keys[[1]] else "")
        ) else selectInput("planned_choice",NULL,choices=c("Choose plan…"="",stats::setNames(keys,labels)),
                           selected=if (is.null(scheduled)) "" else keys[[1]],selectize=FALSE,width="100%"),
        tags$span(class="plan-transfer-summary"),
        if (!single || is.null(scheduled) || (f$kind!="passage" && is.null(scheduled$day)))
          tags$button(type="button",class="group-link plan-use-date",
          hidden=NA,`data-performed-day`="","Use date")),
    div(class="plan-transfer-actions",
      tags$label(tags$input(type="checkbox",class="plan-on-save"),tags$span("Link on save")),
      if (length(copyable))
        actionButton("use_planned","Copy values",`data-keys`=paste(copyable,collapse=" "),
                     title="Copy the planned entries without changing the link")),
    div(class="plan-copy-warning",hidden=NA,role="alert",
      tags$strong("Replace edited values?"),
      tags$button(type="button",class="group-link plan-keep","Keep entries"),
      actionButton("replace_planned","Replace")))
  # A copied count can outlive the link controls when Freeze is unchecked.
  tagList(bar,div(class="wide-field plan-copy-from",hidden=NA,
    `data-key`=if (!is.null(f$copied_plan)) plan_link_key(f$copied_plan),
    f$copied_plan$caption))
}

record_plan_item <- function(db,key,f,for_copy=FALSE) {
  if (!scalar_text(key)) invalid("Schedule","Choose a schedule item.")
  parts <- strsplit(key,":",fixed=TRUE)[[1]]
  if (length(parts)!=2L) invalid("Schedule","Reopen the schedule item.")
  i <- plan_item(db,parts[1])
  plan_validate_revision(i,as.integer(parts[2]))
  if (i$status!="pending") invalid("Schedule","Only pending items can supply planned entries. Reopen the record to choose another item.")
  # A Freeze explicitly linked in Preview can carry over to Freeze &
  # Passage without supplying an unassigned item's planned values.
  link_only <- !for_copy && i$kind=="freeze" && is.null(i$group_id)
  if (!is.null(i$planned_id) || !i$kind %in% record_plan_kinds(f) ||
      (!link_only && !identical(i$group_id,f$group$id)))
    invalid("Schedule","The scheduled operation or group differs from this record. Reopen the record to choose a matching item.")
  i
}

# Inputs from a dismissed dialog can still be present until Shiny binds the next form.
record_plan_choice <- function(f,input) {
  pick <- input$record_plan
  if (!is.null(pick) && identical(pick$token,f$token)) return(pick)
  if (!is.null(f$plan_item)) return(list(key=paste(f$plan_item,f$plan_revision,sep=":")))
  list()
}

record_observation_key <- function(f,input) {
  pick <- input$plan_observation_link_decision
  if (identical(pick$token,f$token)) pick$key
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
apply_record_amounts <- function(session,input,item,ids,add_destination,freeze_plan=FALSE,edited=character(),
                                 rename_limit=NULL) {
  # Build the complete transfer before modifying fields or adding tabs. Only
  # ask about fields the operator edited and this particular item would change.
  updates <- additions <- list()
  displaced <- character()
  put <- function(key,value,fn=updateNumericInput,replaces=NULL) {
    if (is.null(value)) return()
    updates[[key]] <<- list(fn=fn,value=value)
    # Switching a method can exclude a previously entered amount from the
    # record even though its input is never overwritten.
    if (!is.null(replaces) && !identical(input[[key]],value))
      displaced <<- c(displaced,replaces)
  }
  send_updates <- function() {
    # A planned label only fills a blank. If every target is already named,
    # do not replace the source of an earlier successful copy.
    if (!length(updates) && !length(additions)) return(NULL)
    for (key in intersect(edited,c(names(updates),displaced))) {
      current <- input[[key]]
      if (!blank(current) && (key %in% displaced ||
          !identical(as.character(current),as.character(updates[[key]]$value)))) return(FALSE)
    }
    for (key in names(updates)) {
      update <- updates[[key]]
      if (identical(update$fn,updateSelectInput) || identical(update$fn,updateRadioButtons))
        update$fn(session,key,selected=update$value)
      else update$fn(session,key,value=update$value)
    }
    for (tab in additions) add_destination(tab$label,tab$values)
    invisible(TRUE)
  }
  a <- item$amounts
  if (item$kind %in% plan_starts && length(item$destinations)) {
    label <- item$destinations[[1]]$label
    if (blank(input$label) && !blank(label)) put("label",label,updateTextInput)
    item$destinations <- NULL
  }
  if (length(item$destinations)) {
    actual <- vapply(ids,function(id) input[[paste0("dest_",id,"_label")]] %||% "","")
    labels <- vapply(item$destinations,`[[`,"","label")
    ids <- plan_destination_tabs(ids,actual,labels)
  }
  if (freeze_plan) {
    put("include_freeze",TRUE,updateCheckboxInput)
    a$harvested <- a$quantity
    a$quantity <- NULL
  }
  treatment <- function(values,prefix="") {
    if (is.null(values$treatment)) return()
    put(paste0(prefix,"treatment"),values$treatment,updateTextInput)
    put(paste0(prefix,"ongoing"),isTRUE(values$ongoing),updateCheckboxInput)
  }
  treatment(a)
  if (item$kind=="split_group") {
    if (!length(ids)) additions <- list(list(values=a))
    else put(paste0("dest_",ids[1],"_quantity"),a$quantity)
    return(send_updates())
  }
  conditions <- function(value,prefix="") {
    mode <- if (identical(value$seed_method,"density")) value$culture_mode %||% "adherent" else
      if (!is.null(value$seed_live_per_cm2)) "adherent" else if (!is.null(value$seed_live_per_ml)) "suspension" else
      switch(value$mode %||% "",live_cells_ml="suspension",live_cells_cm2="adherent",value$culture_mode)
    if (!is.null(mode)) {
      # Changing culture type also changes which density unit is available.
      replaced <- if (mode=="adherent") paste0(prefix,"volume_per_vessel_ml")
      if (nzchar(prefix)) {
        dose <- seeding_input(input[[paste0(prefix,"mode")]])
        if (dose %in% c("density","area")) replaced <- c(replaced,paste0(prefix,dose))
      } else if (identical(input$seed_mode,"density")) replaced <- c(replaced,registration_key(input))
      put(paste0(prefix,"culture_mode"),mode=="suspension",updateCheckboxInput,replaced)
    }
    put(paste0(prefix,"volume_per_vessel_ml"),value$volume_per_vessel_ml)
  }
  if (item$kind=="register_group") {
    conditions(a)
    seed <- intersect(seed_keys,names(a))
    if (length(seed) || !is.null(a$seed_method))
      put("seed_mode",if (identical(seed,"seed_live_per_unit")) "unit" else "density",
          updateRadioButtons,registration_key(input))
  }
  # Using the entire source also removes a pending rename from the record.
  put("harvested",a$harvested,replaces=if (isTRUE(a$harvested>=rename_limit)) "retained_label")
  for (key in c("quantity","vials",seed_keys,
                "cells_per_vial","wells_per_vial","confluence_pct")) put(key,a[[key]])
  if (!is.null(a$cells_per_vial)) put("vial_mode","cells",updateRadioButtons,vial_keys(input$vial_mode))
  if (!is.null(a$wells_per_vial)) put("vial_mode","wells",updateRadioButtons,vial_keys(input$vial_mode))
  put("vessel_id",a$vessel_id,updateSelectInput)
  put("volume_unit",a$volume_unit,updateSelectInput,"volume_ml")
  put("volume_ml",a[["volume"]])
  for (j in seq_len(max(length(a$outputs),length(item$destinations)))) {
    out <- if (length(a$outputs)) a$outputs[[j]]
    label <- if (length(item$destinations)) item$destinations[[j]]$label
    if (blank(label)) label <- NULL
    if (j>length(ids) || is.na(ids[j])) {
      additions[[length(additions)+1L]] <- list(label=label,values=out)
      next
    }
    prefix <- paste0("dest_",ids[j],"_")
    treatment(out,prefix)
    if (!is.null(label) && blank(input[[paste0(prefix,"label")]]))
      put(paste0(prefix,"label"),label,updateTextInput)
    put(paste0(prefix,"quantity"),out$quantity)
    put(paste0(prefix,"vessel_id"),out$vessel_id,updateSelectInput)
    conditions(out,prefix)
    if (!is.null(out$mode)) {
      method <- paste0(prefix,"mode")
      put(method,out$mode,updateRadioButtons,paste0(prefix,seeding_input(input[[method]])))
      put(paste0(prefix,seeding_input(out$mode)),out$dose)
    }
  }
  send_updates()
}
