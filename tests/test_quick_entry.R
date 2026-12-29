source("src/load.R")
source("src/ui.R")

test_quick_entry <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  zone <- "America/New_York"
  ctx <- list(channel="shiny",client="Quick entry test")
  save <- function(kind,...) {
    draft <- preview_operation(db,list(kind=kind,...))
    commit_operation(db,draft$draft_id,new_id(db),ctx)$entity_id
  }
  line <- save("register_cell_line",name="Demo")
  vessel <- save("register_vessel",name="Example",unit="dish")
  group <- function(label) save("register_group",label=label,cell_line_id=line,vessel_id=vessel,quantity=3L)
  a <- group("A")
  b <- group("B")
  c1 <- group("C")
  rows <- function() list_cultures(db,list())$cultures
  day <- "2026-12-14"
  scheduled <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="observe",group_id=a,day=day),list(kind="feed",group_id=a,day=day),
    list(kind="observe",group_id=b,day=day))),zone)$ids
  fixed <- lapply(scheduled[c(1,3)],function(id) plan_item(db,id))
  # The same task can appear in two roles. Only distinct IDs need suffixes.
  original <- fixed[[1]]
  same_label <- original
  same_label$id <- new_id(db)
  label <- plan_link_label(original)
  stopifnot(identical(unname(plan_link_labels(list(original,original))),label))
  labels <- plan_link_labels(list(original,same_label,original))
  stopifnot(length(labels)==2L,
            identical(unname(labels),paste(label,substr(names(labels),1,8),sep=" · ")))
  f <- quick_session(db,rows(),fixed)
  stopifnot(!decode(quick_data(f,zone))$explicit,
            decode(quick_data(quick_session(db,rows(),links=structure(list(),explicit=TRUE)),zone))$explicit)
  first <- list(id=a,quick_feed=TRUE,confluence_pct=0,washed=TRUE,
                feed_link=scheduled[[2]],performed_day=day,performed_mode="day")
  second <- list(id=b,confluence_pct=46.7,performed_day=day,performed_mode="pick",performed_clock="11:23")
  count <- function() sapply(c("events","observations","operation_drafts","operation_results","plan_history"),
    function(table) DBI::dbGetQuery(db,paste("SELECT COUNT(*) n FROM",table))$n)
  statuses <- function() vapply(scheduled,function(id) plan_item(db,id)$status,"")
  batch <- function(...) save_quick_entries(db,f,list(...),zone,ctx)
  reject <- function(expr) {
    e <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(e,"cultr_error"))
    e
  }
  # A failed batch rolls back draft cleanup too. Committed receipts must survive.
  expired <- preview_operation(db,list(kind="note",group_id=b,occurred_at=day,note="Unused"))
  execute(db,"UPDATE operation_drafts SET expires_at='2000-01-01T00:00:00Z'")
  baseline <- count()
  version <- change_version(db)
  review <- save_quick_entries(db,f,list(first,second),zone,ctx,preview=TRUE)
  stopifnot(length(review)==2L,identical(count(),baseline),all(statuses()=="pending"),
            change_version(db)==version)
  # The last panel fails after the first panel saved both its links.
  err <- reject(batch(first,modifyList(second,list(confluence_pct=101))))
  stopifnot(err$group_id==b,err$field=="confluence_pct",identical(count(),baseline),
            all(statuses()=="pending"),change_version(db)==version)
  reject(batch(first,first))
  reject(batch(first,list(id=b,performed_day=day,performed_mode="day",note="Only notes")))
  reject(batch(first,list(id=b,quick_feed=TRUE,performed_day=day,performed_mode="day",feed_link=scheduled[[2]])))
  stopifnot(identical(count(),baseline),all(statuses()=="pending"))

  # Only an explicit standalone note can bypass the planned reading.
  note <- list(id=b,keep_note=TRUE,note="Review later",performed_by="Operator",
               performed_mode="day",performed_day=day,observe_link=scheduled[[3]])
  for (extra in list(list(note=" "),list(quick_feed=TRUE),list(confluence_pct=0),
                     list(live_cells_ml=0),list(viability_pct=0),list(volume_per_vessel_ml=2)))
    reject(batch(first,modifyList(note,extra)))
  reject(batch(note,modifyList(first,list(confluence_pct=101))))
  stopifnot(identical(count(),baseline),all(statuses()=="pending"))
  # The user may uncheck Feed after selecting a link. Neither link applies.
  former_feed <- list(id=a,keep_note=TRUE,note="Follow up",feed_link=scheduled[[2]],
                      performed_day=day,performed_mode="pick",performed_clock="09:15")
  notes <- batch(note,former_feed)
  stopifnot(!nrow(query(db,"SELECT 1 FROM operation_drafts WHERE id=?",expired$draft_id)),
            count()[["operation_drafts"]]==baseline[["operation_drafts"]]-1L+length(notes))
  note_row <- query(db,"SELECT kind,note,performed_by,occurred_at FROM events WHERE id=?",notes[[1]]$event_id)
  stopifnot(note_row$kind=="note",note_row$note==note$note,note_row$performed_by=="Operator",
            note_row$occurred_at==day,all(statuses()=="pending"),
            query(db,"SELECT occurred_at FROM events WHERE id=?",notes[[2]]$event_id)$occurred_at=="2026-12-14T14:15:00Z",
            count()[["observations"]]==baseline[["observations"]])
  f <- quick_session(db,rows(),fixed)
  baseline <- count()
  result <- batch(first,second)
  stopifnot(length(result)==2L,all(statuses()=="completed"),
    plan_item(db,scheduled[[1]])$event_id==result[[1]]$observation_event_id,
    plan_item(db,scheduled[[2]])$event_id==result[[1]]$event_id,
    plan_item(db,scheduled[[3]])$event_id==result[[2]]$event_id,
    count()[["events"]]==baseline[["events"]]+3L)
  info <- function(id) list_cultures(db,list(group_id=id))$cultures[[1]]
  stopifnot(info(a)$last_confluence_pct==0,info(b)$last_confluence_pct==46.7,
    info(b)$last_observed_at=="2026-12-14T16:23:00Z",info(c1)$revision==1L)
  reject(batch(first,second))

  # Altering a schedule must not complete a different item at save time.
  another <- plan_write(db,list(op="save",mode="new",rows=list(list(kind="observe",group_id=b,day=day))),zone)$ids[[1]]
  f <- quick_session(db,rows())
  execute(db,"UPDATE plan_items SET revision=revision+1 WHERE id=?",another)
  baseline <- count()
  reject(batch(list(id=c1,quick_feed=TRUE,performed_day=day,performed_mode="day"),
               c(second,list(observe_link=another))))
  stopifnot(identical(count(),baseline),is.null(info(c1)$last_feed_at),
    plan_item(db,another)$status=="pending",!nrow(query(db,"PRAGMA foreign_key_check")))

  # Decide later leaves the source active after a partial split. Only the
  # item confirmed with Keep on source should supply a badge or link.
  pending <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="observe",group_id=c1,day=day),
    list(kind="feed",group_id=c1,day=day),
    list(kind="observe",group_id=c1,day=day))),zone)$ids
  save("split_group",group_id=c1,occurred_at=day,outputs=list(list(label="D",quantity=1L)))
  held_obs <- plan_item(db,pending[[1]])
  held_feed <- plan_item(db,pending[[2]])
  kept <- plan_item(db,pending[[3]])
  stopifnot(held_obs$needs_review==1L,held_feed$needs_review==1L)
  plan_write(db,list(op="keep",id=kept$id,revision=kept$revision),zone)
  f <- quick_session(db,list(info(c1),info(a)))
  choices <- decode(quick_data(f,zone))$items
  stopifnot(length(choices)==1L,choices[[1]]$id==kept$id,is.null(choices[[1]]$count))
  reading <- list(id=c1,performed_day=day,performed_mode="day",confluence_pct=40)
  feed <- list(id=c1,performed_day=day,performed_mode="day",quick_feed=TRUE,feed_link=held_feed$id)
  baseline <- count()
  reject(batch(c(reading,list(observe_link=held_obs$id))))
  reject(batch(feed))
  stopifnot(identical(count(),baseline))

  # Record now admits exactly the requested held item, with its original revision.
  direct <- function(i) quick_session(db,list(plan_record_group(db,i)),list(i))
  f <- direct(held_feed)
  stopifnot(setequal(names(f$items),c(held_feed$id,kept$id)))
  choices <- decode(quick_data(f,zone))$items
  stopifnot(all(vapply(choices,function(i) identical(i$review,i$id==held_feed$id),TRUE)))
  save_quick_entries(db,f,list(feed),zone,ctx,preview=TRUE)
  plan_change(db,held_feed$id,held_feed$revision,list(notes="Revised"),"Edited")
  reject(save_quick_entries(db,f,list(feed),zone,ctx,preview=TRUE))
  reject(batch(feed))
  stopifnot(count()[["events"]]==baseline[["events"]])
  f <- direct(held_obs)
  stopifnot(setequal(names(f$items),c(held_obs$id,kept$id)),is.null(f$items[[held_obs$id]]$amounts))
  recorded <- batch(reading)[[1]]
  held_feed <- plan_item(db,held_feed$id)
  stopifnot(identical(plan_item(db,held_obs$id)$event_id,recorded$event_id),held_feed$needs_review==1L)
  f <- direct(held_feed)
  recorded <- batch(feed)[[1]]
  stopifnot(identical(plan_item(db,held_feed$id)$event_id,recorded$event_id),plan_item(db,kept$id)$status=="pending")

  # All Record now forms for existing groups receive the same inventory row.
  record_group <- function(kind,id=c1) plan_record_group(db,list(status="pending",kind=kind,group_id=id))
  row <- info(c1)
  for (kind in setdiff(names(plan_kinds),c("task","register_group","thaw")))
    stopifnot(identical(record_group(kind),row))
  for (kind in c("register_group","thaw")) {
    stopifnot(is.null(record_group(kind,NULL)))
    reject(record_group(kind))
  }
  save("end",group_id=c1,quantity=1L,occurred_at=day)
  stopifnot(grepl("only one vessel",reject(record_group("split_group"))$message))
  save("end",group_id=c1,quantity=1L,occurred_at=day)
  stopifnot(grepl("active",reject(record_group("passage"))$message))
}

test_quick_entry()
cat("PASS: atomic quick entries, plan links, review holds, scheduled groups and rollback.\n")
