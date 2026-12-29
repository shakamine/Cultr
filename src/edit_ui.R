edit_title <- function(kind,row) {
  operation <- switch(kind,
    register_group="group registration",passage_number="passage number",
    treat="treatment",end_treatment="treatment end",end="culture end",
    harvest_cells="cell harvest",harvest_supernatant="supernatant collection",
    tolower(history_kind(kind)))
  tags$span(class="edit-title",
    tags$span("Edit ",if (kind=="passage") tags$span(class="freeze-prefix","freeze & "),operation)," ",
    tags$span(class="edit-group",row$label,
      if (kind=="passage_number") tags$small(paste("·",substr(row$id,1,8)))))
}

edit_notes <- function(target,...) {
  tagList(wide_field(textAreaInput("note","Note",target$note %||% "",rows=2)),
    extra_fields(if (target$kind=="passage") "Performed by and edit details" else "More options",...,
      if ("performed_by" %in% target$fields)
        textInput("performed_by","Performed by",target$performed_by %||% ""),
      operator_input("Edited by","editor_name"),textInput("reason","Reason for edit (optional)")))
}

ongoing_input <- function(id="ongoing",value=FALSE) {
  htmltools::tagAppendAttributes(checkboxInput(id,edit_labels[["ongoing"]],isTRUE(value)),class="keep-active")
}

record_edit_inputs <- function(target,zone,media=character(),freezing_media=character()) {
  fields <- target$fields
  kind <- target$kind
  control <- function(field) {
    value <- target[[field]]
    label <- edit_labels[[field]]
    id <- paste0("edit_",field)
    switch(field,
      occurred_at=performed_input(zone,value),
      quantity=quantity_input(id,label,value,target$max_quantity %||% target$target_quantity),
      vials=quantity_input(id,label,value,target$vial_limit),
      passage=numericInput(id,label,value %||% NA,min=0,step=1),
      confluence_pct=confluence_slider("replacement_pct","Confluence",value),
      live_cells_ml=count_input(id,label,value),
      volume_per_vessel_ml=volume_per_vessel_input(id,value),
      viability_pct=observation_viability_input(id,value),
      ongoing=ongoing_input(id,value),
      washed=checkboxInput(id,label,isTRUE(value)),
      medium=medium_input(media,id,label,value),
      freezing_medium=medium_input(freezing_media,id,label,value,"Recent freezing media"),
      volume_per_vial_ml=numericInput(id,label,value %||% NA,min=0,step="any"),
      volume_ml=collection_inputs("edit_",value,target$display_volume_unit),
      vial_contents=vial_inputs(value),
      textInput(id,label,value %||% ""))
  }
  more <- intersect(c("location",
                      if (kind %in% c("register_group","thaw")) "medium"),fields)
  main <- setdiff(fields,c(more,"note","performed_by"))
  order <- c("occurred_at","confluence_pct",names(suspension_reading),"quantity","vials",
             "stock_label","storage_location","sample_label","volume_ml",names(freezing_fields),"vial_contents")
  birth <- target$group
  if (!is.null(birth)) {
    lines <- target$masters$cell_lines
    vessel <- Filter(function(v) v$id==birth$vessel_id,target$masters$vessels)[[1]]
    return(div(class=if (kind=="thaw") "wide-field vessel-scope thaw-edit" else "wide-field vessel-scope",field_grid(
      if (isTRUE(target$renamed)) div(tags$label("Current group label"),div(birth$label))
      else textInput("edit_group_label","Group label",birth$label),
      if (kind=="register_group" || is.null(target$detail$stock_id))
        selectInput("edit_line","Cell line",stats::setNames(vapply(lines,`[[`,"","id"),
          vapply(lines,function(l) paste(c(l$name,l$clone),collapse=" / "),"")),selected=birth$cell_line_id,selectize=FALSE),
      vessel_picker("edit_vessel",target$masters$vessels,"Vessel type",birth$vessel_id),
      vessel_quantity("edit_quantity",vessel$unit,target$quantity),
      if (kind=="register_group") performed_input(zone,birth$started_at %||% birth$started_on,registration=TRUE)
      else performed_input(zone,target$occurred_at),
      lapply(setdiff(main,"quantity"),control),
      if (kind=="thaw") tagList(thaw_label_input(target$detail$operation$cells_per_vial),
        counter_inputs(target$detail$operation)),
      edit_notes(target,culture_inputs("edit_",birth),lapply(more,control),
        if (kind=="register_group") registration_inputs(vessel$unit,target$detail,"edit_"),
        textInput("edit_initial_treatment","Initial treatment",birth$treatment %||% "")))))
  }
  tagList(if (!"occurred_at" %in% fields) wide_field(tags$small(local_time(target$occurred_at,zone))),
          lapply(union(intersect(order,main),main),control),
          if (kind=="freeze") counter_inputs(target$detail$operation),
          edit_notes(target,lapply(more,control)))
}

record_edit_values <- function(f,input,zone,dest_ids,pool_ids) {
  target <- f$target
  values <- list(editor=edit_text(input$editor_name,"performed_by"),reason=edit_text(input$reason,"reason",2000L))
  if (!is.null(target$group)) {
    group <- list(group_label=if (isTRUE(target$renamed)) target$group$label else input$edit_group_label,vessel_id=input$edit_vessel,
                  initial_treatment=edit_text(input$edit_initial_treatment,"treatment"))
    if (target$kind=="register_group" || is.null(target$detail$stock_id)) group$cell_line_id <- input$edit_line
    if (target$kind=="register_group") {
      group["culture_start"] <- list(if (!isTRUE(input$start_unknown)) performed_value(input,zone))
      key <- registration_key(input,"edit_")
      value <- input[[paste0("edit_",key)]]
      for (field in seed_keys) group[field] <- list(if (field==key && !blank(value)) value)
    } else if (target$kind=="thaw") {
      group$occurred_at <- performed_value(input,zone)
      group["cells_per_vial"] <- list(if (!blank(input$cells_per_vial)) input$cells_per_vial)
    }
    values$birth <- c(group,culture_values(input,"edit_",editing=TRUE))
  }
  if (target$kind %in% c("freeze","thaw")) {
    reading <- counter_values(input,original=target$detail$operation)
    values["measurement"] <- list(if (length(reading)) reading)
  }
  fields <- target$fields
  if (f$kind %in% branch_kinds && !is_rename_only(target$detail)) {
    op <- form_operation(f,input,zone,dest_ids,pool_ids)
    values$branch <- validate_fields(op,operation_schemas[[f$kind]])
    values$dest_ids <- dest_ids
    fields <- intersect(fields,c("note","performed_by"))
  }
  for (field in fields) {
    if (field=="confluence_pct" && is.null(input$replacement_pct)) next
    replacement <- if (field %in% c("note","performed_by")) {
      value <- edit_text(input[[field]],field,if (field=="note") 2000L else 120L)
      if (is.null(value)) list(clear_value=TRUE) else stats::setNames(list(value),replacement_key(field))
    } else edit_values(input,zone,field)
    after <- if (!isTRUE(replacement$clear_value)) {
      if (field=="vial_contents") replacement else replacement[[replacement_key(field)]]
    }
    before <- target[[field]]
    if (field=="occurred_at") before <- utc_minute(before)
    if (json(before)==json(after) &&
        !(field=="volume_ml" && !is.null(after) && target$display_volume_unit!=input$edit_volume_unit)) next
    values$fields <- c(values$fields,list(c(list(field=field),replacement)))
  }
  values
}

edit_omission <- function(values,changes=NULL) {
  # The branch form submits every destination even for a note-only correction.
  if (length(changes) && all(vapply(changes,function(ch) ch$field %in% c("note","performed_by"),TRUE))) return(NULL)
  if (!is.null(values$branch)) return(important_omission(values$branch))
  if (any(vapply(values$fields,function(v) v$field=="vial_contents" && isTRUE(v$clear_value),TRUE)))
    important_omission(list(kind="freeze"))
}

impact_ui <- function(impact,show_ids=FALSE,zone=display_zone()) {
  if (!length(impact)) return(NULL)
  data_table(c("Group","Change","Before","After"),lapply(impact,function(i) {
    metric <- i$metric
    if (metric=="mL per unit" && seed_volume(i$previous)!=seed_volume(i$replacement))
      metric <- "Volume per vessel"
    display <- function(x) {
      if (metric=="Volume per vessel") return(seed_volume(x))
      if (i$metric=="Culture start") return(local_time(x,zone,disambiguate=TRUE))
      if (i$metric=="Live cells per cm²") return(cell_density(x))
      if (i$metric=="Live cells per mL") return(cell_density(x,"mL"))
      if (i$metric=="Live cells per unit") return(cell_count(x))
      x %||% "—"
    }
    tags$tr(tags$td(i$label,if (show_ids) tags$small(substr(i$group_id,1,8))),
            tags$td(metric,if (!is.null(i$plan_item_id)) tags$small(substr(i$plan_item_id,1,8))),
            tags$td(display(i$previous)),tags$td(display(i$replacement)))
  }))
}

edit_change_row <- function(label,before,after) {
  tags$tr(class="edit-change",tags$td(class="edit-field",label),
    tags$td(class="edit-before",`data-column`="Before",before),
    tags$td(class="edit-after",`data-column`="After",after))
}

edit_reference <- function(rows,id) {
  for (row in rows) if (identical(row$id,id)) return(row)
  NULL
}

# Compare the final concentration shown in the editor. The original record
# retains its raw reading and multiplier for the change history.
edit_measurement_display <- function(reading) {
  if (!is.null(reading$concentration)) {
    reading$concentration <- counter_concentration(reading)
    reading$uncorrected_dilution <- NULL
  }
  reading
}

# The audit record keeps whole objects. Compare their individual inputs here,
# keeping the seeding method and its dose together even if only the method changed.
edit_detail_rows <- function(title,old,new,zone,f,kind) {
  if (kind=="measurement") {
    old <- edit_measurement_display(old)
    new <- edit_measurement_display(new)
  }
  status <- if (!length(old)) "Added" else if (!length(new)) "Removed"
  keys <- setdiff(union(names(old),names(new)),"group_id")
  changed <- Filter(function(key) json(old[[key]])!=json(new[[key]]),keys)
  if (kind=="destinations" && !is.null(status))
    changed <- setdiff(changed,"label") # Already in the heading.
  if (any(changed %in% c("mode","dose")))
    changed <- c(setdiff(changed,c("mode","dose")),"seeding")
  if (!length(changed)) return(NULL)

  source <- kind=="source_quantities"
  vessel <- function(row) edit_reference(f$vessels,row$vessel_id)
  unit <- function(row) vessel(row)$unit %||% f$group$quantity_unit %||% "vessel"
  label <- function(key) switch(key,
    label=if (kind=="freeze") "Frozen stock label" else "Group label",
    quantity=if (source) paste("Harvested",unit_name(unit(old),TRUE))
      else if (is.null(status) && unit(old)!=unit(new)) "Vessel quantity"
      else tools::toTitleCase(unit_name(unit(new %||% old),TRUE)),
    volume_ml="Cell suspension",volume_per_vessel_ml="Medium volume",
    consumed_ml="Volume taken for counting",
    concentration="Concentration",viability_pct="Viability",confluence_pct="Confluence",
    seeding="Seeding",wells_per_vial="Well equivalents",treatment="Initial treatment",
    end_treatment_ids="End treatment",
    validation_label(key))
  display <- function(row,key) {
    if (key=="seeding" && !is.null(row$mode)) {
      if (row$mode=="ratio") return(if (is.null(row$dose)) "Split ratio (empty)" else paste0("1:",row$dose))
      return(tagList(cell_count(row$dose),paste0(" live cells/",switch(row$mode,live_cells_ml="mL",live_cells_cm2="cm²",unit(row)))))
    }
    value <- row[[key]]
    if (is.null(value) || identical(value,"")) return("(empty)")
    if (key=="end_treatment_ids") {
      starts <- Filter(function(t) t$id %in% unlist(value),f$group$carry$main)
      if (!length(starts)) return(paste("Ended",length(value)))
      return(tagList(lapply(starts,function(t) div(t$name," · ",t$started))))
    }
    if (key=="vessel_id" && !is.null(vessel(row))) return(paste0(vessel(row)$name," (",unit(row),")"))
    switch(key,
      count_mode=,culture_mode=tools::toTitleCase(value),
      concentration=tagList(cell_count(value),paste0(" ",row$count_mode," cells/mL")),
      volume_per_vessel_ml=paste(value,"mL per vessel"),
      consumed_ml=paste(ml_to_microliters(value),"μL"),
      change_value(value,key,zone))
  }
  tags$tbody(tags$tr(class="edit-section",tags$th(colspan=3,scope="rowgroup",
    title,if (!is.null(status)) tags$span(class="edit-status",status))),
    lapply(changed,function(key) edit_change_row(label(key),display(old,key),display(new,key))))
}

review_destination_edits <- function(ch,zone,f=NULL) {
  # Labels and positions can change. A removed and a new group can share a name.
  by_id <- function(rows) stats::setNames(rows,vapply(rows,`[[`,"","group_id"))
  before <- by_id(ch$previous)
  after <- by_id(ch$replacement)
  lapply(union(names(before),names(after)),function(id) {
    old <- before[[id]]
    new <- after[[id]]
    label <- f$target$current_labels[[id]] %||% old$label %||% new$label
    role <- if (ch$field=="source_quantities") "Source" else "Destination"
    edit_detail_rows(paste(role,"·",label),old,new,zone,f,ch$field)
  })
}

edit_diff <- function(fields,zone,f=NULL) {
  simple <- sections <- list()
  for (ch in fields) {
    key <- ch$field
    if (key %in% c("destinations","source_quantities")) {
      sections <- c(sections,review_destination_edits(ch,zone,f))
    } else if (key %in% c("measurement","freeze","vial_contents")) {
      sections <- c(sections,list(edit_detail_rows(change_label(key),ch$previous,ch$replacement,zone,f,key)))
    } else {
      label <- if (key=="occurred_at" && identical(ch$target_kind,"thaw"))
        "Thaw and culture start" else change_label(key)
      display <- function(side) {
        if (key=="cell_line_id") {
          line <- edit_reference(f$target$masters$cell_lines,ch[[side]])
          if (!is.null(line)) return(paste(c(line$name,line$clone),collapse=" / "))
        }
        change_display(ch,side,zone)
      }
      simple <- c(simple,list(edit_change_row(label,display("previous"),display("replacement"))))
    }
  }
  div(class="table-scroll",tags$table(class="record-table edit-diff",
    tags$thead(tags$tr(lapply(c("Field","Before","After"),function(h) tags$th(scope="col",h)))),
    if (length(simple)) tags$tbody(simple),sections))
}

review_canceled_items <- function(items) {
  if (!length(items)) return(NULL)
  tagList(p(class="record-warning",canceled_item_warning),
          tags$ul(lapply(plan_link_labels(items),tags$li)))
}

review_edit_ui <- function(result,zone,f=NULL) {
  warnings <- lapply(result$warnings,function(w) p(class="record-warning",role="alert",w))
  tagList(warnings,if (length(result$fields)) edit_diff(result$fields,zone,f),review_impact(result$impact,zone),
          review_canceled_items(result$canceled_items))
}

preview_edit_void <- function(db,f) {
  edit_conflict(db,f)
  preview_void(db,f$event_id)
}

void_button <- function(db,f) {
  # Inventory and label conflicts can arise after the dependency checks.
  # Exercise the entire rollback-only preview for the record being edited.
  reason <- tryCatch({preview_edit_void(db,f); NULL},cultr_error=function(e) e$message)
  if (is.null(reason)) return(actionButton("pick_void","Void"))
  # Keep the explanation keyboard accessible without binding a Shiny action.
  tagList(div(id="void_blocked",role="status",hidden=NA,reason),
    tags$button(type="button",id="pick_void",class="btn btn-default",
                `aria-disabled`="true",`aria-description`=reason,
                `aria-controls`="void_blocked",`aria-expanded`="false","Void"))
}

void_dialog <- function(preview,zone) {
  event <- preview$record
  show_review("Void record?",topic="void",
    review_card(paste(history_operation(event),"·",event$owner_label),local_time(event$occurred_at,zone,disambiguate=TRUE),
      p(history_headline(event,event,zone)),
      if (event$kind!="note" && !blank(event$note)) p(event$note)),
    review_impact(preview$impact,zone),
    if (length(preview$later)) tags$details(tags$summary("Affected records"),
      lapply(preview$later,function(e) p(paste(e$label,history_kind(e$display_kind %||% e$kind),local_time(e$occurred_at,zone),sep=" · ")))),
    if (!is.null(preview$linked)) p(plan_link_label(preview$linked)," · Completed → Pending",
                                    if (isTRUE(preview$unassigned)) " · Unassigned"),
    review_canceled_items(preview$canceled_items),
    p(class="record-warning","This cannot be undone. The saved record will remain in change history.",
      "Any unsaved edits will be discarded."),
    field_grid(operator_input("Edited by","void_editor"),textInput("void_reason","Reason (optional)")),
    confirm=actionButton("confirm_void","Void record",class="btn-danger"))
}
