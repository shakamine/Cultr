source("src/load.R")

test_passage_treatment <- function() {
  Sys.setenv(CULTR_TZ="UTC")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Passage treatment test")
  api <- function(name,...) dispatch_tool(db,name,object(...),ctx)
  draft <- function(kind,...) api("preview_operation",operation=list(kind=kind,...))
  save <- function(...) api("commit_operation",draft_id=draft(...)$draft_id,request_id=new_id(db))
  reject <- function(expr,message) {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),grepl(message,err$message,ignore.case=TRUE))
  }
  at <- function(hour) sprintf("2026-03-02T%02d:00:00Z",hour)
  row <- function(id) Filter(function(r) r$id==id,api("list_cultures")$cultures)[[1]]
  active <- function(id) vapply(row(id)$ongoing_treatments,`[[`,"","id")
  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  parent <- save("register_group",label="Source",vessel_id=vessel,cell_line_id=line,
                 quantity=2L,started_at=at(1),treatment="Parent condition")$entity_id
  destination <- function(label,...) list(label=label,vessel_id=vessel,quantity=2L,mode="ratio",dose=10,...)
  passage <- function(...) save("passage",group_id=parent,harvested=1L,occurred_at=at(2),outputs=list(...))
  reject(passage(destination("Missing",ongoing=TRUE)),"treatment")

  # Identical names and timestamps still produce distinct starts. A plain
  # initial condition stays separate from both active and dated Treat entries.
  result <- passage(destination("A",treatment="Example",ongoing=TRUE),
                    destination("B",treatment="Example",ongoing=TRUE),
                    destination("C",treatment="Example"),destination("D"))
  groups <- vapply(result$children,`[[`,"","group_id")
  a <- groups[1]
  b <- groups[2]
  stopifnot(identical(active(a),a),identical(active(b),b),
            row(a)$ongoing_treatments[[1]]$occurred_at==at(2),!length(row(a)$recent_treatments),
            identical(row(groups[3])$initial_treatment,"Example"),!length(active(groups[3])),
            !length(row(groups[3])$recent_treatments),is.null(row(groups[4])$initial_treatment),
            !length(active(groups[4])),!length(active(parent)))

  # Regroup shares the start. Ending on one branch leaves the other active.
  child <- save("split_group",group_id=a,occurred_at=at(3),
                outputs=list(list(label="Subset",quantity=1L)))$children[[1]]$group_id
  end <- function(...) save("end_treatment",group_id=child,occurred_at=at(5),treatment_ids=list(...))$event_id
  stopifnot(identical(active(child),a))
  err <- tryCatch(end(b),cultr_error=identity)
  stopifnot(inherits(err,"cultr_error"),err$field=="treatment_ids")
  dated <- save("treat",group_id=child,occurred_at=at(4),treatment="Example",ongoing=TRUE)$event_id
  ended <- end(a,dated)
  stopifnot(!length(active(child)),identical(active(a),a),identical(active(b),b))

  edit <- function(...) save("correct",group_id=parent,event_id=result$event_id,field="destinations",
                             destination_changes=list(list(group_id=a,...)))
  reject(edit(ongoing=FALSE),"End treatment")
  reject(edit(clear_treatment=TRUE),"End treatment")
  correction <- edit(treatment="Revised")
  starts <- read_history_record(db,ended)$details$starts
  stopifnot(identical(vapply(starts,`[[`,"","id"),c(a,dated)),
            identical(vapply(starts,`[[`,"","treatment"),c("Revised","Example")),
            row(a)$ongoing_treatments[[1]]$treatment=="Revised",
            row(b)$ongoing_treatments[[1]]$treatment=="Example",!length(active(child)))

  # Export the corrected beginning and the linked end, including only the
  # selected branch. Treatment-only edits disappear with treatment details.
  exported <- function(include) {
    fields <- export_defaults()
    fields$corrections <- TRUE
    fields$treatment <- include
    rows <- export_snapshot(db,c(parent,child),fields=fields)$records
    stats::setNames(rows,vapply(rows,`[[`,"","id"))
  }
  full <- exported(TRUE)
  outputs <- full[[result$event_id]]$destinations
  changed <- full[[correction$event_id]]
  stopifnot(length(outputs)==1L,outputs[[1]]$group_id==a,isTRUE(outputs[[1]]$ongoing),
            identical(outputs[[1]]$treatment,"Revised"),identical(changed$previous[[1]]$treatment,"Example"),
            isTRUE(changed$replacement[[1]]$ongoing),identical(changed$replacement[[1]]$treatment,"Revised"),
            identical(full[[ended]]$treatment,"Revised, Example"),identical(full[[ended]]$treatment_ids,list(a,dated)))
  hidden <- exported(FALSE)
  stopifnot(is.null(hidden[[correction$event_id]]),ended %in% names(hidden),
            !grepl('"treatment"|Example|Revised|ongoing|treatment_ids|Parent condition',json(hidden)))

  commit_void(db,preview_void(db,ended))
  stopifnot(identical(active(child),c(dated,a)))
  edit(ongoing=FALSE)
  stopifnot(!length(active(a)),identical(active(child),dated),identical(row(child)$initial_treatment,"Revised"))
  edit(ongoing=TRUE)
  stopifnot(identical(active(a),a),identical(active(child),c(dated,a)))
  edit(clear_treatment=TRUE)
  stopifnot(!length(active(a)),is.null(row(child)$initial_treatment),identical(active(child),dated))

  # A subsequent Passage starts a new episode. Suggestions are opt-in.
  next_group <- save("passage",group_id=b,harvested=1L,occurred_at=at(6),
                     outputs=list(destination("Next")))$children[[1]]$group_id
  stopifnot(is.null(row(next_group)$initial_treatment),!length(active(next_group)),identical(active(b),b),
            !nrow(query(db,"PRAGMA foreign_key_check")))

  # Removing a preceding destination must not move the start to a different group.
  day <- "2026-03-03"
  transfer <- save("passage",group_id=next_group,harvested=1L,occurred_at=day,
    outputs=list(destination("First"),destination("Second",treatment="Other",ongoing=TRUE)))
  second <- transfer$children[[2]]$group_id
  save("correct",group_id=next_group,event_id=transfer$event_id,field="destinations",
       destination_changes=list(list(group_id=transfer$children[[1]]$group_id,remove=TRUE)))
  stopifnot(identical(active(second),second),identical(row(second)$ongoing_treatments[[1]]$occurred_at,day))
  stop_on <- function(date) save("end_treatment",group_id=second,occurred_at=date,treatment_ids=list(second))
  reject(stop_on(at(7)),"before")
  stop_on(day)
  stopifnot(!length(active(second)),!nrow(query(db,"PRAGMA foreign_key_check")))
  cat("PASS: opt-in initial treatment, independent destinations, branch ends, edits and Void.\n")
}

test_passage_treatment()
