source("src/load.R")
source("src/ui.R")

test_treatments <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  api <- function(name,...) dispatch_tool(db,name,object(...),list(channel="shiny",client="Treatment test"))
  draft <- function(kind,...) api("preview_operation",operation=list(kind=kind,...))
  commit <- function(d,key=new_id(db)) api("commit_operation",draft_id=d$draft_id,request_id=key)
  save <- function(...) commit(draft(...))
  at <- function(h) sprintf("2026-01-03T%02d:00:00Z",h)
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  group <- function(label,...) save("register_group",cell_line_id=line,vessel_id=vessel,
    label=label,quantity=3L,started_at=at(1),...)$entity_id
  row <- function(id) Filter(function(x) x$id==id,api("list_cultures")$cultures)[[1]]
  events <- function(id) Filter(function(e) e$kind=="treat",api("get_culture_history",group_id=id)$events)
  headlines <- function(id) vapply(events(id),history_headline,"",group=row(id),zone="UTC")
  recent <- function(id) vapply(row(id)$recent_treatments,`[[`,"","treatment")
  treat <- function(id,h,label) draft("treat",group_id=id,occurred_at=at(h),treatment=label)

  id <- group("Root",treatment="Initial note")
  first <- treat(id,3,"Alpha")
  stopifnot(!"previous_treatment" %in% names(first$changes),!length(events(id)))
  original <- commit(first,"first-treatment")
  stopifnot(commit(first,"first-treatment")$event_id==original$event_id)
  repeat_entry <- commit(treat(id,3,"Alpha"))
  stopifnot(row(id)$treatment_count==2L,identical(recent(id),c("Alpha","Alpha")),
            identical(row(id)$recent_treatments[[1]]$event_id,repeat_entry$event_id))
  commit(treat(id,2,"Earlier"))
  stopifnot(identical(headlines(id),c("Earlier","Alpha","Alpha")),
            identical(row(id)$initial_treatment,"Initial note"),
            identical(require_group(db,id)$treatment,"Initial note"),
            grepl("1 earlier treatment in History",as.character(culture_grid(list(row(id)),id,"UTC")),fixed=TRUE))
  split <- save("split_group",group_id=id,occurred_at=at(5),outputs=list(list(label="Child",quantity=1L)))
  child <- split$children[[1]]$group_id
  commit(treat(id,5,"Parent only"))
  edit <- function(field,...) save("correct",group_id=id,event_id=original$event_id,field=field,...)
  edit("treatment",replacement_text="Revised")
  edit("occurred_at",replacement_at=at(4))
  stopifnot(identical(recent(child),c("Revised","Alpha")),
            identical(headlines(child),c("Earlier","Alpha","Revised")),
            row(child)$treatment_at==at(4),row(child)$treatment_count==3L,
            identical(recent(id),c("Parent only","Revised")),
            inherits(tryCatch(edit("occurred_at",replacement_at=at(6)),cultr_error=identity),"cultr_error"),
            query(db,"SELECT count(*) n FROM event_corrections WHERE target_event_id=?",original$event_id)$n==2L)

  # Each matching plan item may claim only the specific event being saved.
  plan <- new_plan(db,"Entries")
  add <- function() plan_insert(db,list(plan_id=plan,kind="treat",group_id=child))
  selected <- add()
  other <- add()
  d <- treat(child,6,"Alpha")
  links <- plan_link_inputs(plan_link_preview(db,d,selected),list(plan_link=selected))
  result <- dispatch_tool(db,"commit_operation",object(draft_id=d$draft_id,request_id=new_id(db)),
    list(channel="shiny",client="Treatment test",plan_links=links))
  stopifnot(plan_item(db,selected)$event_id==result$event_id,plan_item(db,other)$status=="pending",
            identical(recent(child),c("Alpha","Revised")),row(child)$treatment_count==4L)

  # Recreate the old cache and event shape. A null previous value must not
  # cause the cached label to appear twice or look like an initial condition.
  for (baseline in list(NULL,"Earlier metadata")) {
    legacy <- group(if (is.null(baseline)) "Legacy" else "Legacy with initial")
    old <- commit(treat(legacy,3,"Stored text"))
    details <- read_detail(db,old$event_id)
    details$changes["previous_treatment"] <- list(baseline)
    write_detail(db,old$event_id,details)
    execute(db,"UPDATE culture_groups SET treatment=? WHERE id=?","Stored text",legacy)
    stopifnot(identical(headlines(legacy),"Stored text"),
              identical(row(legacy)$initial_treatment,baseline))
    commit(treat(legacy,4,"Second"))
    save("correct",group_id=legacy,event_id=old$event_id,field="treatment",replacement_text="Edited")
    tracked <- save("identify",group_id=legacy,occurred_at=at(5),label=paste0("Copy-",legacy))$children[[1]]$group_id
    stopifnot(identical(recent(legacy),c("Second","Edited")),
              identical(recent(tracked),recent(legacy)),
              identical(require_group(db,tracked)$treatment,baseline),
              identical(row(legacy)$initial_treatment,baseline),
              identical(require_group(db,legacy)$treatment,"Stored text"),
              identical(read_detail(db,old$event_id)$changes$previous_treatment,baseline))
  }
  # Legacy passage copied the last treatment when the destination field was
  # omitted. An explicit entry with the very same name must still be kept.
  parent <- group("Before passage")
  commit(treat(parent,2,"Same label"))
  destination <- function(label,...) list(label=label,vessel_id=vessel,quantity=2L,mode="ratio",dose=10,...)
  moved <- save("passage",group_id=parent,occurred_at=at(3),harvested=3L,
                outputs=list(destination("Implicit"),destination("Explicit",treatment="Same label")))
  implicit <- moved$children[[1]]$group_id
  explicit <- moved$children[[2]]$group_id
  extra <- save("seed_more",suspension_id=moved$suspension_id,occurred_at=at(4),
                outputs=list(destination("Extra")))$children[[1]]$group_id
  for (id in c(implicit,extra))
    execute(db,"UPDATE culture_groups SET treatment=? WHERE id=?","Same label",id)
  stopifnot(is.null(row(implicit)$treatment),is.null(row(extra)$initial_treatment),
            identical(row(explicit)$initial_treatment,"Same label"),
            identical(require_group(db,implicit)$treatment,"Same label"))
  first <- commit(treat(implicit,5,"First"))
  details <- read_detail(db,first$event_id)
  details$changes$previous_treatment <- "Same label"
  write_detail(db,first$event_id,details)
  commit(treat(implicit,6,"Latest"))
  sub <- save("identify",group_id=implicit,occurred_at=at(7),label="Subset")$children[[1]]$group_id
  stopifnot(is.null(row(sub)$initial_treatment),is.null(require_group(db,sub)$treatment),
            identical(row(sub)$treatment,"Latest"),identical(recent(sub),c("Latest","First")))
  stopifnot(nrow(query(db,"PRAGMA foreign_key_check"))==0L)
  cat("PASS: repeated and backdated treatments, corrections, membership and legacy initial conditions.\n")
}
test_treatments()
