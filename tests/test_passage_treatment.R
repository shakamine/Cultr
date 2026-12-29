source("src/load.R")
source("src/ui.R")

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
  # Pool suggestions show the original condition, not the latest Treat.
  save("observe",group_id=b,occurred_at=at(4),confluence_pct=31)
  pool <- passage_pool_candidates(db,parent)
  others <- Filter(function(g) g$id!=parent,api("list_cultures")$cultures)
  stopifnot(identical(pool,lapply(others,function(g)
    g[c("id","label","quantity","quantity_unit","initial_treatment")])))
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

  # A subsequent Passage continues the active entry with its original age
  # without creating a new initial condition or a dated Treat.
  next_group <- save("passage",group_id=b,harvested=1L,occurred_at=at(6),
                     outputs=list(destination("Next")))$children[[1]]$group_id
  stopifnot(is.null(row(next_group)$initial_treatment),identical(active(next_group),b),identical(active(b),b),
            row(next_group)$ongoing_treatments[[1]]$occurred_at==at(2),row(next_group)$treatment_count==0L,
            !nrow(query(db,"PRAGMA foreign_key_check")))

  # Removing a preceding destination must not move the start to a different group.
  day <- "2026-03-03"
  transfer <- save("passage",group_id=next_group,harvested=1L,occurred_at=day,
    outputs=list(destination("First"),destination("Second",treatment="Other",ongoing=TRUE)))
  second <- transfer$children[[2]]$group_id
  save("correct",group_id=next_group,event_id=transfer$event_id,field="destinations",
       destination_changes=list(list(group_id=transfer$children[[1]]$group_id,remove=TRUE)))
  stopifnot(identical(active(second),c(second,b)),identical(row(second)$ongoing_treatments[[1]]$occurred_at,day))
  stop_on <- function(date) save("end_treatment",group_id=second,occurred_at=date,treatment_ids=list(second))
  reject(stop_on(at(7)),"before")
  stop_on(day)
  stopifnot(identical(active(second),b),!nrow(query(db,"PRAGMA foreign_key_check")))

  # Two distinct starts can have the same name and time. A manually repeated
  # initial condition keeps both original IDs without adding a third.
  source <- save("register_group",label="Original",vessel_id=vessel,cell_line_id=line,
                 quantity=4L,passage=1L,started_at=at(1))$entity_id
  start <- function(label) save("treat",group_id=source,occurred_at=at(2),treatment=label,ongoing=TRUE)$event_id
  stop_at <- function(id,...) save("end_treatment",group_id=id,occurred_at=at(3),treatment_ids=list(...))$event_id
  x <- start("Shared")
  y <- start("Shared")
  z <- start("Stopped")
  prior_stop <- stop_at(source,z)
  save("treat",group_id=source,occurred_at=at(3),treatment="Once")
  legacy <- save("passage",group_id=source,harvested=1L,occurred_at=at(3),
    outputs=list(destination("Original format",treatment="Manual",ongoing=TRUE)))
  # Simulate a saved Passage from before automatic carryover.
  old <- read_detail(db,legacy$event_id)
  old$changes$inherit_treatments <- NULL
  write_detail(db,legacy$event_id,old)
  original <- legacy$children[[1]]$group_id
  stopifnot(identical(active(original),original))
  preview <- draft("passage",group_id=source,harvested=1L,occurred_at=at(3),
    outputs=list(destination("Left",treatment="Shared",ongoing=TRUE),
                 destination("Right",treatment="Additional",ongoing=TRUE)),
    freeze=list(label="Lot",vials=1L))
  shown <- as.character(review_branch(preview$operation,preview$changes,row(source),"UTC"))
  stopifnot(grepl("Continued Shared · Started 2026-03-02 02:00",shown,fixed=TRUE),
            !grepl("Shared (Keep active)",shown,fixed=TRUE),!grepl("Stopped|Once",shown))
  labels <- treatment_display(preview$changes$inherited_treatments,"UTC",db)
  history <- as.character(branch_history("passage",preview$changes,"UTC"))
  for (t in labels) {
    short <- substr(t$id,1,8)
    stopifnot(grepl(short,shown,fixed=TRUE),grepl(short,history,fixed=TRUE),
              grepl(paste("Original",short,sep=" · "),t$started,fixed=TRUE))
  }
  moved <- api("commit_operation",draft_id=preview$draft_id,request_id=new_id(db))
  left <- moved$children[[1]]$group_id
  right <- moved$children[[2]]$group_id
  thaw <- save("thaw",stock_id=moved$stock_id,occurred_at=at(3),vials=1L,
               label="Thawed",quantity=1L,vessel_id=vessel)$entity_id
  stopifnot(identical(active(left),c(y,x)),identical(active(right),c(right,y,x)),
            identical(active(source),c(y,x)),row(left)$initial_treatment=="Shared",
            row(left)$treatment_count==0L,!length(active(thaw)))
  # Two starts with the same name stay distinct. Repeating their name on
  # the destination does not introduce a third entry in the comparison.
  treatments <- function() {
    groups <- compare_data(db,source,"UTC")$groups
    stats::setNames(lapply(groups,`[[`,"treatment"),vapply(groups,`[[`,"","id"))
  }
  compared <- treatments()
  stopifnot(identical(compared[[left]],"Shared · Shared"),
            identical(compared[[right]],"Shared · Shared · Additional"),
            identical(compared[[next_group]],"Example"),
            identical(compared[[original]],"Manual"),is.null(compared[[thaw]]))

  # A same-minute stop on the remaining source stays there. A later edit to
  # add a missed destination must use the original transfer boundary.
  stop_at(source,y)
  extra <- save("correct",group_id=source,event_id=moved$event_id,field="destinations",
    destination_changes=list(destination("Missed",treatment="Shared",ongoing=TRUE)))$added[[1]]$group_id
  stopifnot(identical(active(extra),c(y,x)),identical(active(source),x))
  finished <- stop_at(left,x)
  pooled <- save("passage",group_id=left,harvested=1L,occurred_at=at(3),
    additional_pooled_sources=list(list(group_id=right,harvested=1L)),
    outputs=list(destination("Pooled")))$children[[1]]$group_id
  # Both contribute y, only Right contributes x and the new initial start.
  stopifnot(identical(active(pooled),c(right,y,x)),identical(active(left),y))
  reject(preview_void(db,x),"End treatment")
  save("correct",group_id=source,event_id=x,field="treatment",replacement_text="Revised start")
  changes <- read_history_record(db,moved$event_id)$details$changes
  inherited <- changes$inherited_treatments
  shown <- as.character(branch_history("passage",changes,"UTC"))
  stopifnot(identical(vapply(inherited,`[[`,"","id"),c(y,x)),inherited[[2]]$treatment=="Revised start",
            grepl("Continued Revised start · Started 2026-03-02 02:00",shown,fixed=TRUE),
            inherited[[2]]$occurred_at==at(2),read_history_record(db,finished)$details$changes$treatment=="Revised start",
            row(pooled)$ongoing_treatments[[3]]$treatment=="Revised start")
  revise <- function(...) draft("correct",group_id=source,event_id=moved$event_id,field="destinations",
    destination_changes=list(list(group_id=right,...)))
  renamed <- revise(treatment="Revised initial")
  stopifnot(pooled %in% vapply(renamed$changes$impact,`[[`,"","group_id"))
  api("commit_operation",draft_id=renamed$draft_id,request_id=new_id(db))
  stopifnot(row(pooled)$ongoing_treatments[[1]]$treatment=="Revised initial")
  stop_at(pooled,right)
  reject(revise(ongoing=FALSE),"End treatment")
  stopifnot(identical(active(pooled),c(y,x)),identical(active(right),c(right,y,x)))

  # Compare uses conditions at entry, including corrected starts, even after
  # a same-minute stop on the source or destination. Pool shared starts once.
  subset <- save("split_group",group_id=pooled,occurred_at=at(4),
                 outputs=list(list(label="Subset of pool",quantity=1L)))$children[[1]]$group_id
  compared <- treatments()
  stopifnot(identical(compared[[left]],"Revised start · Shared"),
            identical(compared[[pooled]],"Revised start · Shared · Revised initial"),
            identical(compared[[subset]],compared[[pooled]]))

  # A current-episode export can refer to a start outside its record list.
  # Include only its ID, name and time, and honor Treatment details in MCP.
  snapshot <- export_snapshot(db,left)
  passage_row <- function(snapshot) Filter(function(e) e$kind=="passage",snapshot$records)[[1]]
  stopifnot(identical(passage_row(snapshot)$inherited_treatments,inherited),
            identical(passage_row(api("get_review_snapshot",group_ids=list(left)))$inherited_treatments,inherited),
            grepl("Revised start",export_markdown(snapshot),fixed=TRUE))
  hidden <- api("get_review_snapshot",group_ids=list(left),fields=list(treatment=FALSE))
  stopifnot(!grepl("inherited_treatments|treatment_ids|Revised start|Shared",json(hidden$records)))
  carried <- passage_row(export_snapshot(db,subset))$inherited_treatments
  stopifnot(identical(vapply(carried,`[[`,"","id"),c(right,y,x)),
            identical(carried[[1]]$treatment,"Revised initial"))

  # Withdrawing an earlier end restores the start across new transfers.
  restored <- preview_void(db,prior_stop)
  stopifnot(setequal(vapply(restored$impact,`[[`,"","group_id"),c(source,left,right,extra,pooled,subset)))
  commit_void(db,restored)
  stopifnot(identical(active(pooled),c(z,y,x)),identical(active(original),original),!length(active(thaw)))
  commit_void(db,preview_void(db,z))
  stopifnot(identical(active(pooled),c(y,x)),!nrow(query(db,"PRAGMA foreign_key_check")))
  # End only one original start at transfer. The other destination and the
  # remaining source keep it, and restarting the same name has a new date.
  source <- save("register_group",label="Branch source",vessel_id=vessel,cell_line_id=line,
                 quantity=2L,passage=1L,started_at=at(1))$entity_id
  x <- start("First")
  y <- start("Second")
  transfer <- function(...) draft("passage",group_id=source,harvested=1L,occurred_at=at(3),
    outputs=list(destination("Restart",treatment="First",ongoing=TRUE,end_treatment_ids=list(...)),
                 destination("Keep")),freeze=list(label="Spare",vials=1L))
  reject(transfer(x,x),"only once")
  reject(transfer(right),"source")
  preview <- transfer(x)
  shown <- as.character(review_branch(preview$operation,preview$changes,row(source),"UTC"))
  stopifnot(grepl("Ended First",shown),grepl("Continued First",shown))
  moved <- api("commit_operation",draft_id=preview$draft_id,request_id=new_id(db))
  left <- moved$children[[1]]$group_id
  right <- moved$children[[2]]$group_id
  stopifnot(identical(active(left),c(left,y)),identical(active(right),c(y,x)),
            identical(active(source),c(y,x)),row(left)$ongoing_treatments[[1]]$occurred_at==at(3),
            identical(treatments()[[left]],"Second · First"),
            grepl("end_treatment_ids",json(passage_row(export_snapshot(db,left)))))
  hidden <- api("get_review_snapshot",group_ids=list(left),fields=list(treatment=FALSE))
  stopifnot(!grepl("end_treatment_ids|First|Second",json(hidden$records)))
  reject(preview_void(db,x),"Undo End treatment")
  right_end <- stop_at(right,x)
  reject(revise(end_treatment_ids=list(x)),"already ends")
  fix <- function(ids) save("correct",group_id=source,event_id=moved$event_id,field="destinations",
    destination_changes=list(list(group_id=left,end_treatment_ids=ids)))
  fix(list(x,y))
  stopifnot(identical(active(left),left),identical(active(right),y))
  fix(list())
  stopifnot(identical(active(left),c(left,y,x)),!nrow(query(db,"PRAGMA foreign_key_check")))
  # A shared treatment has a second path into a pool. A correction can stop
  # that start on one input but must not orphan the pool's recorded end.
  pool <- save("passage",group_id=left,harvested=1L,occurred_at=at(4),
    additional_pooled_sources=list(list(group_id=right,harvested=1L)),
    outputs=list(destination("After pool",end_treatment_ids=list(y))))
  pooled <- pool$children[[1]]$group_id
  stopifnot(identical(active(pooled),c(left,x)))
  fix(list(y))
  reject(revise(end_treatment_ids=list(y)),"already ends")
  stopifnot(identical(active(pooled),c(left,x)),identical(active(right),y))
  # Correcting both siblings must report the shared downstream pool once.
  commit_void(db,preview_void(db,right_end))
  both <- draft("correct",group_id=source,event_id=moved$event_id,field="destinations",
    destination_changes=list(list(group_id=left,end_treatment_ids=list(x,y)),
                             list(group_id=right,end_treatment_ids=list(x))))
  affected <- vapply(both$changes$impact,`[[`,"","group_id")
  stopifnot(length(affected)==3L,setequal(affected,c(left,right,pooled)))
  api("commit_operation",draft_id=both$draft_id,request_id=new_id(db))
  stopifnot(identical(active(pooled),left),identical(active(right),y))
  cat("PASS: initial and inherited treatments, pooling, independent ends, edits and Void.\n")
}

test_passage_treatment()
