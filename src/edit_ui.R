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
      quantity=,sampled_quantity=quantity_input(id,label,value,target$max_quantity %||% target$target_quantity),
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
      value_basis=selectInput(id,label,c("Estimate"="estimate","Measured"="measured"),selected=value,selectize=FALSE),
      scope=selectInput(id,label,c("Representative"="representative","Group estimate"="group_estimate"),
                        selected=value,selectize=FALSE),
      volume_ml=collection_inputs("edit_",value,target$display_volume_unit),
      vial_contents=vial_inputs(value),
      textInput(id,label,value %||% ""))
  }
  more <- intersect(c("scope","sampled_quantity","value_basis","location",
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
        if (kind=="register_group") count_input("edit_initial",tagList("Initial live cells per ",unit_text(vessel$unit)),
                                                target$detail$seed_live_per_unit),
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
      group["seed_live_per_unit"] <- list(if (!blank(input$edit_initial)) input$edit_initial)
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
    display <- function(x) {
      if (i$metric=="Culture start") return(local_time(x,zone,disambiguate=TRUE))
      if (i$metric=="Live cells per cm²") return(cell_density(x))
      if (i$metric=="Live cells per unit") return(cell_count(x))
      x %||% "—"
    }
    tags$tr(tags$td(i$label,if (show_ids) tags$small(substr(i$group_id,1,8))),
            tags$td(i$metric,if (!is.null(i$plan_item_id)) tags$small(substr(i$plan_item_id,1,8))),
            tags$td(display(i$previous)),tags$td(display(i$replacement)))
  }))
}

review_destination_edits <- function(ch,zone,current_labels=NULL) {
  ids <- function(rows) vapply(rows,`[[`,"","group_id")
  original <- ids(ch$previous)
  revised <- ids(ch$replacement)
  lapply(union(original,revised),function(id) {
    old <- if (id %in% original) ch$previous[[match(id,original)]]
    new <- if (id %in% revised) ch$replacement[[match(id,revised)]]
    if (json(old)==json(new)) return(NULL)
    base <- function(row) row[setdiff(names(row),names(culture_fields))]
    only_settings <- json(base(old))==json(base(new))
    describe <- function(row) {
      if (only_settings) return(culture_description(row))
      change_value(row,"destinations",zone)
    }
    label <- current_labels[[id]] %||% new$label %||% old$label
    review_change(paste(label,"·",substr(id,1,8)),describe(old),describe(new))
  })
}

review_edit_ui <- function(result,zone,current_labels=NULL) {
  warnings <- lapply(result$warnings,function(w) p(class="record-warning",role="alert",w))
  tagList(warnings,if (length(result$fields)) review_grid(lapply(result$fields,function(ch) {
    if (ch$field=="destinations") return(review_destination_edits(ch,zone,current_labels))
    label <- if (ch$field=="occurred_at" && identical(ch$target_kind,"thaw"))
      "Thaw and culture start" else change_label(ch$field)
    review_change(label,change_display(ch,"previous",zone),change_display(ch,"replacement",zone))
  })),review_impact(result$impact,zone))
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
    p(class="record-warning","This cannot be undone. The saved record will remain in change history.",
      "Any unsaved edits will be discarded."),
    field_grid(operator_input("Edited by","void_editor"),textInput("void_reason","Reason (optional)")),
    confirm=actionButton("confirm_void","Void record",class="btn-danger"))
}
