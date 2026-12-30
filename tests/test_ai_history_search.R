source("src/load.R")

# Exercise the same fictional histories used for model checks, without an API.
test_ai_history_search <- function() {
  Sys.setenv(CULTR_TZ="America/New_York")
  path <- tempfile(fileext=".sqlite")
  today <- create_demo(path)
  db <- DBI::dbConnect(RSQLite::SQLite(),path,flags=RSQLite::SQLITE_RO)
  on.exit({DBI::dbDisconnect(db); unlink(path)})
  day <- function(n) as.character(today+n)
  search <- function(domain="events",...,check_ask=FALSE) {
    args <- object(domain=domain,...)
    mcp <- dispatch_tool(db,"search_records",args,list(channel="mcp",client="History search"))
    if (check_ask) {
      ask <- ai_tool_result(db,"search_records",args)
      stopifnot(!ask$incomplete,identical(ask$content,json(mcp)))
    }
    mcp
  }

  # One current plan is pending with no observation recorded today.
  planned <- search("plans",kind="observe",status="pending",day_from=day(0),day_to=day(0))
  stopifnot(planned$total_records==1L,planned$records[[1]]$label=="H13",
            search(kind="observe",day_from=day(0),day_to=day(0))$total_records==0L)
  yesterday <- search(kind="observe",day_from=day(-1),day_to=day(-1),check_ask=TRUE)
  summary <- search(kind="observe",day_from=day(-1),day_to=day(-1),
                    fields=list("group_id","group_label"),summary_only=TRUE,check_ask=TRUE)
  stopifnot(is.null(summary$records),summary$total_records==yesterday$total_records,
            grepl("summary_only=false",summary$lookup_hint$message,fixed=TRUE))
  stopifnot(setequal(ai_values(yesterday$records,"label"),c("H11","H12","H13")))

  # One shared transfer with two destinations and two later partial transfers.
  line <- "HEK999 (Demo)"
  abbreviation <- search(kind="passage",cell_line="HEK999")
  stopifnot(!length(abbreviation$records),abbreviation$total_records==0L,
            identical(abbreviation$lookup_hint$candidates,list(line)),
            identical(dispatch_read_tool(db,"list_cultures",object(cell_line="HEK999"))$lookup_hint,
                      abbreviation$lookup_hint),
            !is.null(search(cell_line="H11",summary_only=TRUE)$lookup_hint),
            is.null(search(cell_line=line,day_from=day(10))$lookup_hint),
            grepl("kind",search("plans",search="observe",day_from=day(0))$lookup_hint$message),
            is.null(search("plans",search="note",day_from=day(10))$lookup_hint),
            is.null(search(search="task",day_from=day(10))$lookup_hint))
  readings <- search(kind="observe",cell_line=line,limit=100L,
                     fields=list("label","culture_day","confluence_pct"))$records
  fourth <- Filter(function(x) x$culture_day==4L,readings)
  days <- search(kind="observe",cell_line=line,day_from=day(-5),limit=1L)
  stopifnot(days$distinct_days==3L,days$total_records==7L,days$has_more,
            search(kind="observe",cell_line=line,day_from=day(-5),summary_only=TRUE)$distinct_days==3L)
  values <- setNames(vapply(fourth,`[[`,0,"confluence_pct"),ai_values(fourth,"label"))
  stopifnot(values["H01"]==53,values["H02"]==50,!"H03" %in% names(values),values["H11"]==48,
            any(vapply(readings,function(x) x$label=="H13" && x$culture_day==6L,TRUE)))
  transfers <- search(kind="passage",cell_line=line)
  stopifnot(transfers$total_records==3L,!anyDuplicated(ai_values(transfers$records,"id")),
            setequal(ai_values(transfers$records,"label"),c("H10","H11","H12")))
  counts <- search(kind="passage",cell_line=line,fields=list("label","pooled","source_live_cells",
    "vessels_harvested","vessels_before","source_vessel","destination_labels"))$records
  counts <- setNames(counts,ai_values(counts,"label"))
  stopifnot(is.null(counts$H10$source_live_cells),counts$H10$destination_labels=="H11, H12",
            !counts$H10$pooled,counts$H10$vessels_harvested==3L,
            counts$H11$vessels_before==3L,counts$H11$vessels_harvested==1L,
            counts$H11$source_live_cells==3600,counts$H12$source_live_cells==5200)
  for (kind in c("feed","treat")) {
    action <- search(kind=kind,day_from=day(-3),day_to=day(-3),
      fields=list("group_id","observation_event_id","observation_lab_time"))$records[[1]]
    reading <- search(ids=list(action$observation_event_id),
      fields=list("kind","group_id","lab_time","confluence_pct"))$records[[1]]
    stopifnot(reading$kind=="observe",reading$group_id==action$group_id,
              reading$lab_time==action$observation_lab_time,
              reading$confluence_pct==if (kind=="feed") 48 else 54)
  }
  cat("PASS: shared Ask and MCP history lookups on synthetic records.\n")
}
test_ai_history_search()
