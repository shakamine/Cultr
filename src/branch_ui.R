destination_tab <- function(i, kind, vessels, source_unit, source_vessel=NULL) {
  id <- function(key) paste0("dest_",i,"_",key)
  split <- kind == "split_group"
  unit <- if (!split && is.null(source_vessel)) vessels[[1]]$unit else source_unit
  tabPanel(title=paste(if (split) "Group" else "Destination", i), value=as.character(i),
    div(class="vessel-scope destination",
      field_grid(textInput(id("label"), "Group label"),
        if (!split) vessel_picker(id("vessel_id"), vessels, "Seed into", selected=source_vessel),
        if (!split) wide_field(radioButtons(id("mode"), "Seeding method", inline=TRUE, selected="ratio",
            choiceNames=list("1:r split ratio", tagList("Live cells per ",unit_text(unit))),
            choiceValues=c("ratio","live_cells"))),
        vessel_quantity(id("quantity"), unit),
        if (!split) tagList(
          conditionalPanel(sprintf("input.%s === 'ratio'",id("mode")),
            div(class="form-group shiny-input-container",
              tags$label(class="control-label", `for`=id("ratio"), "Split ratio",tags$span(class="sr-only"," denominator")),
              div(class="input-group", tags$span(class="input-group-addon","1 :"),
                tags$input(type="number",id=id("ratio"),class="form-control",min=0,step="any",value=10)))),
          conditionalPanel(sprintf("input.%s === 'live_cells'",id("mode")),
            numericInput(id("cells"), tagList("Live cells per ",unit_text(unit)), 500000, min=0)),
          extra_fields("Destination conditions",
            textInput(id("unit_label"),"Physical label (single vessel)"),
            textInput(id("medium"),"Medium"), textInput(id("treatment"),"Treatment"),
            textInput(id("location"),"Location"))))))
}

destination_editor <- function(kind, vessels, source_unit, source_vessel, source=NULL) {
  split <- kind == "split_group"
  tabs <- lapply(seq_len(if (split) 2L else 1L), destination_tab, kind=kind,
                 vessels=vessels, source_unit=source_unit, source_vessel=source_vessel)
  tags$section(class=paste("destination-editor", if (split) "split-editor"), id="seeding_section",
    div(class="section-head", tags$h3(if (split) "New groups" else "Seeding destinations"),
      actionButton("add_output", if (split) "+ Add group" else "+ Add destination")),
    do.call(tabsetPanel, c(tabs, list(id="destination_tabs", type="pills"))),
    if (kind=="passage") conditionalPanel(sprintf("input.harvested === %d && input.destination_tabs === '1'",source$quantity),
      tags$button(type="button",class="group-link reuse-label",`data-reuse-label`=source$label,"Use source label")),
    actionButton("remove_output", if (split) "Remove this group" else "Remove this destination",
                 class="remove-row"))
}

display_density <- function(x) {
  if (is.null(x)) return("Unknown")
  format(if (x >= 1) round(x) else signif(x,2), big.mark=",", scientific=FALSE, trim=TRUE)
}

branch_summary <- function(kind,changes) {
  allocations <- changes$allocations
  measurement <- changes$measurement
  tagList(
    if (length(changes$sources)) data_table(c("Parent group","Harvested","Still in culture"),lapply(changes$sources,function(s)
      tags$tr(tags$td(s$label),tags$td(s$harvested),tags$td(s$remaining)))),
    if (length(changes$successors)) data_table(c("Successor","Quantity"),lapply(changes$successors,function(s)
      tags$tr(tags$td(s$label),tags$td(s$quantity)))),
    if (!is.null(changes$unit_label)) p(paste(changes$unit_label,"· tracked individually ·",changes$remaining,"remaining in the source group.")),
    if (kind=="treat") p(paste(changes$previous_treatment %||% "Untreated","→",changes$treatment)),
    if (!is.null(measurement$input$consumed_ml))
      p(paste(ml_to_microliters(measurement$input$consumed_ml), "µL taken for counting")),
    if (!is.null(measurement$counts)) tags$details(class="extra-fields",
      tags$summary(if (blank(measurement$counts$live_cells)) "Cell count details" else
        paste("Cell count ·", measurement$counts$live_cells, "live cells")),
      field_pairs(measurement$counts)),
    if (length(allocations))
      data_table(c("Destination","Quantity","Requested dose","Volume to seed","Live cells","Live cells/cm²"),
        lapply(allocations,function(a) tags$tr(tags$td(a$label,tags$small(paste(c(a$medium,a$treatment,a$location),collapse=" · "))),tags$td(paste(a$quantity,a$unit,a$vessel)),
          tags$td(if(a$mode=="ratio") paste0("1:",a$dose) else paste(a$dose,"/",a$unit)),
          tags$td(if (is.null(a$ml_per_unit)) "Unknown" else paste(a$ml_per_unit,"mL /",a$unit)),
          tags$td(if (is.null(a$live_per_unit)) "Unknown" else paste(a$live_per_unit,"/",a$unit),
                  if (a$mode=="live_cells") tags$small("Target")),
          tags$td(display_density(a$live_per_cm2),if (a$mode=="live_cells" && !is.null(a$live_per_cm2)) tags$small("Target"))))))
}
