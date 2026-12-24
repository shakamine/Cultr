source("src/load.R")

test_ongoing <- function() {
  Sys.setenv(CULTR_TZ="UTC")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  api <- function(name,...) dispatch_tool(db,name,object(...),list(channel="shiny",client="Ongoing test"))
  draft <- function(kind,...) api("preview_operation",operation=list(kind=kind,...))
  save <- function(...) api("commit_operation",draft_id=draft(...)$draft_id,request_id=new_id(db))
  reject <- function(expr,field) {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),identical(err$field,field))
  }
  at <- function(hour) sprintf("2026-03-02T%02d:00:00Z",hour)
  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  add <- function(label) save("register_group",label=label,quantity=4L,started_at=at(1),
                             vessel_id=vessel,cell_line_id=line)$entity_id
  split <- function(id,label,hour) save("split_group",group_id=id,occurred_at=at(hour),
    outputs=list(list(label=label,quantity=1L)))$children[[1]]$group_id
  row <- function(id) Filter(function(r) r$id==id,api("list_cultures")$cultures)[[1]]
  ids <- function(records) vapply(records,`[[`,"","id")
  active <- function(id) ids(row(id)$ongoing_treatments)
  edit <- function(group,event,field,...) save("correct",group_id=group,event_id=event,field=field,...)
  treat <- function(group,hour,...) save("treat",group_id=group,treatment="Example treatment",
                                        occurred_at=at(hour),...)$event_id
  end <- function(group,time,...) save("end_treatment",group_id=group,occurred_at=time,
                                      treatment_ids=list(...))$event_id
  void <- function(id) commit_void(db,preview_void(db,id))

  g <- add("Root")
  other <- add("Other")
  stopifnot(is.null(row(g)$last_feed_at),is.null(row(g)$last_feed_kind))
  save("feed",group_id=g,medium="Demo",occurred_at=at(2))
  empty <- save("feed",group_id=g,occurred_at=at(3))$event_id
  stopifnot(row(g)$medium=="Demo",row(g)$medium_at==at(2),row(g)$last_feed_at==at(3))
  # An existing feed may have no event details until its first wash correction.
  washed <- function() {
    records <- export_snapshot(db,g)$records
    records[[match(empty,ids(records))]]$washed
  }
  stopifnot(identical(washed(),FALSE))
  edit(g,empty,"washed",replacement_washed=TRUE)
  stopifnot(identical(washed(),TRUE))
  edit(g,empty,"washed",replacement_washed=FALSE)
  stopifnot(identical(washed(),FALSE))
  a <- treat(g,4,ongoing=TRUE)
  b <- treat(g,4,ongoing=TRUE)
  once <- treat(g,5)
  treat(g,6,ongoing=FALSE)
  stopifnot(identical(active(g),c(b,a)),row(g)$treatment_count==4L)
  reject(end(other,at(8),a),"treatment_ids")
  reject(end(g,at(8),once),"treatment_ids")
  reject(end(g,at(8),a,a),"treatment_ids")
  reject(end(g,at(3),a),"occurred_at")
  stopifnot(identical(active(g),c(b,a)))

  # Independent split branches see the same preceding starts. A stop affects
  # only that branch, even when two starts share a timestamp and label.
  child <- split(g,"Child",7)
  stopifnot(identical(active(child),c(b,a)),row(child)$last_feed_at==at(3))
  save("feed",group_id=g,occurred_at=at(8))
  edit(g,empty,"occurred_at",replacement_at=at(6))
  stopifnot(row(g)$last_feed_at==at(8),row(child)$last_feed_at==at(6))
  void(empty)
  stopifnot(row(child)$last_feed_at==at(2))
  first <- end(child,at(8),a)
  stopifnot(identical(active(child),b),identical(active(g),c(b,a)))
  reject(end(child,at(9),a),"treatment_ids")
  stop <- end(g,at(9),a,b)
  later <- split(g,"Later",10)
  stopifnot(!length(active(g)),!length(active(later)),identical(active(child),b))
  reject(preview_void(db,a),"record")
  reject(edit(g,a,"ongoing",replacement_ongoing=FALSE),"ongoing")
  reject(edit(child,first,"occurred_at",replacement_at=at(6)),"replacement_at")
  edit(g,a,"treatment",replacement_text="Revised")
  records <- api("get_culture_history",group_id=g)$events
  ended <- records[[match(stop,ids(records))]]
  stopifnot(ended$kind=="end_treatment",identical(ended$details$starts[[1]]$id,a),
            ended$details$changes$treatment=="Revised, Example treatment",
            edit_target(db,stop,group_snapshot(db,g))$kind=="end_treatment",
            !stop %in% ids(compare_data(db,g,"UTC")$events))
  reject(history_plan_context(db,g,stop,"UTC"),"history")
  item <- plan_insert(db,list(plan_id=new_plan(db,"Test"),kind="treat",group_id=g))
  matches <- ids(plan_matching_events(db,plan_item(db,item)))
  stopifnot(!stop %in% matches,a %in% matches)
  all <- export_snapshot(db,g)$records
  stopifnot(identical(all[[match(stop,ids(all))]]$treatment_ids,list(a,b)))
  fields <- export_defaults()
  fields$treatment <- FALSE
  hidden <- export_snapshot(db,g,fields=fields)$records
  stopifnot(!grepl("Revised|Example treatment|ongoing|treatment_ids",json(hidden)))
  void(stop)
  stopifnot(identical(active(later),c(b,a)),identical(active(child),b))
  reject(preview_void(db,a),"record")
  void(first)
  edit(g,a,"ongoing",replacement_ongoing=FALSE)
  stopifnot(identical(active(child),b))
  edit(g,a,"ongoing",replacement_ongoing=TRUE)
  stopifnot(identical(active(child),c(b,a)))
  void(a)
  stopifnot(identical(active(child),b))

  # A stop recorded before a complete Split affects both branches. Preview
  # must show the same ongoing entries as the inventory after the save.
  owner <- add("Before split")
  original <- treat(owner,2,ongoing=TRUE)
  stopped <- end(owner,at(3),original)
  branches <- save("split_group",group_id=owner,occurred_at=at(4),
                   outputs=list(list(label="Left",quantity=2L),list(label="Right",quantity=2L)))$children
  left <- branches[[1]]$group_id
  right <- branches[[2]]$group_id
  members <- c(owner,left,right)
  revisions <- function() vapply(members,function(id) group_snapshot(db,id)$revision,0L)
  affected <- function(preview) vapply(preview$impact,`[[`,"","group_id")
  prior <- revisions()
  removal <- preview_void(db,stopped)
  stopifnot(identical(affected(removal),members),identical(revisions(),prior),
            !length(active(left)),!length(active(right)))
  commit_void(db,removal)
  stopifnot(identical(revisions(),prior+1L),identical(active(left),original),identical(active(right),original))

  # One branch has since stopped the treatment. Renaming the start affects
  # its End treatment record and the other branch's ongoing entry.
  proposed <- function() draft("correct",group_id=owner,event_id=original,
                               field="treatment",replacement_text="Updated")
  stale <- proposed()
  ended_left <- end(left,at(5),original)
  conflict <- tryCatch(api("commit_operation",draft_id=stale$draft_id,request_id=new_id(db)),
                       cultr_error=identity)
  stopifnot(inherits(conflict,"cultr_error"),conflict$code=="CONFLICT")
  prior <- revisions()
  group <- group_snapshot(db,owner)
  form <- list(group=group,event_id=original,version=change_version(db),target=edit_target(db,original,group))
  values <- list(fields=list(list(field="treatment",replacement_text="Updated")))
  review <- review_edit(db,form,values)
  stopifnot(review$required,identical(review$impact,proposed()$changes$impact),
            setequal(affected(review),c(left,right)),identical(revisions(),prior),
            startsWith(review$impact[[match(left,affected(review))]]$metric,"End treatment"),
            row(right)$ongoing_treatments[[1]]$treatment=="Example treatment")
  commit_edit(db,form,values,list(channel="shiny",client="Ongoing test"))
  stopifnot(identical(revisions(),prior+1L),!length(active(left)),
            read_history_record(db,ended_left)$details$changes$treatment=="Updated",
            row(right)$ongoing_treatments[[1]]$treatment=="Updated")

  # End dates respect start dates. A same-day untimed end follows its start.
  start <- treat(other,4,ongoing=TRUE)
  finish <- end(other,at(6),start)
  too_early <- tryCatch(draft("end",group_id=other,quantity=1L,occurred_at=at(5)),cultr_error=identity)
  stopifnot(grepl("before End treatment",too_early$message,fixed=TRUE))
  reject(edit(other,start,"occurred_at",replacement_at=at(7)),"replacement_at")
  reject(edit(other,finish,"occurred_at",replacement_at=at(3)),"replacement_at")
  edit(other,finish,"occurred_at",replacement_at="2026-03-02")
  stopifnot(!length(active(other)))

  timed <- add("Mixed precision")
  prior <- save("feed",group_id=timed,occurred_at=at(3))
  start <- treat(timed,4,ongoing=TRUE)
  end(timed,at(6),start)
  edit(timed,start,"occurred_at",replacement_at="2026-03-02")
  reject(edit(timed,prior$event_id,"occurred_at",replacement_at=at(7)),"replacement_at")
  stopifnot(row(timed)$last_feed_at==at(3))

  # Passage sets the destination's feed baseline without adding a Feed
  # and keeps the active start through the next Split.
  result <- save("passage",group_id=g,occurred_at=at(12),harvested=1L,
    outputs=list(list(label="Next",quantity=2L,vessel_id=vessel,mode="ratio",dose=2)))
  next_group <- result$children[[1]]$group_id
  subset <- split(next_group,"Subset",13)
  source_of_feed <- function(id) api("list_cultures",group_id=id,
    fields=list("last_feed_kind"))$cultures[[1]]$last_feed_kind
  stopifnot(identical(active(next_group),b),identical(active(subset),b),row(next_group)$last_feed_at==at(12),
            row(subset)$last_feed_at==at(12),row(g)$last_feed_at==at(8),
            identical(source_of_feed(next_group),"passage"),identical(source_of_feed(subset),"passage"),
            !nrow(query(db,"SELECT 1 FROM events WHERE kind='feed' AND group_id=?",next_group)),
            !nrow(query(db,"PRAGMA foreign_key_check")))
  # An explicit feed on the day of passage replaces the baseline only for
  # the fed group. Voiding that feed restores the original source.
  later <- save("feed",group_id=next_group,occurred_at="2026-03-02")
  stopifnot(identical(source_of_feed(next_group),"feed"),identical(source_of_feed(subset),"passage"))
  void(later$event_id)
  stopifnot(identical(source_of_feed(next_group),"passage"))
  cat("PASS: ongoing and one-off treatment records, split boundaries, corrections, voids and last feed.\n")
}
test_ongoing()
