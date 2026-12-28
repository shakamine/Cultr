source("src/load.R")
source("src/ui.R")

test_suspension_entry <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Suspension entry test")
  zone <- "UTC"
  day <- "2026-12-05"
  save <- function(kind,...) {
    draft <- preview_operation(db,list(kind=kind,...))
    commit_operation(db,draft$draft_id,new_id(db),ctx)
  }
  line <- save("register_cell_line",name="Test line")$entity_id
  vessel <- save("register_vessel",name="Test flask",unit="flask")$entity_id
  add <- function(label,...) save("register_group",cell_line_id=line,vessel_id=vessel,
                                  label=label,quantity=4L,...)
  adherent <- add("A")$entity_id
  birth <- add("B",culture_mode="suspension",volume_per_vessel_ml=3.5)
  suspension <- birth$entity_id
  row <- function(id=suspension) list_cultures(db,list(group_id=id))$cultures[[1]]
  input <- list(performed_mode="day",performed_day=day,
                volume_per_vessel_ml=3.5,confluence_pct=36)
  form <- function(kind,id=suspension) form_operation(list(group=row(id),kind=kind),input,zone)

  # Hidden slider values and a prefill alone cannot create a reading.
  bad <- tryCatch(form("observe"),cultr_error=identity)
  stopifnot(bad$field=="live_cells_ml",row()$observation_volume_ml==3.5)
  for (kind in c("feed","treat")) {
    op <- form(kind)
    stopifnot(!has_reading(op),is.null(op$volume_per_vessel_ml),is.null(op$sampled_quantity))
  }
  input$viability_pct <- 0
  for (kind in c("observe","feed","treat")) {
    bad <- tryCatch(form(kind),cultr_error=identity)
    stopifnot(inherits(bad,"cultr_error"),bad$field=="live_cells_ml")
  }
  input$live_cells_ml <- 0
  large <- as.character(review_observation(list(live_cells_ml=50000000L,volume_per_vessel_ml=20L),4L))
  stopifnot(grepl(as.character(cell_count(4e9)),large,fixed=TRUE))
  op <- form("observe",adherent)
  stopifnot(op$confluence_pct==36,is.null(op$live_cells_ml),is.null(op$volume_per_vessel_ml),is.null(op$viability_pct))
  input$volume_per_vessel_ml <- 2.5
  f <- quick_session(db,list(row(adherent),row()))
  drafts <- list(c(input,list(id=adherent)),c(input,list(id=suspension,quick_feed=TRUE)))
  result <- save_quick_entries(db,f,drafts,zone,ctx)
  obs <- result[[2]]$observation_event_id
  stopifnot(isTRUE(read_history_record(db,obs)$viability_pct==0),
            is.null(read_history_record(db,result[[2]]$event_id)$viability_pct))
  stopifnot(row()$last_live_cells_ml==0,row()$last_total_live_cells==0,row()$observation_volume_ml==2.5,
            row()$volume_per_vessel_ml==3.5,row(adherent)$last_confluence_pct==36)
  notice <- as.character(saved_notice_ui(saved_entries(db,c(result[[2]]$event_id,obs)),zone))
  stopifnot(grepl("live cells/mL",notice),grepl("Feed",notice))
  # A single date on the bar would misrepresent a batch spanning two days.
  batch <- saved_entries(db,c(result[[1]]$event_id,obs))
  batch[[1]]$occurred_at <- as.character(as.Date(day)-1L)
  receipt <- as.character(saved_notice_ui(batch,zone))
  stopifnot(grepl("2 dates",receipt),grepl("Saved 2 groups",receipt),
            grepl(batch[[1]]$occurred_at,receipt),grepl(day,receipt))

  # The observed group's historical quantity still applies after a split.
  child <- save("split_group",group_id=suspension,occurred_at=day,
                outputs=list(list(label="C",quantity=1L)))$children[[1]]$group_id
  save("correct",group_id=suspension,event_id=obs,field="live_cells_ml",replacement_value=1000)
  save("correct",group_id=suspension,event_id=obs,field="viability_pct",replacement_pct=96.5)
  stopifnot(row(child)$last_total_live_cells==10000,row(child)$observation_volume_ml==2.5)
  for (grid in c(TRUE,FALSE)) {
    html <- as.character(culture_inventory(list(row(child)),NULL,zone,grid))
    stopifnot(grepl("From B",html),grepl("live cells/mL",html),!grepl("card-ring",html))
  }

  # Existing readings retain their own editor after a mode correction.
  save("correct",group_id=suspension,event_id=birth$event_id,field="culture_mode",replacement_text="adherent")
  target <- edit_target(db,obs,row())
  target$fields <- setdiff(target$fields,"passage")
  html <- as.character(record_edit_inputs(target,zone))
  stopifnot(grepl("edit_live_cells_ml",html),grepl("edit_viability_pct",html),!grepl("replacement_pct",html),
            row()$culture_mode=="adherent",row(child)$culture_mode=="suspension")
  f <- list(kind="correct",group=row(),target=target,event_id=obs,version=change_version(db))
  replacement <- list(performed_mode="day",performed_day=day,edit_live_cells_ml=1000,
    edit_volume_per_vessel_ml=NA_real_,edit_viability_pct=96.5)
  values <- record_edit_values(f,replacement,zone,integer(),character())
  stopifnot(length(values$fields)==1L,values$fields[[1]]$field=="volume_per_vessel_ml",
            isTRUE(values$fields[[1]]$clear_value))
  commit_edit(db,f,values,ctx,NULL)
  stopifnot(is.null(row(child)$observation_volume_ml),is.null(row(child)$last_total_live_cells))
  commit_void(db,preview_void(db,obs),editor="Reviewer",reason="Duplicate")
  stopifnot(is.null(row(child)$last_observed_at),row(child)$observation_volume_ml==3.5,
            !is.null(row()$last_feed_at))
}

test_suspension_entry()
cat("PASS: suspension forms, mixed saves, historical totals, inherited readings, corrections and Void.\n")
