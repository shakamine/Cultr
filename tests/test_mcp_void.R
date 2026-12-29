source("src/load.R")

test_mcp_void <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Fixture")
  call <- function(tool,...) dispatch_tool(db,tool,object(...),ctx)
  draft <- function(kind,...) call("preview_operation",operation=list(kind=kind,...))
  commit <- function(d,key=new_id(db)) call("commit_operation",draft_id=d$draft_id,request_id=key)
  save <- function(...) commit(draft(...))
  void <- function(event,...) draft("void",group_id=event$entity_id,event_id=event$event_id,...)
  reject <- function(expr,code="VALIDATION_ERROR",field=NULL) {
    error <- tryCatch({force(expr);NULL},cultr_error=identity)
    stopifnot(inherits(error,"cultr_error"),error$code==code,is.null(field) || identical(error$field,field))
    error$message
  }
  present <- function(event) nrow(query(db,"SELECT 1 FROM events WHERE id=?",event$event_id))==1L
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  register <- function(label) save("register_group",label=label,quantity=3L,cell_line_id=line,vessel_id=vessel)
  day <- "2026-01-05"
  birth <- register("Source")
  gid <- birth$entity_id
  note <- save("note",group_id=gid,occurred_at=day,note="Original",performed_by="Recorder")
  edit <- save("correct",group_id=gid,event_id=note$event_id,field="note",
               replacement_note="Updated",performed_by="Editor",reason="Typo")
  split <- save("split_group",group_id=gid,occurred_at=day,outputs=list(list(label="Branch",quantity=1L)))
  child <- split$children[[1]]$group_id

  # An inherited record must be addressed by its actual owner. The correction
  # is archived with the note and cannot be voided separately.
  ctx <- list(channel="mcp",client="Void test")
  reject(draft("void",group_id=child,event_id=note$event_id),field="event_id")
  reject(void(edit),field="event_id")
  reject(void(note,occurred_at=day),field="occurred_at")
  version <- change_version(db)
  d <- void(note,performed_by=" Reviewer ",reason=" Duplicate ")
  stopifnot(d$expected_revision==require_group(db,gid)$revision,
            identical(d$changes$affected,list(gid)),length(d$changes$removed_groups)==0L,
            d$changes$record$note=="Updated",d$changes$changes[[1]]$editor=="Editor",
            grepl("cannot be undone",d$warnings[[1]]),present(note),present(edit),change_version(db)==version)
  receipt <- commit(d)
  archived <- history_voids(db,child)[[1]]
  stopifnot(receipt$kind=="void",receipt$entity_id==gid,receipt$event_id==note$event_id,
            receipt$voided_kind=="note",!present(note),!present(edit),present(split),
            archived$performed_by=="Recorder",archived$channel=="shiny",archived$client=="Fixture",
            archived$voided$editor=="Reviewer",archived$voided$reason=="Duplicate",
            identical(archived$voided$channel,"mcp"),identical(archived$voided$client,ctx$client),
            archived$edits[[1]]$reason=="Typo",archived$original_note=="Original",archived$note=="Updated",
            identical(commit(d,receipt$request_id),receipt),change_version(db)==version+1L)
  reject(commit(d),"CONFLICT")
  reject(void(note),field="event_id")

  # Work on a child leaves the source revision alone, but now blocks removal.
  stale <- void(split)
  dependent <- save("note",group_id=child,occurred_at=day,note="Keep this group")
  stopifnot(stale$expected_revision==require_group(db,gid)$revision)
  reject(commit(stale),"CONFLICT")
  stopifnot(grepl(substr(dependent$event_id,1,8),reject(void(split))),present(split),present(dependent))
  commit_void(db,preview_void(db,dependent$event_id))
  web <- Filter(function(e) e$id==dependent$event_id,history_voids(db,child))[[1]]
  stopifnot(identical(web$voided$channel,"shiny"))
  removed <- commit(void(split))
  stopifnot(identical(removed$removed_groups,list(child)),require_group(db,gid)$quantity==3L)

  # A newer reading on the source masks a change that is still visible on
  # split descendants. Entry order separates these events on the same day.
  source <- save("register_group",label="A",quantity=6L,cell_line_id=line,vessel_id=vessel)$entity_id
  fork <- function(id,label,n=1L) save("split_group",group_id=id,occurred_at=day,
    outputs=list(list(label=label,quantity=n)))$children[[1]]$group_id
  read_group <- function(id) list_cultures(db,list(group_id=id))$cultures[[1]]
  earlier <- fork(source,"Earlier")
  old <- save("observe",group_id=source,occurred_at=day,confluence_pct=60)
  save("correct",group_id=source,event_id=old$event_id,field="confluence_pct",replacement_pct=67)
  branch <- fork(source,"B",3L)
  nested <- fork(branch,"C")
  own <- fork(branch,"D")
  save("observe",group_id=own,occurred_at=day,confluence_pct=55)
  save("observe",group_id=source,occurred_at=day,confluence_pct=89)
  groups <- c(source,earlier,branch,nested,own)
  revisions <- function() vapply(groups,function(id) require_group(db,id)$revision,0L,USE.NAMES=FALSE)
  before <- revisions()
  preview <- void(old)
  effects <- preview$changes$impact
  stopifnot(setequal(unlist(preview$changes$affected),c(source,branch,nested)),
            identical(vapply(effects,`[[`,"","group_id"),c(branch,nested)),
            all(vapply(effects,function(i) i$metric=="Last observation" &&
              i$previous==paste0("67% · ",day) && is.null(i$replacement),TRUE)),
            read_group(branch)$last_confluence_pct==67,identical(before,revisions()))
  commit(preview)
  stopifnot(identical(revisions()-before,c(1L,0L,1L,1L,0L)),
            is.null(read_group(branch)$last_confluence_pct),is.null(read_group(nested)$last_observed_at),
            read_group(source)$last_confluence_pct==89,read_group(own)$last_confluence_pct==55,
            !length(history_voids(db,earlier)))
  for (id in c(source,branch,nested,own)) {
    rows <- history_voids(db,id)
    stopifnot(length(rows)==1L,rows[[1]]$id==old$event_id,rows[[1]]$history_group_id==source,
              rows[[1]]$voided$channel=="mcp",length(rows[[1]]$edits)==1L)
  }

  # A schedule link can change without any group revision advancing.
  target <- register("Withdrawn")
  item_id <- plan_insert(db,list(plan_id=new_plan(db,"Work"),kind="register_group",day=day))
  item <- function() plan_item(db,item_id)
  stale <- void(target)
  plan_write(db,list(op="link",id=item_id,revision=item()$revision,event_id=target$event_id))
  reject(commit(stale),"CONFLICT")
  stale <- void(target)
  canceled <- plan_insert(db,list(plan_id=item()$plan_id,kind="observe",group_id=target$entity_id,day=day))
  plan_write(db,list(op="cancel",id=canceled,revision=1L))
  reject(commit(stale),"CONFLICT")
  d <- void(target)
  linked <- item()
  stopifnot(identical(d$changes$linked,linked),d$changes$unassigned,
            identical(d$changes$canceled_items,list(plan_item(db,canceled))),
            any(grepl("review if restored",unlist(d$warnings))),
            identical(d$changes$removed_groups,list(target$entity_id)),linked$status=="completed")
  version <- change_version(db)
  key <- new_id(db)
  # Even failure at the final receipt write must roll back the archive,
  # group withdrawal and plan reopening together.
  execute(db,"CREATE TEMP TRIGGER reject_receipt BEFORE INSERT ON operation_results
    BEGIN SELECT RAISE(ABORT,'receipt failed'); END")
  failure <- tryCatch(commit(d,key),error=identity)
  execute(db,"DROP TRIGGER reject_receipt")
  stopifnot(inherits(failure,"error"),grepl("receipt failed",conditionMessage(failure)),
            present(target),identical(item(),linked),change_version(db)==version,
            call("get_operation_result",request_id=key)$status=="unknown")
  result <- commit(d,key)
  retired <- Filter(function(e) e$id==target$event_id,orphaned_voids(db))[[1]]
  stopifnot(result$reopened_plan_item_id==item_id,identical(result$removed_groups,list(target$entity_id)),
            is.null(plan_item(db,canceled)$group_id),plan_item(db,canceled)$status=="canceled",
            identical(retired$voided$channel,"mcp"),is.null(retired$voided$editor),!present(target),
            item()$status=="pending",is.null(item()$group_id),item()$needs_review==1L,
            identical(commit(d,key),result),call("get_operation_result",request_id=key)$result$event_id==target$event_id,
            change_version(db)==version+1L,!nrow(query(db,"PRAGMA foreign_key_check")))

  # The linked item reopens in addition to the canceled items losing their assignments.
  target <- register("Limit")
  plan_write(db,list(op="link",id=item_id,revision=item()$revision,event_id=target$event_id))
  plan <- item()$plan_id
  write_transaction(db,{
    for (i in seq_len(100L)) {
      id <- plan_insert(db,list(plan_id=plan,kind="observe",group_id=target$entity_id))
      plan_change(db,id,1L,list(status="canceled"),"Canceled")
    }
  })
  stopifnot(grepl("101 items",reject(void(target))),present(target),item()$status=="completed",
            plan_item(db,id)$group_id==target$entity_id)
  cat("PASS: MCP Void ownership, preview, conflicts, audit, plan reopening, rollback and retry.\n")
}
test_mcp_void()
