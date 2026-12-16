source("src/load.R")
source("src/ui.R")

zone <- "America/New_York"
zone_at <- function(at, tz = zone) time_zone_label(tz, as.POSIXct(at, tz = "UTC"))
stopifnot(zone_at("2026-03-08 06:59:59") == "Time zone: EST",
          zone_at("2026-03-08 07:00:00") == "Time zone: EDT",
          zone_at("2026-11-01 05:59:59") == "Time zone: EDT",
          zone_at("2026-11-01 06:00:00") == "Time zone: EST",
          zone_at("2026-12-10 10:15:00", "Asia/Kathmandu") == "Time zone: UTC+5:45",
          zone_at("2026-12-10 10:15:00", "America/St_Johns") == "Time zone: NST",
          zone_at("2026-12-10 10:15:00", "UTC") == "Time zone: UTC")
fall <- quarter_hours("2026-11-01", zone)
spring <- quarter_hours("2026-03-08", zone)
winter <- quarter_hours("2026-12-10", zone)
stopifnot(time_choices(winter)[["10:15"]]=="2026-12-10T15:15:00Z",
          time_choices(fall)[["01:15 EST"]]=="2026-11-01T06:15:00Z",
          local_time("2026-12-10T15:15:23Z",zone)=="2026-12-10 10:15")
stopifnot(length(fall) == 100, !anyDuplicated(fall), length(spring) == 92,
          !any(grepl("^02:", names(spring))), length(winter) == 96,
          fall[["01:15 EDT"]] == "2026-11-01T05:15:00Z",
          fall[["01:15 EST"]] == "2026-11-01T06:15:00Z",
          winter[["10:15 EST"]] == "2026-12-10T15:15:00Z")
manual <- list(performed_mode="pick", performed_day=as.Date("2026-11-01"), performed_clock="01:15 EST")
stopifnot(performed_value(manual,zone) == fall[["01:15 EST"]])
manual$performed_slot <- fall[["01:15 EST"]]
manual$performed_clock <- NULL
err <- tryCatch(performed_value(manual,zone), cultr_error=identity)
stopifnot(inherits(err,"cultr_error"), err$field=="occurred_at")
time_open <- function(initial=NULL) {
  form <- as.character(performed_input(zone,initial))
  stopifnot(grepl('<details id="performed_mode"',form,fixed=TRUE))
  grepl('<details [^>]* open',form)
}
stopifnot(!time_open(), !time_open("2026-12-10"), time_open("2026-12-10T15:15:00Z"))
stopifnot(utc_instant("2026-12-10T10:15-05:00","started_at")=="2026-12-10T15:15:00Z",
          utc_instant("2026-12-10T15:15Z","started_at")=="2026-12-10T15:15:00Z",
          utc_instant("2026-12-10T15:15:59Z","occurred_at")=="2026-12-10T15:15:00Z")
change <- as.character(review_edit_ui(list(fields=list(list(field="occurred_at",previous=fall[["01:15 EDT"]],
                                                            replacement=fall[["01:15 EST"]]))),zone))
stopifnot(any(grepl("01:15 EDT",change)),any(grepl("01:15 EST",change)))
typed <- function(value,day="2026-12-10") performed_value(list(performed_mode="pick",
  performed_day=as.Date(day),performed_clock=value,performed_slot=winter[["10:15 EST"]]),zone)
for (value in c("9:37","09:37","937","0937"))
  stopifnot(typed(value)=="2026-12-10T14:37:00Z")
stopifnot(typed("00:00")=="2026-12-10T05:00:00Z",
          typed("23:59")=="2026-12-11T04:59:00Z",
          typed("01:39 EDT","2026-11-01")=="2026-11-01T05:39:00Z",
          typed("01:39 EST","2026-11-01")=="2026-11-01T06:39:00Z",
          performed_value(list(performed_mode="day",performed_day=as.Date("2026-11-01"),
                               performed_clock="01:39"),zone)=="2026-11-01",
          local_time(NULL,zone)=="Unknown")
edit_clock <- function(instant) {
  input <- htmltools::tagQuery(performed_input(zone,instant))$find("#performed_clock")
  input$selectedTags()[[1]]$attribs$value
}
stopifnot(edit_clock("2026-12-10T14:37:00Z")=="09:37",
          edit_clock("2026-11-01T05:39:00Z")=="01:39 EDT",
          edit_clock("2026-11-01T06:39:00Z")=="01:39 EST")
dates <- c("2026-12-10",NA_character_,"2026-12-10T05:00:00Z")
stopifnot(identical(local_time(dates,zone),c("2026-12-10",NA,"2026-12-10 00:00")),
          identical(local_time(dates,zone,compact=TRUE),c("Dec 10",NA,"Dec 10, 00:00")),
          identical(local_time(character(),zone,compact=TRUE),character()))
reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
for (bad in c("","13:60","24:00","10:15:01","test")) reject(typed(bad))
reject(typed("02:30","2026-03-08"))
reject(typed("01:39","2026-11-01"))
reject(performed_value(list(performed_mode="day",performed_day="2026-02-29"),zone))
reject(performed_value(list(performed_mode="day",performed_day=as.Date(character())),zone))
for (bad in list(NULL,character(),NA_character_,c("2026-01-01","2026-01-02"),"2026-11-31","2026-12-"))
  reject(calendar_date(bad,"Date"))
reject(utc_instant("2026-12-10T15:15:60Z","occurred_at"))
cat("PASS: date default, optional minutes, quarter hours, DST and date validation.\n")
