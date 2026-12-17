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
  stopifnot(first$changes$treatment=="Alpha",!length(events(id)))
  original <- commit(first,"first-treatment")
  stopifnot(commit(first,"first-treatment")$event_id==original$event_id)
  repeat_entry <- commit(treat(id,3,"Alpha"))
  stopifnot(row(id)$treatment_count==2L,identical(recent(id),c("Alpha","Alpha")),
            identical(row(id)$recent_treatments[[1]]$event_id,repeat_entry$event_id))
  commit(treat(id,2,"Earlier"))
  stopifnot(identical(headlines(id),c("Earlier","Alpha","Alpha")),
            identical(row(id)$initial_treatment,"Initial note"),
            identical(require_group(db,id)$treatment,"Initial note"),
            !length(row(id)$ongoing_treatments))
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

  # An edit to the initial value reaches all members of the episode, leaving
  # each group's dated treatment entries intact.
  registration <- query(db,"SELECT id FROM events WHERE group_id=? AND kind='register_group'",id)$id
  initial <- function(value) {
    g <- group_snapshot(db,id)
    target <- edit_target(db,registration,g)
    target$group <- g
    target$masters <- api("get_reference_data")
    input <- htmltools::tagQuery(record_edit_inputs(target,"UTC"))$find("#edit_initial_treatment")
    stopifnot(identical(input$selectedTags()[[1]]$attribs$value,g$treatment))
    form <- list(kind="correct",group=g,target=target,event_id=registration,version=change_version(db))
    updates <- list(birth=list(initial_treatment=value))
    before <- group_snapshot(db,child)
    proposal <- review_edit(db,form,updates)
    stopifnot(proposal$required,identical(proposal$fields[[1]]$previous,g$treatment),
              proposal$impact[[1]]$group_id==child,
              identical(group_snapshot(db,child),before))
    commit_edit(db,form,updates,list(channel="shiny",client="Treatment test"))
    stopifnot(identical(row(id)$initial_treatment,value),identical(row(child)$initial_treatment,value),
              row(child)$revision==before$revision+1L,identical(recent(id),c("Parent only","Revised")),
              identical(recent(child),c("Alpha","Revised")))
  }
  initial("Revised entry")
  initial(NULL)

  # Each new episode takes its own initial condition.
  parent <- group("Before passage")
  commit(treat(parent,2,"Same label"))
  destination <- function(label,...) list(label=label,vessel_id=vessel,quantity=2L,mode="ratio",dose=10,...)
  moved <- save("passage",group_id=parent,occurred_at=at(3),harvested=3L,
                outputs=list(destination("Implicit"),destination("Explicit",treatment="Same label")))
  implicit <- moved$children[[1]]$group_id
  explicit <- moved$children[[2]]$group_id
  stopifnot(is.null(row(implicit)$treatment),is.null(row(implicit)$initial_treatment),
            identical(row(explicit)$initial_treatment,"Same label"))
  commit(treat(implicit,5,"First"))
  commit(treat(implicit,6,"Latest"))
  sub <- save("split_group",group_id=implicit,occurred_at=at(7),
              outputs=list(list(label="Subset",quantity=1L)))$children[[1]]$group_id
  stopifnot(is.null(row(sub)$initial_treatment),is.null(require_group(db,sub)$treatment),
            identical(row(sub)$treatment,"Latest"),identical(recent(sub),c("Latest","First")))
  stopifnot(nrow(query(db,"PRAGMA foreign_key_check"))==0L)
  cat("PASS: repeated and backdated treatments, corrections and episode initial conditions.\n")
}
test_treatments()
