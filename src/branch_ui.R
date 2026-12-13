harvest_quantity_input <- function(row,pooled=FALSE) {
  id <- if (pooled) paste0("harvest_",row$id) else "harvested"
  limit <- paste0(id,"-limit")
  label <- paste("Harvested",unit_name(row$quantity_unit %||% "vessel",TRUE))
  if (pooled) label <- paste(label,"from",row$label)
  div(id=if (pooled) paste0(id,"_row"),class="form-group shiny-input-container",
    tags$label(class="control-label",id=paste0(id,"-label"),`for`=id,label),
    div(class="harvest-quantity",
      tags$input(type="number",class="form-control",id=id,value=1,min=1,max=row$quantity,
        step=1,`aria-describedby`=limit),
      tags$span(id=limit,paste("Max",row$quantity))))
}

destination_tab <- function(i, kind, vessels, source_unit, source_vessel=NULL,source=NULL,label=NULL,amounts=NULL) {
  id <- function(key) paste0("dest_",i,"_",key)
  split <- kind == "split_group"
  unit <- if (!split && is.null(source_vessel)) vessels[[1]]$unit else source_unit
  tabPanel(title=paste(if (split) "Group" else "Destination", i), value=as.character(i),
    div(class="vessel-scope destination",
      field_grid(group_label_input(id("label"),reuse=if (kind=="passage") source,value=label),
        if (!split) vessel_picker(id("vessel_id"), vessels, "Seed into", selected=amounts$vessel_id %||% source_vessel),
        if (!split) wide_field(radioButtons(id("mode"), "Seeding method", inline=TRUE, selected=amounts$mode %||% "ratio",
            choiceNames=list("1:r split ratio", tagList("Live cells per ",unit_text(unit))),
            choiceValues=c("ratio","live_cells"))),
        vessel_quantity(id("quantity"), unit,amounts$quantity %||% 1L),
        if (!split) tagList(
          conditionalPanel(sprintf("input.%s === 'ratio'",id("mode")),
            div(class="form-group shiny-input-container",
              tags$label(class="control-label", `for`=id("ratio"), "Split ratio",tags$span(class="sr-only"," denominator")),
              div(class="input-group", tags$span(class="input-group-addon","1 :"),
                tags$input(type="number",id=id("ratio"),class="form-control",min=0,step="any",
                  value=if (identical(amounts$mode,"ratio")) amounts$dose else 10)))),
          conditionalPanel(sprintf("input.%s === 'live_cells'",id("mode")),
            count_input(id("cells"), tagList("Live cells per ",unit_text(unit)),
              if (identical(amounts$mode,"live_cells")) amounts$dose else 500000)),
          extra_fields("Destination conditions",
            textInput(id("unit_label"),"Physical label (single vessel)"),
            textInput(id("medium"),"Medium"), textInput(id("treatment"),"Initial treatment"),
            textInput(id("location"),"Location"))))))
}

destination_editor <- function(kind, vessels, source_unit, source_vessel, source=NULL,destinations=NULL) {
  split <- kind == "split_group"
  tabs <- lapply(seq_len(max(1L,length(destinations))),function(i)
    destination_tab(i,kind,vessels,source_unit,source_vessel,source,
                    if (length(destinations)) destinations[[i]]$label))
  tags$section(class=paste("destination-editor", if (split) "split-editor"), id="seeding_section",
    `data-source-label`=source$label,
    div(class="section-head", tags$h3(if (split) "New groups" else "Seeding destinations"),
      actionButton("add_output", if (split) "+ Add group" else "+ Add destination")),
    do.call(tabsetPanel,c(tabs,list(id="destination_tabs",type="pills"))),
    if (split) div(class="split-balance",`aria-live`="polite",textOutput("split_balance")),
    actionButton("remove_output", if (split) "Remove this group" else "Remove this destination",
                 class="remove-row"))
}

split_inputs <- function(row,vessels,unit,source_vessel) {
  modes <- c(if (row$quantity>1L) c("New groups"="groups"),
             stats::setNames("identify",paste("Identify one",unit)))
  tagList(
    selectInput("split_mode","Split into",modes,selectize=FALSE),
    if (row$quantity>1L) conditionalPanel("input.split_mode === 'groups'",class="wide-field",
      destination_editor("split_group",vessels,unit,source_vessel,row)),
    conditionalPanel("input.split_mode === 'identify'",class="wide-field",
      group_label_input(title=paste("Label on the",unit),base=row$label),
      tags$small(class="field-hint",paste("Track this",unit,"individually by its physical label."))))
}

display_density <- function(x) {
  if (is.null(x)) return("Unknown")
  cell_count(if (x >= 1) round(x) else signif(x,2))
}

branch_summary <- function(kind,changes,history=FALSE) {
  allocations <- changes$allocations
  measurement <- changes$measurement
  tagList(
    if (!history && kind %in% c("passage","seed_more") && !is.null(changes$destination_passage))
      p(paste("Destination passage ·",changes$destination_passage)),
    if (length(changes$sources)) data_table(c("Parent group","Harvested","Still in culture"),lapply(changes$sources,function(s)
      tags$tr(tags$td(s$label),tags$td(s$harvested),tags$td(s$remaining)))),
    if (length(changes$successors)) data_table(c("Successor","Quantity"),lapply(changes$successors,function(s)
      tags$tr(tags$td(s$label),tags$td(s$quantity)))),
    if (kind=="split_group") p(paste(changes$source,"·",changes$remaining,"of",changes$quantity_before,
      if (changes$remaining) "remain in the source group" else "remain · source group ends")),
    if (!is.null(changes$unit_label)) p(paste(changes$unit_label,"· tracked individually ·",changes$remaining,"remaining in the source group.")),
    if (!is.null(measurement$input$consumed_ml))
      p(paste(ml_to_microliters(measurement$input$consumed_ml), "µL taken for counting")),
    if (!is.null(measurement$counts)) tags$details(class="extra-fields",
      tags$summary(if (blank(measurement$counts$live_cells)) "Cell count details" else
        tags$span("Cell count · ", cell_count(measurement$counts$live_cells), " live cells")),
      data_table(c("Measure","Live","Total","Dead"),lapply(c("_ml",""),function(suffix) {
        count <- function(key) cell_count(measurement$counts[[paste0(key,"_cells",suffix)]])
        tags$tr(tags$td(if (nzchar(suffix)) "Cells/mL" else "Cells in suspension"),
          tags$td(count("live")),tags$td(count("total")),tags$td(count("dead")))
      }))),
    if (length(allocations))
      data_table(c("Destination","Quantity","Requested dose","Volume to seed","Live cells","Live cells/cm²"),
        lapply(allocations,function(a) tags$tr(tags$td(a$label,tags$small(paste(c(a$medium,a$treatment,a$location),collapse=" · "))),tags$td(paste(a$quantity,"×",a$vessel)),
          tags$td(if(a$mode=="ratio") paste0("1:",a$dose) else tagList(cell_count(a$dose),paste(" /",a$unit))),
          tags$td(if (is.null(a$ml_per_unit)) "Unknown" else paste(a$ml_per_unit,"mL /",a$unit)),
          tags$td(if (is.null(a$live_per_unit)) "Unknown" else tagList(cell_count(a$live_per_unit),paste(" /",a$unit)),
                  if (a$mode=="live_cells") tags$small("Target")),
          tags$td(display_density(a$live_per_cm2),if (a$mode=="live_cells" && !is.null(a$live_per_cm2)) tags$small("Target"))))))
}
