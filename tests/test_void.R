source("src/load.R")
source("src/ui.R")

test_void <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Void test")
  draft <- function(kind,...) dispatch_tool(db,"preview_operation",object(operation=list(kind=kind,...)),ctx)
  commit <- function(d) dispatch_tool(db,"commit_operation",object(draft_id=d$draft_id,request_id=new_id(db)),ctx)
  save <- function(...) commit(draft(...))
  reject <- function(expr,pattern=NULL) {
    error <- tryCatch({force(expr);NULL},cultr_error=identity)
    stopifnot(inherits(error,"cultr_error"),is.null(pattern) || grepl(pattern,error$message,fixed=TRUE))
  }
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  register <- function(name,n=5L,...) save("register_group",label=name,cell_line_id=line,
    vessel_id=vessel,quantity=n,passage=1L,...)
  qty <- function(g) require_group(db,g)$quantity
  missing_group <- function(g) !nrow(query(db,"SELECT 1 FROM culture_groups WHERE id=?",g))
  exists_event <- function(id) nrow(query(db,"SELECT 1 FROM events WHERE id=?",id))==1L
  archive <- function(id) records(query(db,"SELECT * FROM voided_records WHERE id=?",id))[[1]]
  void <- function(e) commit_void(db,preview_void(db,e$event_id),editor="Reviewer",reason="Duplicate")
  at <- "2026-01-05"
  row <- function(g) Filter(function(i) i$id==g,list_cultures(db,list(status="all"))$cultures)[[1]]
  plan <- new_plan(db,"Log")
  add <- function(kind,g=NULL) plan_insert(db,list(plan_id=plan,kind=kind,group_id=g,notes="Original",
    day=at,time="09:20",amounts=if (kind=="end") list(quantity=2L)))
  item <- function(id) plan_item(db,id)
  link <- function(i,e) plan_write(db,list(op="link",id=i,revision=item(i)$revision,event_id=e$event_id))
  g <- register("Source")$entity_id
  first <- save("observe",group_id=g,occurred_at=at,confluence_pct=25)
  combined <- save("feed",group_id=g,occurred_at=at,medium="New",confluence_pct=60)
  obs <- combined$observation_event_id
  edit <- save("correct",group_id=g,event_id=obs,field="confluence_pct",replacement_pct=70,
               performed_by="Editor",reason="Corrected")
  paired <- function() search_records(db,list(domain="events",ids=list(combined$event_id),
    fields=list("observation_event_id","observation_lab_time")))$records[[1]]
  stopifnot(paired()$observation_event_id==obs,paired()$observation_lab_time==at)
  stopifnot(row(g)$last_confluence_pct==70)
  version <- change_version(db)
  preview <- preview_void(db,obs)
  stopifnot(preview$record$id==obs,preview$record$confluence_pct==70,change_version(db)==version,
            exists_event(obs),exists_event(edit$event_id),row(g)$last_confluence_pct==70)
  commit_void(db,preview,editor="Reviewer",reason="Duplicate")
  # The older standalone reading on that date must not replace a voided pair.
  stopifnot(is.null(paired()$observation_event_id),is.null(paired()$observation_lab_time))
  old <- archive(obs)
  stopifnot(old$editor=="Reviewer",old$reason=="Duplicate",length(decode(old$changes_json))==1L,
            decode(old$record_json)$original_confluence_pct==60,decode(old$record_json)$confluence_pct==70,
            !exists_event(obs),!exists_event(edit$event_id),exists_event(combined$event_id),
            row(g)$last_confluence_pct==25,row(g)$medium=="New",change_version(db)==version+1L,
            !obs %in% vapply(compare_data(db,g,"UTC")$events,`[[`,"","id"))
  reject(commit_void(db,preview))
  reject(preview_void(db,obs))
  void(combined)
  void(first)
  stopifnot(is.null(row(g)$medium),is.null(row(g)$last_observed_at))
  treatment <- save("treat",group_id=g,occurred_at=at,treatment="Entry")
  note <- save("note",group_id=g,occurred_at=at,note="Note")
  void(treatment)
  void(note)
  stopifnot(!exists_event(note$event_id),row(g)$treatment_count==0L,qty(g)==5L)

  # Only the matching item reopens. A late link or changed revision invalidates the earlier preview.
  one <- add("end",g)
  two <- add("end",g)
  end <- save("end",group_id=g,occurred_at=at,quantity=2L)
  stale <- preview_void(db,end$event_id)
  link(one,end)
  reject(commit_void(db,stale))
  preview <- preview_void(db,end$event_id)
  stopifnot(preview$linked$id==one,qty(g)==3L,item(one)$status=="completed")
  plan_change(db,one,item(one)$revision,list(notes="Updated"),"Updated notes")
  reject(commit_void(db,preview))
  preview <- preview_void(db,end$event_id)
  # A failure at the archive write must leave the original record and plan intact.
  execute(db,"CREATE TEMP TRIGGER fail_void BEFORE INSERT ON voided_records BEGIN SELECT RAISE(ABORT,'archive failed'); END")
  failure <- tryCatch(commit_void(db,preview),error=identity)
  execute(db,"DROP TRIGGER fail_void")
  stopifnot(inherits(failure,"error"),grepl("archive failed",conditionMessage(failure)),
            item(one)$status=="completed",item(one)$event_id==end$event_id,qty(g)==3L)
  commit_void(db,preview)
  reopened <- item(one)
  stopifnot(reopened$status=="pending",is.null(reopened$completed_at),is.null(reopened$event_id),
    reopened$notes=="Updated",reopened$time=="09:20",reopened$day==at,reopened$amounts$quantity==2L,
    reopened$group_id==g,item(two)$revision==1L,qty(g)==5L,!length(plan_matching_events(db,reopened)),
    identical(plan_log(db,one)[[1]]$before,preview$linked))

  cells <- save("harvest_cells",group_id=g,occurred_at=at,quantity=2L,label="Repeated")
  sample <- save("harvest_supernatant",group_id=g,occurred_at=at,quantity=2L,label="Repeated")
  closing <- save("end",group_id=g,occurred_at=at,quantity=3L)
  preview <- preview_void(db,cells$event_id)
  stopifnot(length(preview$later)==2L,qty(g)==0L)
  commit_void(db,preview)
  stopifnot(qty(g)==2L,read_detail(db,closing$event_id)$changes$quantity_after==2L,
    query(db,"SELECT id FROM harvest_samples")$id==sample$sample_id)
  void(sample)
  stopifnot(qty(g)==2L)
  void(closing)
  stopifnot(qty(g)==5L)

  stock <- save("freeze",group_id=g,occurred_at=at,quantity=3L,vials=5L)
  thaw <- function(label) save("thaw",stock_id=stock$stock_id,label=label,vials=2L,quantity=1L,
    vessel_id=vessel,occurred_at=at)
  first_draw <- thaw("First")
  second_draw <- thaw("Other")
  reject(preview_void(db,stock$event_id),substr(first_draw$event_id,1,8))
  thaw_plan <- add("thaw")
  link(thaw_plan,first_draw)
  preview <- preview_void(db,first_draw$event_id)
  stopifnot(preview$unassigned,qty(first_draw$entity_id)==1L,item(thaw_plan)$status=="completed")
  commit_void(db,preview)
  stopifnot(missing_group(first_draw$entity_id),item(thaw_plan)$status=="pending",
            item(thaw_plan)$needs_review==1L,is.null(item(thaw_plan)$group_id),
            query(db,"SELECT remaining_vials FROM frozen_stocks")$remaining_vials==3L,
            read_detail(db,second_draw$event_id)$changes$vials_before==5L)
  void(second_draw)
  void(stock)
  stopifnot(qty(g)==5L,!nrow(query(db,"SELECT 1 FROM frozen_stocks")))

  # Inherited records do not block removal, direct records and unresolved assignments do.
  save("observe",group_id=g,occurred_at=at,confluence_pct=30)
  split <- save("split_group",group_id=g,occurred_at=at,outputs=list(list(label="Branch",quantity=1L)))
  child <- split$children[[1]]$group_id
  earlier <- preview_void(db,split$event_id)
  task <- add("feed",child)
  reject(commit_void(db,earlier),substr(task,1,8))
  button <- function(id) as.character(void_button(db,list(event_id=id,version=change_version(db))))
  blocked <- button(split$event_id)
  stopifnot(grepl('aria-disabled="true"',blocked),grepl("pending plan item Medium change",blocked),
            grepl(substr(task,1,8),blocked))
  plan_write(db,list(op="cancel",id=task,revision=item(task)$revision))
  reject(commit_void(db,earlier),"changed")
  preview <- preview_void(db,split$event_id)
  warning <- as.character(review_canceled_items(preview$canceled_items))
  stopifnot(identical(preview$canceled_items,list(item(task))),grepl("Medium change",warning),
            grepl("unassigned",warning),grepl("review if restored",warning))
  stopifnot(!grepl("aria-disabled",button(split$event_id)),item(task)$status=="canceled",!missing_group(child))
  timed <- "2026-01-05T15:35:00Z"
  dependent <- save("note",group_id=child,occurred_at=timed,note="Check")
  reject(preview_void(db,split$event_id),substr(dependent$event_id,1,8))
  stopifnot(grepl(local_time(timed,display_zone()),button(split$event_id),fixed=TRUE))
  void(dependent)
  void(split)
  stopifnot(missing_group(child),qty(g)==5L,item(task)$status=="canceled",
    plan_log(db,task)[[1]]$before$group_id==child)
  plan_write(db,list(op="restore",id=task,revision=item(task)$revision))
  stopifnot(item(task)$status=="pending",is.null(item(task)$group_id),item(task)$needs_review==1L)

  other <- register("Pool")$entity_id
  dest <- function(name) list(label=name,vessel_id=vessel,quantity=1L,mode="ratio",dose=3)
  pool <- save("passage",group_id=g,occurred_at=at,harvested=5L,
    additional_pooled_sources=list(list(group_id=other,harvested=1L)),outputs=list(dest("Source")))
  result <- pool$children[[1]]$group_id
  later <- save("note",group_id=result,occurred_at=at,note="Dependent record")
  reject(preview_void(db,pool$event_id),substr(later$event_id,1,8))
  void(later)
  void(pool)
  stopifnot(qty(g)==5L,qty(other)==5L,missing_group(result),
            setequal(unlist(decode(archive(pool$event_id)$affected_json)),c(g,other)),
            !nrow(query(db,"SELECT 1 FROM group_relations")),!nrow(query(db,"SELECT 1 FROM suspensions")),
            !nrow(query(db,"PRAGMA foreign_key_check")),query(db,"PRAGMA integrity_check")[[1]]=="ok")

  # The entry has no direct dependencies, but restoring its quantity would
  # reopen a group whose label has since passed to another active group.
  closed <- register("Reused",3L)$entity_id
  partial <- save("end",group_id=closed,occurred_at=at,quantity=1L)
  next_group <- save("passage",group_id=closed,occurred_at=at,harvested=2L,outputs=list(dest("Reused")))
  stopifnot(grepl("duplicate the active group",button(partial$event_id)),qty(closed)==0L,
            exists_event(partial$event_id),qty(next_group$children[[1]]$group_id)==1L)

  # A linked edit opened from Compare must still void its original record.
  # Another tab can save a change either before preview or before confirmation.
  origin <- register("Linked",3L)$entity_id
  reading <- save("observe",group_id=origin,occurred_at=at,confluence_pct=10)
  fork <- save("split_group",group_id=origin,occurred_at=at,outputs=list(list(label="Linked child",quantity=1L)))
  server <- function(input,output,session) mount_workspace(input,output,session,db,"UTC")
  testServer(server,{
    session$setInputs(inventory="active",search="Linked child")
    session$setInputs(open_compare=list(id=fork$children[[1]]$group_id))
    pick <- list(id=reading$event_id,compare=TRUE)
    session$setInputs(pick_correction=pick)
    save("note",group_id=origin,occurred_at=at,note="Other tab")
    session$setInputs(pick_void=1)
    session$setInputs(confirm_void=1)
    stopifnot(exists_event(reading$event_id))
    session$setInputs(pick_correction=pick)
    session$setInputs(pick_void=2)
    save("note",group_id=origin,occurred_at=at,note="Another update")
    session$setInputs(confirm_void=2)
    stopifnot(exists_event(reading$event_id),!session$isClosed())
    session$setInputs(edit_record=1)
    session$setInputs(pick_correction=pick)
    session$setInputs(pick_void=3)
    session$setInputs(confirm_void=3)
    stopifnot(!exists_event(reading$event_id),archive(reading$event_id)$group_id==origin,
              output$group_view=="compare")
  })

  # A historical feed remains inherited only until another feed supersedes it.
  seed <- register("Time ties",3L,treatment="Original")
  old <- save("feed",group_id=seed$entity_id,occurred_at=at,medium="First")
  latest <- save("feed",group_id=seed$entity_id,occurred_at=at,medium="Recent")
  branch <- save("split_group",group_id=seed$entity_id,occurred_at=at,outputs=list(list(label="Inherited",quantity=1L)))
  child <- branch$children[[1]]$group_id
  stopifnot(row(child)$medium=="Recent")
  save("correct",group_id=seed$entity_id,event_id=latest$event_id,field="medium",
       replacement_text="Edited",performed_by="Editor")
  stopifnot(row(child)$medium=="Edited")
  void(latest)
  inherited <- group_history(db,child)$events
  stopifnot(row(child)$medium=="First",
            sum(vapply(inherited,function(e) e$id==latest$event_id && !is.null(e$voided),TRUE))==1L)
  void(branch)
  void(old)
  # A backdated entry saved after a feed can be the previous value by date.
  later <- save("feed",group_id=seed$entity_id,occurred_at="2026-01-04",medium="Later")
  earlier <- save("feed",group_id=seed$entity_id,occurred_at="2026-01-03",medium="Earlier")
  branch <- save("split_group",group_id=seed$entity_id,occurred_at=at,outputs=list(list(label="Inherited",quantity=1L)))
  child <- branch$children[[1]]$group_id
  stopifnot(row(child)$medium=="Later")
  void(later)
  stopifnot(row(child)$medium=="Earlier")
  void(branch)
  void(earlier)
  # Deleting the last event cannot let SQLite reuse its chronological tie breaker.
  last <- save("treat",group_id=seed$entity_id,occurred_at=at,treatment="Recent")
  stopifnot(row(seed$entity_id)$treatment=="Recent")
  void(last)
  next_entry <- save("note",group_id=seed$entity_id,occurred_at=at,note="Still active")
  stopifnot(row(seed$entity_id)$initial_treatment=="Original",row(seed$entity_id)$treatment=="Original",
            read_history_record(db,next_entry$event_id)$event_order>archive(last$event_id)$position)
  reject(preview_void(db,seed$event_id),substr(next_entry$event_id,1,8))
  void(next_entry)
  void(seed)
  archived <- orphaned_voids(db)
  stopifnot(missing_group(seed$entity_id),seed$event_id %in% vapply(archived,`[[`,"","id"),
            !nrow(query(db,"PRAGMA foreign_key_check")))

  # An MCP passage edit belongs to the group, even if the caller supplied an observation.
  ctx <- list(channel="mcp",client="Void test")
  birth <- register("Archived",started_on="2026-01-02",medium="Base",location="Old",
                    treatment="At entry",seed_live_per_unit=42)
  gid <- birth$entity_id
  reading <- save("observe",group_id=gid,occurred_at=at,confluence_pct=25)
  passage <- draft("correct",group_id=gid,event_id=reading$event_id,field="passage",
                   replacement_passage=8L,performed_by="Editor",reason="Reviewed")
  stopifnot(passage$operation$event_id==birth$event_id,passage$changes$target_kind=="register_group")
  edit <- commit(passage)
  void(reading)
  history <- group_history(db,gid)$events
  changes <- Filter(function(e) e$id==birth$event_id,history)[[1]]$edits
  stopifnot(row(gid)$passage==8L,exists_event(edit$event_id),length(changes)==1L,
            changes[[1]]$editor=="Editor",changes[[1]]$reason=="Reviewed",
            changes[[1]]$fields[[1]]$previous==1L,changes[[1]]$fields[[1]]$replacement==8L,
            !length(decode(archive(reading$event_id)$changes_json)))

  # Reproduce a previously saved passage correction on a split child's observation.
  # Its creation event belongs to the parent. The reading's own edits stay archived.
  split <- save("split_group",group_id=gid,occurred_at=at,outputs=list(list(label="Child",quantity=1L)))
  child <- split$children[[1]]$group_id
  reading <- save("observe",group_id=child,occurred_at="2026-01-06",confluence_pct=40)
  edit <- save("correct",group_id=child,event_id=reading$event_id,field="passage",replacement_passage=9L)
  d <- read_detail(db,edit$event_id)
  stopifnot(d$operation$event_id==split$event_id)
  d$operation$event_id <- d$changes$target_event_id <- reading$event_id
  d$changes$target_kind <- "observe"
  d$changes$target_at <- "2026-01-06"
  write_detail(db,edit$event_id,d)
  execute(db,"UPDATE event_corrections SET target_event_id=? WHERE correction_event_id=?",reading$event_id,edit$event_id)
  save("correct",group_id=child,event_id=reading$event_id,field="confluence_pct",replacement_pct=45)
  preview <- preview_void(db,reading$event_id)
  stopifnot(length(record_changes(db,reading$event_id))==2L)
  commit_void(db,preview)
  d <- read_detail(db,edit$event_id)
  prior <- decode(archive(reading$event_id)$changes_json)
  stopifnot(row(child)$passage==9L,row(gid)$passage==8L,d$operation$event_id==split$event_id,
            d$changes$target_event_id==split$event_id,d$changes$target_kind=="split_group",d$changes$target_at==at,
            length(record_changes(db,split$event_id))==1L,length(prior)==1L,
            prior[[1]]$fields[[1]]$field=="confluence_pct")
  void(split)
  stopifnot(!exists_event(edit$event_id),length(decode(archive(split$event_id)$changes_json))==1L)

  # Archive the corrected registration and keep its values visible after withdrawal.
  save("correct",group_id=gid,event_id=birth$event_id,field="location",replacement_text="Shelf B")
  void(birth)
  old <- archive(birth$event_id)
  record <- decode(old$record_json)
  archived <- Filter(function(e) e$id==birth$event_id,orphaned_voids(db))
  html <- as.character(orphaned_history(archived,"UTC"))
  stopifnot(missing_group(gid),identical(record$started_on,"2026-01-02"),identical(record$start_precision,"date"),
            identical(record$cell_line_id,line),identical(record$cell_line,"Example"),identical(record$location,"Shelf B"),
            identical(record$passage,8L),identical(record$initial_treatment,"At entry"),identical(record$medium,"Base"),
            record$details$seed_live_per_unit==42,length(decode(old$changes_json))==2L,
            grepl("Example",html),grepl("2026-01-02",html),grepl("At entry",html),
            grepl("Shelf B",html),grepl("Reviewed",html),!grepl("data-correct-id|data-void-id",html))

  # A vessel edit must refresh the unit in the expanded thaw summary, too.
  ctx <- list(channel="shiny",client="Void test")
  plate <- save("register_vessel",name="Plate fixture",unit="plate")$entity_id
  thaw <- save("thaw",cell_line_id=line,vessel_id=vessel,label="External",quantity=1L,vials=1L,occurred_at=at)
  group <- group_snapshot(db,thaw$entity_id)
  target <- edit_target(db,thaw$event_id,group)
  form <- list(group=group,target=target,event_id=thaw$event_id,version=change_version(db))
  commit_edit(db,form,list(birth=list(vessel_id=plate)),ctx)
  event <- read_history_record(db,thaw$event_id)
  html <- as.character(history_event(event,row(thaw$entity_id),"UTC"))
  stopifnot(identical(event$details$operation$vessel_id,plate),identical(event$details$changes$quantity_unit,"plate"),
            grepl("1 plate",html),!grepl("1 dish",html),!nrow(query(db,"PRAGMA foreign_key_check")))
  cat("PASS: void preview, archive, passage edits, thaw units, dependencies, inventory, stock replay and plan reopening.\n")
}
test_void()
