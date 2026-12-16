group_label_checks <- function(db,kind,ids,labels,base,parents,stored,planned,reserved,original=NULL) {
  keys <- label_keys(labels)
  repeated <- duplicated(keys) | duplicated(keys,fromLast=TRUE)
  used <- c(stored$label,planned)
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
      reserved="Reserved for a planned group.",duplicate="Already used in another destination.",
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

copy_destination <- function(input,i) {
  value <- function(key) input[[paste0("dest_",i,"_",key)]]
  mode <- value("mode")
  # Copy the active method only. The new label still uses the usual suggestions.
  list(vessel_id=value("vessel_id"),quantity=value("quantity"),mode=mode,
       dose=value(if (identical(mode,"live_cells")) "cells" else "ratio"),
       medium=value("medium"),location=value("location"),treatment=value("treatment"))
}

destination_tab <- function(i,vessels,source_vessel,source,label=NULL,amounts=NULL,use_conditions=FALSE,added=FALSE,media=character()) {
  id <- function(key) paste0("dest_",i,"_",key)
  unit <- if (is.null(source_vessel)) vessels[[1]]$unit else source$quantity_unit
  tabPanel(title=paste("Destination",i),value=as.character(i),
    div(class=paste("vessel-scope destination",if (added) "added-destination"),
      field_grid(
        wide_field(group_label_input(id("label"),base=source$label,value=label)),
        vessel_picker(id("vessel_id"),vessels,"Seed into",selected=amounts$vessel_id %||% source_vessel),
        vessel_quantity(id("quantity"),unit,amounts$quantity %||% 1L),
        wide_field(radioButtons(id("mode"),"Seeding method",inline=TRUE,selected=amounts$mode %||% "ratio",
          choiceNames=list("1:r split ratio",tagList("Live cells per ",unit_text(unit))),
          choiceValues=c("ratio","live_cells"))),
        conditionalPanel(sprintf("input.%s === 'ratio'",id("mode")),class="wide-field",
          div(class="form-group shiny-input-container",
            tags$label(class="control-label",`for`=id("ratio"),"Split ratio",tags$span(class="sr-only"," denominator")),
            div(class="input-group",tags$span(class="input-group-addon","1 :"),
              tags$input(type="number",id=id("ratio"),class="form-control",min=0,step="any",
                value=if (identical(amounts$mode,"ratio")) amounts$dose)))),
        conditionalPanel(sprintf("input.%s === 'live_cells'",id("mode")),class="wide-field",
          count_input(id("cells"),tagList("Live cells per ",unit_text(unit)),
            if (identical(amounts$mode,"live_cells")) amounts$dose)),
        extra_fields("More options",
          medium_input(media,id("medium"),value=if (use_conditions) amounts$medium else source$medium),
          textInput(id("location"),"Location",(if (use_conditions) amounts$location else source$location) %||% ""),
          wide_field(textInput(id("treatment"),"Initial treatment",amounts$treatment %||% ""))))))
}

destination_editor <- function(vessels,source_vessel,source,destinations=NULL,editing=FALSE,media=character(),
                               freeze=NULL,freezing_media=character()) {
  tabs <- lapply(seq_len(max(1L,length(destinations))),function(i)
    destination_tab(i,vessels,source_vessel,source,if (length(destinations)) destinations[[i]]$label,
                    if (editing) destinations[[i]],use_conditions=editing,media=media))
  tags$section(class="destination-editor",id="seeding_section",
    div(class="section-head",tags$h3("Seeding destinations"),
      div(class="actions",actionButton("add_output","+ Add destination"),
          if (!editing) actionButton("duplicate_output","Duplicate",
            title="Copy this destination with a blank group label"))),
    do.call(tabsetPanel,c(tabs,list(id="destination_tabs",type="pills"))),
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
    group_label_input(paste0(prefix,"label"),base=source$label,value=saved$label),
    vessel_quantity(paste0(prefix,"quantity"),source$quantity_unit,saved$quantity %||% 1L,source$quantity-1L),
    tags$button(type="button",class="group-link remove-split",`data-remove-split`=i,
      `aria-label`=paste("Remove destination",i),"Remove"))
}

split_inputs <- function(source,destinations=NULL) {
  tags$section(class="destination-editor split-editor wide-field",
    div(class="section-head",tags$h3("New groups"),actionButton("add_output","+ Add group")),
    div(id="split_destinations",`data-quantity`=source$quantity,`data-available`=source$max_quantity,
      if (length(destinations))
        lapply(seq_along(destinations),function(i) split_row(i,source,destinations[[i]])) else split_row(1L,source)),
    div(class="split-balance",`aria-live`="polite",textOutput("split_balance")))
}

cell_count_table <- function(counts) {
  data_table(c("Measure","Live","Total","Dead"),lapply(c("_ml",""),function(suffix) {
    count <- function(key) cell_count(counts[[paste0(key,"_cells",suffix)]])
    tags$tr(tags$td(if (nzchar(suffix)) "Cells/mL" else "Cells in suspension"),
      tags$td(count("live")),tags$td(count("total")),tags$td(count("dead")))
  }))
}

seed_volume <- function(ml,unit) {
  if (is.null(ml)) return("Unknown")
  amount <- if (ml<1) ml_to_microliters(ml) else ml
  label <- if (amount>0 && amount<0.1) "<0.1" else format(round(amount,1),scientific=FALSE,trim=TRUE)
  paste(label,if (ml<1) "μL" else "mL","/",unit)
}

allocation_values <- function(a) {
  target <- a$mode=="live_cells"
  list("Requested dose"=if (is.null(a$dose)) tagList("Unknown",
         tags$small(if (target) paste("Live cells /",a$unit) else "Split ratio"))
       else if (target) tagList(cell_count(a$dose),paste(" /",a$unit)) else paste0("1:",a$dose),
       "Volume to seed"=seed_volume(a$ml_per_unit,a$unit),
       "Live cells"=tagList(if (is.null(a$live_per_unit)) "Unknown" else tagList(cell_count(a$live_per_unit),paste(" /",a$unit)),
                            if (target && !is.null(a$dose)) tags$small("Target")),
       "Live cells/cm²"=tagList(cell_density(a$live_per_cm2),if (target && !is.null(a$live_per_cm2)) tags$small("Target")))
}

split_balance <- function(changes) {
  paste(changes$remaining,"of",changes$quantity_before,
        if (changes$remaining) "remain in the source group" else "remain · source group ends")
}

branch_history <- function(kind,changes) {
  allocations <- changes$allocations
  measurement <- changes$measurement
  tagList(
    if (length(changes$sources)) data_table(c("Parent group","Harvested","Still in culture"),lapply(changes$sources,function(s)
      tags$tr(tags$td(s$label),tags$td(s$harvested),tags$td(s$remaining)))),
    if (length(changes$successors)) data_table(c("Successor","Quantity"),lapply(changes$successors,function(s)
      tags$tr(tags$td(s$label),tags$td(s$quantity)))),
    if (kind=="split_group") p(paste(changes$source,"·",split_balance(changes))),
    if (!is.null(measurement$input$consumed_ml))
      p(paste(ml_to_microliters(measurement$input$consumed_ml), "µL taken for counting")),
    if (!is.null(measurement$counts)) tags$details(class="extra-fields",
      tags$summary(if (blank(measurement$counts$live_cells)) "Cell count details" else
        tags$span("Cell count · ", cell_count(measurement$counts$live_cells), " live cells")),
      cell_count_table(measurement$counts)),
    if (length(allocations)) {
      fields <- lapply(allocations,allocation_values)
      data_table(c("Destination","Quantity",names(fields[[1]])),Map(function(a,values) {
        cells <- c(list(tagList(a$label,tags$small(paste(c(a$medium,a$treatment,a$location),collapse=" · "))),
                        paste(a$quantity,"×",a$vessel)),unname(values))
        do.call(tags$tr,lapply(cells,tags$td))
      },allocations,fields))
    })
}
