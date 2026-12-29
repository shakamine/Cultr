group_label_checks <- function(db,kind,ids,labels,base,parents,stored,planned,reserved,original=NULL,
                               other=character()) {
  keys <- label_keys(labels)
  other <- label_keys(other)
  repeated <- duplicated(keys) | duplicated(keys,fromLast=TRUE) | keys %in% other
  used <- c(stored$label,planned,other)
  keep <- vapply(parents,`[[`,"","label")
  replaced <- vapply(parents,`[[`,"","id")
  eligible <- vapply(keep,function(name)
    !label_keys(name) %in% reserved && group_label_status(db,name,replaced,stored)=="reusable",TRUE)
  keep <- keep[eligible]
  previous <- base
  proposed <- character()
  checks <- vector("list",length(ids))
  for (i in seq_along(ids)) {
    label <- labels[[i]]
    status <- if (!nzchar(label)) "empty" else if (nchar(label)>120L) "long" else
      if (repeated[i]) "duplicate" else if (isTRUE(keys[i]==original[i])) "saved" else
        if (keys[i] %in% reserved) "reserved" else
        group_label_status(db,label,replaced,stored)
    message <- switch(status,empty="",saved="",long="Use at most 120 characters.",taken="Label already in use.",
      reserved="Reserved for a planned group.",duplicate=if (kind=="split_group") "Already used in another row."
        else if (kind=="passage" && ids[i]!="retained_label" && keys[i] %in% other)
          "Already used for the remaining group." else "Already used in another destination.",
      reusable="Source label can be reused.",available="Label available.")
    if (nzchar(label) && kind!="thaw") previous <- label
    candidate <- tryCatch(next_group_label(db,previous,c(labels,proposed),used),cultr_error=function(e) NULL)
    if (!nzchar(label)) proposed <- c(proposed,candidate)
    checks[[i]] <- list(id=ids[i],label=label,message=message,
      conflict=status %in% c("taken","reserved","duplicate","long"),suggestion=candidate,
      keep=as.list(unname(keep[!label_keys(keep) %in% keys[-i]])))
  }
  checks
}

harvest_quantity_input <- function(row,pooled=FALSE,value=1L) {
  id <- if (pooled) paste0("harvest_",row$id) else "harvested"
  label <- paste("Harvested",unit_name(row$quantity_unit %||% "vessel",TRUE))
  if (pooled) label <- paste(label,"from",row$label)
  quantity_input(id,label,value,row$max_quantity %||% row$quantity,row_id=if (pooled) paste0(id,"_row"))
}

# The disclosure stays mounted when the count changes. A closed or hidden
# field cannot rename the source or free its label for a destination.
passage_rename_open <- function(f,input) {
  n <- input$harvested
  f$kind=="passage" && is.null(f$target) && isTRUE(input$rename_remaining) &&
    isTRUE(n>0) && isTRUE(n<f$group$quantity) && n==floor(n)
}

passage_rename_input <- function(row,target) {
  if (!is.null(target)) {
    rename <- target$detail$changes$rename
    if (!is.null(rename)) return(wide_field(div(class="recorded-rename","Remaining group · ",
      tags$strong(rename_summary(rename)))))
    return(NULL)
  }
  if (row$quantity<=1L) return(NULL)
  conditionalPanel(sprintf("Number.isInteger(input.harvested) && input.harvested > 0 && input.harvested < %d",
                           row$quantity),class="wide-field",
    tags$details(id="rename_remaining",class="extra-fields",
      tags$summary("Rename remaining"),
      group_label_input("retained_label","New label (optional)",base=row$label)))
}

seeding_input <- function(mode) switch(mode %||% "ratio",live_cells="cells",live_cells_ml="density",live_cells_cm2="area","ratio")

copy_destination <- function(input,i) {
  value <- function(key) input[[paste0("dest_",i,"_",key)]]
  mode <- value("mode")
  # Copy the active method only. The new label still uses the usual suggestions.
  c(list(vessel_id=value("vessel_id"),quantity=value("quantity"),mode=mode,
       dose=value(seeding_input(mode)),
       medium=value("medium"),location=value("location"),treatment=value("treatment"),ongoing=value("ongoing"),
       end_treatment_ids=as.list(value("end_treatment_ids"))),
    culture_values(input,paste0("dest_",i,"_")))
}

destination_tab <- function(i,vessels,source,label=NULL,amounts=NULL,use_conditions=FALSE,added=FALSE,media=character()) {
  id <- function(key) paste0("dest_",i,"_",key)
  unit <- if (is.null(source$vessel_id)) vessels[[1]]$unit else source$quantity_unit
  vessel <- amounts$vessel_id %||% source$vessel_id
  settings <- if (use_conditions) amounts else source
  if (!is.null(amounts$culture_mode)) settings$culture_mode <- amounts$culture_mode
  if (!is.null(amounts$volume_per_vessel_ml)) settings$volume_per_vessel_ml <- amounts$volume_per_vessel_ml
  if (identical(amounts$mode,"live_cells_cm2")) settings$culture_mode <- "adherent"
  if (identical(amounts$mode,"live_cells_ml")) settings$culture_mode <- "suspension"
  if (!use_conditions && is.null(amounts$volume_per_vessel_ml) && !identical(vessel,source$vessel_id)) settings$volume_per_vessel_ml <- NULL
  tabPanel(title=paste("Destination",i),value=as.character(i),
    div(class=paste("vessel-scope destination",if (added) "added-destination"),
      `data-copied`=if (!is.null(amounts)) "true",
      `data-destination-id`=amounts$destination_id,
      `data-current-label`=amounts$current_label,
      field_grid(
        wide_field(group_label_input(id("label"),base=source$label,value=label,locked=isTRUE(amounts$label_locked)),
          if (!is.null(amounts$current_label)) tags$small(paste("Current label ·",amounts$current_label))),
        vessel_picker(id("vessel_id"),vessels,"Seed into",selected=vessel),
        vessel_quantity(id("quantity"),unit,amounts$quantity %||% 1L),
        wide_field(radioButtons(id("mode"),"Seeding method",inline=TRUE,selected=amounts$mode %||% "ratio",
          choiceNames=list("1:r split ratio",tagList("Live cells per ",unit_text(unit)),"Live cells/cm²","Live cells/mL"),
          choiceValues=c("ratio","live_cells","live_cells_cm2","live_cells_ml"))),
        conditionalPanel(sprintf("input.%s === 'ratio'",id("mode")),class="wide-field",
          div(class="form-group shiny-input-container",
            tags$label(class="control-label",`for`=id("ratio"),"Split ratio",tags$span(class="sr-only"," denominator")),
            div(class="input-group",tags$span(class="input-group-addon","1 :"),
              tags$input(type="number",id=id("ratio"),class="form-control",min=0,step="any",
                value=if (identical(amounts$mode,"ratio")) amounts$dose)))),
        conditionalPanel(sprintf("input.%s === 'live_cells'",id("mode")),class="wide-field",
          count_input(id("cells"),tagList("Live cells per ",unit_text(unit)),
            if (identical(amounts$mode,"live_cells")) amounts$dose)),
        conditionalPanel(sprintf("input.%s === 'live_cells_cm2'",id("mode")),class="wide-field",
          count_input(id("area"),"Target live cells/cm²",
            if (identical(amounts$mode,"live_cells_cm2")) amounts$dose)),
        conditionalPanel(sprintf("input.%s === 'live_cells_ml'",id("mode")),class="wide-field",
          count_input(id("density"),"Target live cells/mL",
            if (identical(amounts$mode,"live_cells_ml")) amounts$dose)),
        div(class="wide-field carry-treatments",id=id("end_treatment_ids"),
          `data-ends`=json(amounts$end_treatment_ids %||% list()),hidden=NA),
        extra_fields("Conditions",
          culture_inputs(paste0("dest_",i,"_"),settings,source),
          medium_input(media,id("medium"),value=if (use_conditions) amounts$medium else source$medium),
          textInput(id("location"),"Location",(if (use_conditions) amounts$location else source$location) %||% ""),
          textInput(id("treatment"),"Initial treatment",amounts$treatment %||% ""),
          ongoing_input(id("ongoing"),amounts$ongoing),
          div(class="treatment-suggestions wide-field",role="group",`aria-label`="Source initial treatments")))))
}

destination_editor <- function(vessels,source,destinations=NULL,editing=FALSE,media=character(),
                               freeze=NULL,freezing_media=character(),parents=list(),selected=1L) {
  tabs <- lapply(seq_len(max(1L,length(destinations))),function(i)
    destination_tab(i,vessels,source,if (length(destinations)) destinations[[i]]$label,
                    if (editing) destinations[[i]],use_conditions=editing,media=media))
  # Edits use raw group snapshots. On inventory rows, treatment can refer to a later Treat.
  treatments <- lapply(c(list(main=source),parents),function(g) if (editing) g$treatment else g$initial_treatment)
  tags$section(class="destination-editor",id="seeding_section",
    `data-source-treatments`=json(Filter(Negate(is.null),treatments)),
    `data-carry`=json(source$carry %||% list()),
    div(class="section-head",tags$h3("Seeding destinations"),
      div(class="actions",actionButton("add_output","+ Add destination"),
          if (!editing) actionButton("duplicate_output","Duplicate",
            title="Copy this destination with a blank group label"))),
    do.call(tabsetPanel,c(tabs,list(id="destination_tabs",type="pills",selected=as.character(selected)))),
    actionButton("remove_output","Remove this destination",class="remove-row"),
    div(class="freeze-destination",
      checkboxInput("include_freeze",tagList(culture_icon("freeze")," Freeze from this suspension"),
                    value=!is.null(freeze),width="100%"),
      conditionalPanel("input.include_freeze",field_grid(stock_inputs(freeze,freezing_media)))))
}

split_row <- function(i,source,saved=NULL,added=FALSE) {
  prefix <- paste0("dest_",i,"_")
  div(id=paste0(prefix,"row"),class=paste("split-row",if (added) "added-destination"),
    role="group",`aria-label`=paste("Destination",i),
    group_label_input(paste0(prefix,"label"),"New group label",base=source$label,value=saved$label,
                      locked=isTRUE(saved$label_locked)),
    quantity_input(paste0(prefix,"quantity"),tools::toTitleCase(unit_name(source$quantity_unit,TRUE)),
                   saved$quantity %||% 1L),
    tags$button(type="button",class="group-link remove-split",`data-remove-split`=i,
      `aria-label`=paste("Remove destination",i),"Remove"))
}

split_inputs <- function(source,destinations=NULL,editing=FALSE,scheduled=FALSE,rename=NULL) {
  tags$section(class="destination-editor split-editor wide-field",
    `data-quantity`=source$quantity,`data-unit`=source$quantity_unit,`data-scheduled`=if (scheduled) "true",
    div(class="section-head",tags$h3(if (editing) "Destinations" else "Groups"),
        if (source$quantity>1L) actionButton("add_output","+ Add group")),
    if (!is.null(rename)) div(class="recorded-rename",tags$strong(rename_summary(rename))),
    if (!editing) div(class="retained-row",
      group_label_input("retained_label","Original group label",base=source$label,value=source$label,suggest=FALSE),
      div(tags$label(class="control-label",`for`="retained_quantity",
                     tools::toTitleCase(unit_name(source$quantity_unit,TRUE))),
          tags$output(id="retained_quantity",source$quantity)),
      tags$button(type="button",id="restore_label",class="group-link",hidden=NA,"Restore label")),
    div(id="split_balance",class="split-balance",role="status"),
    div(id="split_destinations",
      lapply(seq_along(destinations),function(i) split_row(i,source,destinations[[i]]))))
}

source_live_total <- function(value) {
  tagList("Total source · ",cell_count(value)," live cells")
}

cell_count_table <- function(counts,source=FALSE) {
  data_table(c("Measure","Live","Total","Dead"),lapply(c("_ml",""),function(suffix) {
    count <- function(key) cell_count(counts[[paste0(key,"_cells",suffix)]])
    tags$tr(tags$td(if (nzchar(suffix)) "Cells/mL" else if (source) "Total source" else "Cells in suspension"),
      tags$td(count("live")),tags$td(count("total")),tags$td(count("dead")))
  }))
}

seed_volume <- function(ml,unit=NULL) {
  if (is.null(ml)) return("Unknown")
  amount <- if (ml<1) ml_to_microliters(ml) else ml
  label <- if (amount>0 && amount<0.1) "<0.1" else format(round(amount,1),scientific=FALSE,trim=TRUE)
  volume <- paste(label,if (ml<1) "μL" else "mL")
  if (is.null(unit)) volume else paste(volume,"/",unit)
}

allocation_label <- function(key) {
  switch(key,dose="Requested dose",ml_per_unit="Volume to seed",ratio="Split ratio",
         live_cells="Live cells",live_cells_ml="Live cells/mL",live_cells_cm2="Live cells/cm²")
}

allocation_values <- function(a) {
  target <- a$mode!="ratio"
  unit <- switch(a$mode,live_cells_ml="mL",live_cells_cm2="cm²",a$unit)
  suspension <- identical(a$culture_mode,"suspension")
  density <- allocation_density(a)
  values <- list(
    dose=if (is.null(a$dose)) tagList("Unknown",
      tags$small(if (target) paste("Live cells /",unit) else allocation_label("ratio")))
    else if (target) tagList(cell_count(a$dose),paste(" /",unit)) else paste0("1:",a$dose),
    ml_per_unit=seed_volume(a$ml_per_unit,a$unit),
    live_cells=tagList(if (is.null(a$live_per_unit)) "Unknown" else tagList(cell_count(a$live_per_unit),paste(" /",a$unit)),
                       if (target && !is.null(a$live_per_unit)) tags$small("Target")))
  key <- if (suspension) "live_cells_ml" else "live_cells_cm2"
  values[[key]] <- tagList(cell_density(density,if (suspension) "mL" else "cm²"),
                           if (target && !is.null(density)) tags$small("Target"))
  values
}

split_balance <- function(changes) {
  paste(changes$remaining,"of",changes$quantity_before,
        if (changes$remaining) ngettext(changes$remaining,"remains in the source group","remain in the source group")
        else "remain · source group ends")
}

destination_treatment <- function(a) {
  if (isTRUE(a$ongoing)) paste(a$treatment,"(Keep active)") else a$treatment
}

destination_conditions <- function(a) {
  paste(c(culture_description(a),a$medium,destination_treatment(a),a$location),collapse=" · ")
}

has_treatment_ends <- function(allocations) {
  any(vapply(allocations,function(a) length(a$end_treatment_ids)>0L,TRUE))
}

continued_treatments_ui <- function(entries,ends=NULL) {
  lapply(entries,function(t)
    p(paste(if (t$id %in% unlist(ends)) "Ended" else "Continued",
            t$name,"· Started",t$started)))
}

branch_history <- function(kind,changes,zone=display_zone()) {
  allocations <- changes$allocations
  separate <- has_treatment_ends(allocations)
  starts <- treatment_display(changes$inherited_treatments,zone)
  measurement <- changes$measurement
  tagList(
    if (length(changes$sources)) data_table(c("Parent group","Harvested","Still in culture"),
      lapply(seq_along(changes$sources),function(i) {
        s <- changes$sources[[i]]
        remaining <- if (i==1L && !is.null(changes$rename))
          paste(s$remaining,"·",changes$rename$replacement) else s$remaining
        tags$tr(tags$td(s$label),tags$td(s$harvested),tags$td(remaining))
      })),
    if (!separate) continued_treatments_ui(starts),
    if (length(changes$successors)) data_table(c("Successor","Quantity"),lapply(changes$successors,function(s)
      tags$tr(tags$td(s$label),tags$td(s$quantity)))),
    if (kind=="split_group") p(paste(if (is.null(changes$rename)) changes$source else
      rename_summary(changes$rename),"·",split_balance(changes))),
    if (!is.null(measurement$input$consumed_ml))
      p(paste(ml_to_microliters(measurement$input$consumed_ml), "µL taken for counting")),
    if (!is.null(measurement$counts)) tags$details(class="extra-fields",
      tags$summary(if (blank(measurement$counts$live_cells)) "Cell count details" else
        source_live_total(measurement$counts$live_cells)),
      cell_count_table(measurement$counts,source=TRUE)),
    if (length(allocations)) {
      fields <- lapply(allocations,allocation_values)
      headers <- vapply(names(fields[[1]]),allocation_label,"")
      if (length(unique(vapply(allocations,function(a) a$culture_mode %||% "adherent","")))>1L)
        headers[names(headers) %in% c("live_cells_ml","live_cells_cm2")] <- "Live cell density"
      data_table(c("Destination","Quantity",unname(headers)),Map(function(a,values) {
        cells <- c(list(tagList(a$label,tags$small(destination_conditions(a)),
                        if (separate) continued_treatments_ui(starts,a$end_treatment_ids)),
                        paste(a$quantity,"×",a$vessel)),unname(values))
        do.call(tags$tr,lapply(cells,tags$td))
      },allocations,fields))
    })
}
