source("src/load.R")
source("src/ui.R")

stopifnot(blank(NULL),blank(NA_real_),blank(NA_character_),blank("\u3000\u00a0"),!blank(0),!blank(FALSE))
stopifnot(grepl("T[0-9]{2}:[0-9]{2}[+]05:45$",local_input_time("Asia/Kathmandu")))

# Only active fields should reach the shared validator, even when a hidden
# input or an old tab still has a value.
day <- as.Date("2026-12-10")
reg <- list(precision="date",started_on=day,started_at="unused",note="\u3000",passage=0L)
op <- form_operation(list(kind="register_group"),reg,"UTC")
stopifnot(identical(op,list(kind="register_group",passage=0L,started_on=as.character(day))))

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

edit <- list(kind="correct",group=list(id="source"),event_id="record",passage_only=TRUE)
op <- form_operation(edit,list(field="note",edit_passage=0L),"UTC")
stopifnot(op$field=="passage",identical(op$replacement_passage,0L))
cat("PASS: active form fields, blank text, selected sources and edit values.\n")
