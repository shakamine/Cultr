destination_inputs <- function(i, kind, vessels) {
  id <- function(k) paste0("dest_",i,"_",k)
  div(class="destination", tags$h4(paste("Destination",i)),
      textInput(id("label"),"Group label"), numericInput(id("quantity"),"Occupied units",1,min=1,step=1),
      if (kind!="split_group") tagList(
        selectInput(id("vessel_id"),"Vessel",vessels,selectize=FALSE),
        selectInput(id("mode"),"Dose basis",c("1:r parent-equivalent ratio"="ratio","Live cells per unit"="live_cells"),selectize=FALSE),
        numericInput(id("dose"),"Ratio denominator r or live cells per unit",10,min=0),
        tags$details(tags$summary("Destination conditions"),
          textInput(id("unit_label"),"Physical label for one identified destination (optional)"),
          textInput(id("medium"),"Medium override"),textInput(id("treatment"),"Treatment override"),
          textInput(id("location"),"Location override"))))
}

branch_summary <- function(kind,changes) {
  allocations <- changes$allocations
  measurement <- changes$measurement
  tagList(
    if (length(changes$sources)) data_table(c("Parent","Harvested","Remaining"),lapply(changes$sources,function(s)
      tags$tr(tags$td(s$label),tags$td(s$harvested),tags$td(s$remaining)))),
    if (length(changes$successors)) data_table(c("Successor","Quantity"),lapply(changes$successors,function(s)
      tags$tr(tags$td(s$label),tags$td(s$quantity)))),
    if (!is.null(changes$unit_label)) p(paste("Identify",changes$unit_label,"·",changes$remaining,"remaining in the source.")),
    if (kind=="treat") p(paste(changes$previous_treatment %||% "Untreated","→",changes$treatment)),
    if (!is.null(measurement$counts)) field_pairs(measurement$counts),
    if (length(allocations)) tagList(
      data_table(c("Destination","Units","Dose / unit","mL / unit","Live cells / unit","Live cells/cm²"),
        lapply(allocations,function(a) tags$tr(tags$td(a$label,tags$small(paste(c(a$medium,a$treatment,a$location),collapse=" · "))),tags$td(paste(a$quantity,a$unit,a$vessel)),
          tags$td(if(a$mode=="ratio") paste0("1:",a$dose) else paste(a$dose,"live")),
          tags$td(a$ml_per_unit %||% "Unknown"),tags$td(a$live_per_unit %||% "Unknown"),
          tags$td(a$live_per_cm2 %||% "Unknown")))),
      p(paste("Volume allocated (mL):",changes$allocated_ml %||% "Unknown",
              "· Remaining (mL):",changes$available_ml %||% "Unknown"))))
}
