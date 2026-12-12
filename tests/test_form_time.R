source("src/load.R")
source("src/ui.R")

zone <- "America/New_York"
offset_at <- function(at, tz = zone) zone_offset_label(tz, as.POSIXct(at, tz = "UTC"))
stopifnot(offset_at("2026-03-08 06:59:59") == "TZ: UTC-5",
          offset_at("2026-03-08 07:00:00") == "TZ: UTC-4",
          offset_at("2026-11-01 05:59:59") == "TZ: UTC-4",
          offset_at("2026-11-01 06:00:00") == "TZ: UTC-5",
          offset_at("2026-12-10 10:15:00", "Asia/Kathmandu") == "TZ: UTC+5:45",
          offset_at("2026-12-10 10:15:00", "America/St_Johns") == "TZ: UTC-3:30",
          offset_at("2026-12-10 10:15:00", "UTC") == "TZ: UTC")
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
manual <- list(performed_mode="pick", performed_day=as.Date("2026-11-01"), performed_slot=fall[["01:15 EST"]])
stopifnot(performed_value(manual,zone) == fall[["01:15 EST"]])
manual$performed_day <- as.Date("2026-11-02")
err <- tryCatch(performed_value(manual,zone), cultr_error=identity)
stopifnot(inherits(err,"cultr_error"), err$field=="occurred_at")
before <- utc_now()
now <- performed_value(list(performed_mode="now"),zone)
stopifnot(before <= now, now <= utc_now())
cat("PASS: local quarter-hour choices, both DST transitions, date validation and default current time.\n")
