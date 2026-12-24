source("src/load.R")
source("src/ui.R")

test_group_header <- function() {
  # One minute on either side of midnight is a different lab day, even
  # when both timestamps have the same UTC date. Date-only records stay local.
  zone <- "America/New_York"
  now <- as.POSIXct("2026-03-09 04:01:00",tz="UTC")
  age <- function(at) treatment_age(at,zone,now)
  stopifnot(age("2026-03-09")=="Active · 0 days",
            age("2026-03-09T03:59:00Z")=="Active · 1 day",
            age("2026-03-07")=="Active · 2 days",
            startsWith(age("2026-03-10"),"Starts "))

  day <- as.Date(Sys.time(),tz=zone)
  group <- list(id="a",label="H07",cell_line="Example",quantity=2L,quantity_unit="dish",
    vessel="10 cm",passage=4L,status="active",last_observation_group_id="b",
    last_observation_group_label="H04",last_observed_at=as.character(day),last_confluence_pct=45,
    last_feed_at=as.character(day-1L),last_feed_kind="passage",ongoing_treatments=list(
      list(id="start-1",treatment="First",occurred_at=as.character(day-2L)),
      list(id="start-2",treatment="Second",occurred_at=as.character(day-3L))))
  parents <- list(list(id="b",label="H04"))
  header <- function() as.character(group_header(group,parents,zone))
  contains <- function(html,...) all(vapply(c(...),grepl,TRUE,x=html,fixed=TRUE))
  stopifnot(contains(header(),"H07","2 × 10 cm","P4",'data-source-id="b"','id="observe"',
                     "45%","Confluence","From H04","Last feed","Yesterday (passage)","Active · 2 days",
                     "Active · 3 days","End treatment",'id="feed"','id="action_passage"',
                     'id="action_note"',"More actions","Regroup","Collect supernatant"))
  for (grid in c(TRUE,FALSE)) {
    markup <- as.character(culture_inventory(list(group),NULL,zone,grid))
    stopifnot(contains(markup,"First","+1","Active · 2 days","Yesterday (passage)",
                       'data-treatments="Second — Active · 3 days"'))
  }
  group$last_feed_at <- as.character(day)
  stopifnot(last_feed_text(group,zone)=="Today (passage)")
  group$last_feed_at <- as.character(day-2L)
  stopifnot(last_feed_text(group,zone)=="2 days ago (passage)")
  group$last_feed_kind <- "feed"
  stopifnot(last_feed_text(group,zone)=="2 days ago")
  group$last_observed_at <- NULL
  group$ongoing_treatments <- list()
  stopifnot(contains(header(),"No observation",'id="observe"'),!grepl("End treatment",header()))
  group$status <- "ended"
  stopifnot(contains(header(),"Ended","H07","P4",'data-source-id="b"'),
            !grepl("action-button|More actions|Last feed",header()))
}

test_group_header()
cat("PASS: shared group header, inventory treatment ages and lab calendar boundaries.\n")
