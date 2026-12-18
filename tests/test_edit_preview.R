source("src/load.R")
source("src/ui.R")

test_edit_preview <- function() {
  change <- function(field,previous,replacement)
    list(field=field,previous=previous,replacement=replacement)
  find <- function(ui,selector) htmltools::tagQuery(ui)$find(selector)$selectedTags()
  preview <- function(...,impact=NULL) {
    ui <- tags$div(review_edit_ui(list(fields=list(...),impact=impact),"UTC"))
    tables <- find(ui,"table.edit-diff")
    stopifnot(length(tables)==1L)
    rows <- find(tables[[1]],"tr.edit-change")
    cells <- function(selector) vapply(rows,function(row) {
      cell <- find(row,selector)
      stopifnot(length(cell)==1L)
      as.character(cell[[1]])
    },"")
    list(html=as.character(tables[[1]]),before=cells("td.edit-before"),after=cells("td.edit-after"),
         impact=find(ui,"section.review-impact"))
  }
  pair <- function(view,old,new)
    any(grepl(old,view$before,fixed=TRUE) & grepl(new,view$after,fixed=TRUE))
  includes <- function(cells,...) all(vapply(c(...),function(value)
    any(grepl(value,cells,fixed=TRUE)),TRUE))

  impact <- list(list(group_id="child",label="Downstream",metric="Initial medium",
                      previous="Old mix",replacement="New mix"))
  view <- preview(change("medium","Old mix","New mix"),impact=impact)
  stopifnot(length(view$before)==1L,pair(view,"Old mix","New mix"),
    !grepl("Downstream",view$html),length(view$impact)==1L,
    includes(as.character(view$impact[[1]]),"Downstream","Old mix","New mix"))

  # Removing the first row shifts both survivors. One also changes its label.
  dest <- function(id,label,medium,dose,...) list(group_id=id,label=label,quantity=2L,
    vessel_id="flask-id",mode="live_cells",dose=dose,medium=medium,culture_mode="suspension",...)
  old <- dest("retain","Early name","Same medium",123456,volume_per_vessel_ml=4.5)
  new <- modifyList(old,list(label="Later name",volume_per_vessel_ml=6.5))
  sibling <- dest("keep","Sibling","Other medium",654321)
  removed <- dest("drop","Retired","First mix",345678,location="Shelf A",treatment="Drug X")
  added <- dest("add","Fresh","Second mix",456789,location="Shelf B",treatment="Drug Y")
  view <- preview(change("destinations",list(removed,old,sibling),list(new,sibling,added)))
  stopifnot(pair(view,"Early name","Later name"),pair(view,"4.5 mL","6.5 mL"),
    !grepl("Same medium|123456|Sibling|Other medium|654321",view$html),
    grepl("Destination · Retired.*Removed",view$html),grepl("Destination · Fresh.*Added",view$html),
    includes(view$before,"First mix","345678","Shelf A","Drug X"),
    includes(view$after,"Second mix","456789","Shelf B","Drug Y"))

  # The unchanged source and the counter's other inputs must stay out of the diff.
  sources <- function(n) list(list(group_id="main",label="Main source",quantity=2L),
                              list(group_id="pool",label="Pooled source",quantity=n))
  view <- preview(change("source_quantities",sources(3L),sources(5L)))
  stopifnot(length(view$before)==1L,pair(view,"3","5"),
    grepl("Pooled source",view$html),!grepl("Main source",view$html))
  reading <- list(count_mode="total",concentration=823456,viability_pct=87,
                  volume_ml=7.25,instrument="Counter Z")
  view <- preview(change("measurement",reading,modifyList(reading,list(viability_pct=0))))
  stopifnot(length(view$before)==1L,pair(view,"87%","0%"),
            !grepl("823456|7.25|Counter Z",view$html))
  view <- preview(change("measurement",reading,modifyList(reading,list(concentration=0))))
  stopifnot(pair(view,'data-count="823456"','data-count="0"'),
            grepl("cells/mL",view$html,ignore.case=TRUE),!grepl("87%|7.25|Counter Z",view$html))

  # A corrected reading is already the final concentration shown by the editor.
  prior <- list(count_mode="live",concentration=100000,uncorrected_dilution=2,consumed_ml=0.01)
  for (value in c(100000,150000)) {
    after <- counter_values(list(count_mode="live",concentration=value),original=prior)
    view <- preview(change("measurement",prior,after))
    stopifnot(length(view$before)==1L,
      pair(view,'data-count="200000"',as.character(cell_count(value))),
      !grepl("Dilution|Volume taken",view$html),prior$concentration==100000,prior$uncorrected_dilution==2)
  }
  view <- preview(change("measurement",prior,NULL))
  stopifnot(includes(view$html,"Volume taken for counting","10 μL"),
            !grepl("Volume taken for counting (mL)",view$html,fixed=TRUE))
  stopifnot(review_field_label("viability_pct")=="Viability (%)")
  cat("PASS: compact edit previews, destination identity, pooled sources, measurements and impact.\n")
}
test_edit_preview()
