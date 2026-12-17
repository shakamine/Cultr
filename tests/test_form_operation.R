source("src/load.R")
source("src/ui.R")

stopifnot(blank(NULL),blank(NA_real_),blank(NA_character_),blank("\u3000\u00a0"),!blank(0),!blank(FALSE))

# Only active fields should reach the shared validator, even when a hidden
# input or an old tab still has a value.
day <- as.Date("2026-12-10")
reg <- list(performed_mode="day",performed_day=day,performed_clock="unused",note="\u3000",passage=0L)
op <- form_operation(list(kind="register_group"),reg,"UTC")
stopifnot(identical(op,list(kind="register_group",started_on=as.character(day),passage=0L)))
reg$start_unknown <- TRUE
op <- form_operation(list(kind="register_group"),reg,"UTC")
stopifnot(identical(op,list(kind="register_group",passage=0L)))

f <- list(kind="passage",group=list(id="source",passage=0L))
inputs <- list(performed_mode="day",performed_day=day,harvested=1L,
  count_mode="",instrument="hidden",destination_passage=9L,
  dest_1_label="removed",dest_2_label="new",dest_2_mode="ratio",dest_2_ratio=5,dest_2_cells=20,
  harvest_first=3L,harvest_second=2L)
collect <- function(ids) form_operation(f,inputs,"UTC",dest_ids=2L,pool_ids=ids)
op <- collect(c("first","second"))
stopifnot(op$occurred_at==as.character(day),is.null(op$instrument),is.null(op$destination_passage),
          identical(op$outputs,list(list(label="new",mode="ratio",dose=5))),
          identical(op$additional_pooled_sources,list(list(group_id="first",harvested=3L),
                                                     list(group_id="second",harvested=2L))))
for (value in list(3L,NA_real_,NULL,1.5)) {
  inputs$harvest_first <- value
  selected <- collect("first")$additional_pooled_sources
  stopifnot(length(selected)==1L,identical(selected[[1]]$harvested,value))
}
stopifnot(is.null(collect(character())$additional_pooled_sources))

# A vial label is independent of the optional reading. Switching back to
# Uncounted omits hidden counter inputs, including the suspension volume.
for (kind in c("freeze","thaw")) {
  vial <- list(kind=kind,external=TRUE)
  entered <- list(performed_mode="day",performed_day=day,count_mode="live",vial_mode="cells",vials=2L,
                  cells_per_vial=200,concentration=0,volume_ml=2,consumed_ul=25,instrument="Hidden",uncorrected_dilution=2)
  counted <- form_operation(vial,entered,"UTC")
  stopifnot(counted$cells_per_vial==200,
            identical(measurement_input(counted),list(count_mode="live",concentration=0,volume_ml=2)))
  entered$count_mode <- ""
  label <- form_operation(vial,entered,"UTC")
  stopifnot(label$cells_per_vial==200,!length(measurement_input(label)))
}
inputs$volume_ml <- 5
stopifnot(identical(measurement_input(collect(character())),list(volume_ml=5)))

# Preserve the original raw count when editing other fields on an older
# record. A new value entered on the form is already a final concentration.
prior <- list(count_mode="live",concentration=14,volume_ml=2,viability_pct=80,
              uncorrected_dilution=1.5,instrument="Recorded",consumed_ml=0.01)
shown <- list(count_mode="live",concentration=21,volume_ml=2,viability_pct=80)
stopifnot(counter_concentration(prior)==shown$concentration,
          identical(counter_values(shown,original=prior),prior))
shown$concentration <- 20
changed <- counter_values(shown,original=prior)
stopifnot(is.null(changed$uncorrected_dilution),measurement(changed)$counts$live_cells==40)
shown$count_mode <- ""
stopifnot(!length(counter_values(shown,original=prior)),
          identical(counter_values(shown,passage=TRUE,original=prior),list(volume_ml=2)))

# Whole numbers in a saved JSON record come back as integers.
prior <- decode('{"count_mode":"live","concentration":30000000,"volume_ml":2,"uncorrected_dilution":100}')
shown <- list(count_mode="live",concentration=3e9,volume_ml=2L)
unchanged <- counter_values(shown,original=prior)
stopifnot(identical(counter_concentration(prior),shown$concentration),identical(unchanged,prior),
          identical(measurement(unchanged)$counts$live_cells,6e9),
          isTRUE(counter_concentration(list(concentration=0L,uncorrected_dilution=100L))==0),
          is.null(counter_concentration(list(uncorrected_dilution=100L))))

# Blank contents need confirmation. Hidden values from the other mode never count.
stock <- list(vials=1L,vial_mode="cells",cells_per_vial="",wells_per_vial=1,confluence_pct=0)
freeze <- form_operation(list(kind="freeze"),c(list(performed_mode="day",performed_day=day),stock),"UTC")
stopifnot(!any(names(vial_fields) %in% names(freeze)),
          identical(important_omission(freeze)$title,"Unknown contents per vial"))
stock$vial_mode <- "wells"
stock$cells_per_vial <- 100
stopifnot(identical(vial_values(stock),list(wells_per_vial=1,confluence_pct=0)))
for (key in c("wells_per_vial","confluence_pct")) {
  partial <- stock
  partial[[key]] <- NA_real_
  error <- tryCatch(vial_values(partial),cultr_error=identity)
  stopifnot(inherits(error,"cultr_error"),grepl("both well equivalents and confluence",error$message))
}
stock$wells_per_vial <- stock$confluence_pct <- NA_real_
combined <- form_operation(f,c(inputs,stock,list(include_freeze=TRUE)),"UTC",dest_ids=2L)
stopifnot(identical(combined$freeze,list(vials=1L)),
          identical(important_omission(combined)$title,"Unknown contents per vial"))

edit <- list(kind="correct",group=list(id="source"),event_id="record")
op <- form_operation(edit,list(edit_passage=0L),"UTC")
stopifnot(op$field=="passage",identical(op$replacement_passage,0L))
cat("PASS: active form fields, blank text, selected sources and edit values.\n")
