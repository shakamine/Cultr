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
  first <- list(id=a,quick_feed=TRUE,confluence_pct=0,washed=TRUE,
                feed_link=scheduled[[2]],performed_day=day,performed_mode="day",sampled_quantity=2L)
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
  baseline <- count()
  version <- change_version(db)
  # The last panel fails after the first panel saved both its links.
  err <- reject(batch(first,c(second,list(sampled_quantity=4L))))
  stopifnot(err$group_id==b,err$field=="sampled_quantity",identical(count(),baseline),
            all(statuses()=="pending"),change_version(db)==version)
  reject(batch(first,first))
  reject(batch(first,list(id=b,performed_day=day,performed_mode="day",note="Only notes")))
  reject(batch(first,list(id=b,quick_feed=TRUE,performed_day=day,performed_mode="day",feed_link=scheduled[[2]])))
  stopifnot(identical(count(),baseline),all(statuses()=="pending"))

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
}

test_quick_entry()
cat("PASS: atomic quick entries, plan links, exact readings, blank groups and rollback.\n")
