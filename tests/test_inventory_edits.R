source("src/load.R")
test_inventory_edits <- function() {
  root <- tempfile()
  dir.create(root)
  on.exit(unlink(root,recursive=TRUE))
  path <- file.path(root,"inventory.sqlite")
  db <- open_database(path)
  on.exit(DBI::dbDisconnect(db),add=TRUE,after=FALSE)
  call <- function(name,...) dispatch_tool(db,name,object(...),list(channel="mcp",client="Ledger test"))
  draft <- function(kind,...) call("preview_operation",operation=list(kind=kind,...))
  commit <- function(d,key=new_id(db)) call("commit_operation",draft_id=d$draft_id,request_id=key)
  save <- function(...) commit(draft(...))
  reject <- function(expr,...,code=NULL,field=NULL) {
    err <- tryCatch({force(expr);NULL},cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"))
    for (part in c(...)) stopifnot(grepl(part,err$message,fixed=TRUE))
    if (!is.null(code)) stopifnot(err$code==code)
    if (!is.null(field)) stopifnot(err$field==field)
  }
  at <- "2026-12-10T15:05:30Z"
  stamp <- format(as.POSIXct("2026-12-10 15:05",tz="UTC"),"%Y-%m-%d %H:%M",tz=display_zone())
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish",area_cm2=10,area_source="A")$entity_id
  register <- function(label,qty=6L,...) save("register_group",label=label,cell_line_id=line,
    vessel_id=vessel,quantity=qty,passage=2L,...)
  group <- function(id) group_snapshot(db,id)
  qty <- function(id) group(id)$quantity
  detail <- function(event) read_detail(db,event$event_id)
  history_detail <- function(event,group_id) {
    events <- call("get_culture_history",group_id=group_id)$events
    events[[match(event$event_id,vapply(events,`[[`,"","id"))]]$details
  }
  edit <- function(event,field,...) draft("correct",group_id=event$entity_id,event_id=event$event_id,
      field=field,reason="Reconciled log",...)
  rows <- function(...) lapply(list(...),function(n) list(quantity=n))
  source <- register("Parent")
  id <- source$entity_id
  reject(draft("freeze",group_id=id,quantity=7L,vials=5L,occurred_at=at),'Freeze for "Parent"',stamp,
         "6 vessels available","entered 7",code="INSUFFICIENT_QUANTITY",field="quantity")
  obs <- save("observe",group_id=id,occurred_at=at,confluence_pct=70)
  lot <- save("freeze",group_id=id,quantity=2L,vials=5L,occurred_at=at)
  sample <- save("harvest_supernatant",group_id=id,occurred_at=at,quantity=3L,label="Sample",volume_ml=1)
  end <- save("end",group_id=id,occurred_at=at,quantity=4L,note="Done")
  reject(edit(source,"quantity",replacement_quantity=4L),'Collect supernatant for "Parent"',stamp,
         "needs 3 vessels","would leave 2",code="VALIDATION_ERROR",field="quantity")
  reject(edit(source,"quantity",replacement_quantity=5L),'End for "Parent"',stamp,"needs 4 vessels","would leave 3")
  change <- edit(source,"quantity",replacement_quantity=8L)
  stopifnot(qty(id)==0,detail(lot)$changes$quantity_before==6L,change$changes$impact[[1]]$replacement==2L)
  later <- change$changes$impact[-1L]
  labels <- vapply(later,`[[`,"","metric")
  ids <- vapply(list(obs,lot,sample,end),function(e) substr(e$event_id,1,8),"")
  stopifnot(length(later)==4L,all(endsWith(labels,ids)),all(grepl(stamp,labels,fixed=TRUE)),
    identical(vapply(later,`[[`,0,"previous"),c(6,4,4,0)),
    identical(vapply(later,`[[`,0,"replacement"),c(8,6,6,2)))
  # Editing a note alongside the quantity must keep the same per-record effects.
  form <- list(kind="correct",group=group(id),event_id=source$event_id,version=change_version(db))
  batch <- list(fields=list(list(field="note",replacement_note="Updated"),
                            list(field="quantity",replacement_quantity=8L)))
  preview <- review_edit(db,form,batch)
  stopifnot(preview$required,identical(preview$impact,change$changes$impact),qty(id)==0)
  # Simulate a failure after reconciliation, before the audit write succeeds.
  execute(db,"CREATE TEMP TRIGGER fail_edit BEFORE INSERT ON event_corrections BEGIN SELECT RAISE(ABORT,'audit failed'); END")
  failed <- tryCatch(commit(change,"once"),error=identity)
  execute(db,"DROP TRIGGER fail_edit")
  stopifnot(inherits(failed,"error"),grepl("audit failed",conditionMessage(failed)),qty(id)==0,
    detail(lot)$changes$quantity_before==6L,!nrow(query(db,"SELECT 1 FROM correction_groups")))
  commit(change,"once")
  commit(change,"once")
  stopifnot(qty(id)==2L,group(id)$status=="active",detail(lot)$changes$quantity_before==8L,
    detail(end)$changes$quantity_after==2L,detail(sample)$changes$quantity_before==6L,
    query(db,"SELECT target_quantity FROM events WHERE id=?",obs$event_id)$target_quantity==8L)
  reject(edit(sample,"quantity",replacement_quantity=7L),'Collect supernatant for "Parent"',stamp,
         "6 vessels available","entered 7")
  commit(edit(lot,"quantity",replacement_quantity=3L))
  commit(edit(sample,"quantity",replacement_quantity=2L))
  stopifnot(qty(id)==1L,query(db,"SELECT source_quantity FROM harvest_samples")$source_quantity==2L)
  commit(edit(end,"quantity",replacement_quantity=5L))
  stopifnot(qty(id)==0,group(id)$status=="ended")
  thaw <- function(label,n) draft("thaw",stock_id=lot$stock_id,quantity=2L,vials=n,occurred_at=at,label=label,vessel_id=vessel)
  child <- commit(thaw("Child",2L))
  second <- commit(thaw("Other",2L))
  pending <- thaw("Not saved",1L)
  reject(thaw("Short",2L),'Thaw for "Short"','stock from "Parent"',stamp,"1 vial available","entered 2",
         code="INSUFFICIENT_QUANTITY",field="vials")
  reject(edit(lot,"vials",replacement_quantity=3L),'stock from "Parent"',"at least 4 vials","entered 3",
         'Thaw for "Other"',stamp,"needs 2 vials","only 1",code="VALIDATION_ERROR",field="vials")
  commit(edit(lot,"vials",replacement_quantity=7L))
  reject(commit(pending))
  commit(edit(child,"vials",replacement_quantity=3L))
  reject(edit(child,"vials",replacement_quantity=6L),"at most 5 vials","entered 6",'Thaw for "Other"',stamp,"only 1")
  stopifnot(detail(child)$changes$vials_before==7L,detail(second)$changes$vials_before==4L,
    detail(second)$changes$vials_after==2L,query(db,"SELECT remaining_vials FROM frozen_stocks")$remaining_vials==2L)
  child_id <- child$entity_id
  output <- function(label,n=1L) list(label=label,vessel_id=vessel,quantity=n,mode="ratio",dose=4)
  p <- save("passage",group_id=child_id,occurred_at=at,harvested=2L,count_mode="live",concentration=1000,
    volume_ml=8,outputs=list(output("First",2L),output("Next")))
  first <- p$children[[1]]$group_id
  next_id <- p$children[[2]]$group_id
  commit(edit(child,"quantity",replacement_quantity=4L))
  stopifnot(qty(child_id)==2L,detail(p)$changes$sources[[1]]$remaining==2L,detail(child)$children[[1]]$quantity==4L)
  harvested <- commit(edit(p,"source_quantities",replacement_quantities=rows(1L)))
  transfer <- call("search_records",domain="events",ids=list(p$event_id),
    fields=list("vessels_before","vessels_harvested","source_live_cells"))$records[[1]]
  stopifnot(transfer$vessels_before==4L,transfer$vessels_harvested==1L,
            transfer$source_live_cells==8000)
  stopifnot(any(vapply(call("get_culture_history",group_id=next_id)$events,
                       function(e) e$id==harvested$event_id,logical(1))))
  stopifnot(qty(child_id)==3L,detail(p)$changes$allocated_ml==6,
            detail(p)$changes$allocations[[1]]$live_per_unit==2000)
  over <- edit(p,"destination_quantities",replacement_quantities=rows(4L,1L))
  stopifnot(length(over$warnings)>0L)
  stopifnot(qty(first)==2L,detail(p)$changes$allocated_ml==6)
  commit(edit(p,"destination_quantities",replacement_quantities=rows(3L,1L)))
  stopifnot(qty(first)==3L,detail(p)$changes$allocated_ml==8)
  commit(edit(p,"source_quantities",replacement_quantities=rows(2L)))
  commit(edit(p,"destination_quantities",replacement_quantities=rows(3L,2L)))
  stopifnot(qty(next_id)==2L,detail(p)$changes$allocated_ml==5)
  stale <- edit(source,"passage",replacement_passage=8L)
  split <- save("split_group",group_id=first,occurred_at=at,outputs=list(list(label="Left",quantity=1L),list(label="Right",quantity=2L)))
  reject(commit(stale))
  left <- split$children[[1]]$group_id
  right <- split$children[[2]]$group_id
  reject(edit(p,"destination_quantities",replacement_quantities=rows(4L,2L)),'Split for "First"',stamp,
         "moved all 3 vessels","give it 4")
  reject(edit(split,"destination_quantities",replacement_quantities=rows(2L,2L)),'Split for "First"',
         "moved all 3 vessels","destinations total 4")
  commit(edit(split,"destination_quantities",replacement_quantities=rows(2L,1L)))
  stopifnot(qty(left)==2L,qty(right)==1L)
  pending <- edit(p,"destination_quantities",replacement_quantities=rows(3L,1L))
  change <- commit(edit(source,"passage",replacement_passage=8L))
  reject(commit(pending))
  stopifnot(group(left)$passage==9L,group(right)$passage==9L,group(next_id)$passage==9L,
    group(second$entity_id)$passage==8L,detail(child)$changes$passage==8L,
    history_detail(p,next_id)$changes$destination_passage==9L,
    any(vapply(call("get_culture_history",group_id=left)$events,function(e) e$id==change$event_id,logical(1))))
  parent_before <- group(child_id)
  sibling_before <- group(next_id)
  shared <- detail(p)
  commit(edit(split,"passage",replacement_passage=0L))
  stopifnot(group(left)$passage==0L,group(right)$passage==0L,group(first)$passage==0L)
  commit(edit(split,"passage",clear_value=TRUE))
  stopifnot(is.null(group(first)$passage),is.null(group(left)$passage),identical(group(next_id),sibling_before))
  commit(edit(split,"passage",replacement_passage=5L))
  stopifnot(identical(parent_before,group(child_id)),group(id)$passage==8L,group(next_id)$passage==9L,
    identical(detail(p),shared))

  # Edit a child through its creation event, which belongs to the split parent.
  leaf <- list(entity_id=left,event_id=split$event_id)
  parent_before <- group(first)
  sibling_before <- group(right)
  reject(edit(leaf,"note",replacement_note="Another group's note"))
  reject(edit(list(entity_id=left,event_id=source$event_id),"passage",replacement_passage=7L))
  preview <- edit(leaf,"passage",replacement_passage=7L)
  stopifnot(length(preview$changes$impact)==1L,preview$changes$impact[[1]]$group_id==left,group(left)$passage==5L)
  leaf_change <- commit(preview)
  logged <- function(gid) any(vapply(call("get_culture_history",group_id=gid)$events,
    function(e) e$id==leaf_change$event_id,logical(1)))
  stopifnot(logged(left),!logged(right),!logged(first),group(left)$passage==7L,
    group(left)$episode_id==group(right)$episode_id,identical(parent_before,group(first)),
    identical(sibling_before,group(right)))
  unit <- save("split_group",group_id=left,occurred_at=at,
    outputs=list(list(label="One",quantity=1L)))$children[[1]]$group_id
  stopifnot(group(unit)$passage==7L)
  child_stock <- save("freeze",group_id=unit,occurred_at=at,quantity=1L,vials=3L)
  draw <- function(label) draft("thaw",stock_id=child_stock$stock_id,quantity=1L,vials=1L,
    occurred_at=at,label=label,vessel_id=vessel)
  th <- commit(draw("Thawed unit"))
  seeded <- save("passage",group_id=th$entity_id,occurred_at=at,harvested=1L,outputs=list(output("From thaw")))
  future <- draw("Old thaw")
  branch_change <- edit(leaf,"passage",replacement_passage=12L)
  stopifnot(setequal(vapply(branch_change$changes$impact,function(i) i$group_id,""),
    c(left,unit,th$entity_id,seeded$children[[1]]$group_id)))
  commit(branch_change)
  reject(commit(future))
  stopifnot(detail(th)$changes$passage==12L,group(commit(draw("Later thaw"))$entity_id)$passage==12L,
    group(seeded$children[[1]]$group_id)$passage==13L,identical(parent_before,group(first)),
    identical(sibling_before,group(right)))
  commit(edit(child_stock,"passage",clear_value=TRUE))
  stopifnot(group(left)$passage==12L,is.null(group(unit)$passage),is.null(group(th$entity_id)$passage),
    is.null(history_detail(seeded,th$entity_id)$changes$destination_passage))

  # A reported destination is original input. The result follows each corrected source.
  unknown <- save("register_group",label="Unknown",cell_line_id=line,vessel_id=vessel,quantity=1L)
  reported <- save("passage",group_id=unknown$entity_id,occurred_at=at,harvested=1L,
    destination_passage=9L,outputs=list(output("Reported")))
  middle <- reported$children[[1]]$group_id
  later <- save("passage",group_id=middle,occurred_at=at,harvested=1L,outputs=list(output("Later")))
  first_edit <- commit(edit(unknown,"passage",replacement_passage=1L))
  correction <- edit(unknown,"passage",replacement_passage=5L)
  stopifnot(detail(reported)$changes$destination_passage==2L,detail(later)$changes$destination_passage==3L)
  commit(correction)
  updated <- history_detail(reported,middle)
  stopifnot(updated$operation$destination_passage==9L,updated$changes$destination_passage==6L,
    group(middle)$passage==6L,history_detail(later,middle)$changes$destination_passage==7L)
  commit(edit(unknown,"passage",clear_value=TRUE))
  cleared <- history_detail(reported,middle)
  stopifnot(detail(first_edit)$changes$replacement==1L,cleared$operation$destination_passage==9L,
    "destination_passage" %in% names(cleared$changes),
    is.null(cleared$changes$destination_passage),is.null(detail(later)$changes$destination_passage))

  a <- register("Pool A")
  b <- register("Pool B",7L)
  reject(draft("passage",group_id=a$entity_id,occurred_at=at,harvested=2L,
    additional_pooled_sources=list(list(group_id=b$entity_id,harvested=8L)),outputs=list(output("Pooled"))),
    'Passage for "Pool B"',stamp,"7 vessels available","entered 8",code="INSUFFICIENT_QUANTITY",field="harvested")
  reject(draft("split_group",group_id=a$entity_id,occurred_at=at,outputs=list(list(label="Excess",quantity=7L))),
    'Split for "Pool A"',stamp,"6 vessels available","entered 7",field="outputs")
  reject(draft("split_group",group_id=a$entity_id,occurred_at=at,
    outputs=list(list(label="Repeat",quantity=1L),list(label="REPEAT",quantity=1L))),
    '"REPEAT"',"different label",field="label")
  pooled <- save("passage",group_id=a$entity_id,occurred_at=at,harvested=2L,
    additional_pooled_sources=list(list(group_id=b$entity_id,harvested=2L)),outputs=list(output("Pooled"),output("Other pooled")))
  # The pooled record belongs to A, but the changed balance is B's.
  reject(edit(b,"quantity",replacement_quantity=1L),'Passage for "Pool B"',stamp,"needs 2 vessels","would leave 1")
  reject(edit(pooled,"source_quantities",replacement_quantities=rows(2L,8L)),'Passage for "Pool B"',stamp,
         "7 vessels available","entered 8",field="quantity")
  update <- edit(b,"quantity",replacement_quantity=5L)
  later <- update$changes$impact[-1L]
  stopifnot(length(later)==1L,later[[1]]$group_id==b$entity_id,
    endsWith(later[[1]]$metric,substr(pooled$event_id,1,8)),
    later[[1]]$previous==5L,later[[1]]$replacement==3L)
  commit(update)
  stopifnot(detail(pooled)$changes$sources[[2]]$remaining==3L)
  commit(edit(pooled,"source_quantities",replacement_quantities=rows(1L,3L)))
  stopifnot(qty(a$entity_id)==5L,qty(b$entity_id)==2L)
  reject(edit(a,"passage",clear_value=TRUE))
  before_b <- group(b$entity_id)
  pool_edit <- edit(a,"passage",replacement_passage=0L)
  stopifnot(length(pool_edit$warnings)==1L)
  commit(pool_edit)
  stopifnot(identical(group(b$entity_id),before_b),group(pooled$children[[1]]$group_id)$passage==1L,
    detail(pooled)$changes$destination_passage==1L)
  commit(edit(b,"passage",replacement_passage=4L))
  stopifnot(group(a$entity_id)$passage==0L,group(pooled$children[[1]]$group_id)$passage==5L,
    group(pooled$children[[2]]$group_id)$passage==5L,
    history_detail(pooled,b$entity_id)$changes$destination_passage==5L)
  reject(draft("passage",group_id=a$entity_id,occurred_at=at,harvested=1L,
    additional_pooled_sources=list(list(group_id=b$entity_id,harvested=1L)),outputs=list(output("Another pool"))),
    'Cannot pool "Pool A" and "Pool B"',"passage numbers differ (0 and 4)",field="additional_pooled_sources")
  single <- register("Single",1L)
  rename <- draft("split_group",group_id=single$entity_id,occurred_at=at,outputs=list(list(label="Only",quantity=1L)))
  stopifnot(is_rename_only(rename),rename$changes$remaining==1L,rename$changes$rename$replacement=="Only")
  reject(draft("split_group",group_id=single$entity_id,occurred_at=at,outputs=list(list(label="Only",quantity=2L))),
    'Split for "Single"',stamp,"1 vessel available","entered 2",field="outputs")
  frozen <- save("freeze",group_id=single$entity_id,quantity=1L,vials=1L,occurred_at=at)
  commit(edit(single,"quantity",replacement_quantity=2L))
  commit(edit(frozen,"vials",replacement_quantity=2L))
  stopifnot(qty(single$entity_id)==1L,
            detail(frozen)$changes$quantity_before==2L,detail(frozen)$changes$vials_frozen==2L)

  # A destination can inherit its parent's label with different casing.
  parent <- register("Α1",1L)
  transfer <- save("passage",group_id=parent$entity_id,occurred_at=at,harvested=1L,outputs=list(output("α1")))
  successor <- transfer$children[[1]]$group_id
  reject(edit(parent,"quantity",replacement_quantity=2L),"duplicate the active group label",field="quantity")
  stopifnot(qty(parent$entity_id)==0L,qty(successor)==1L,detail(transfer)$changes$sources[[1]]$remaining==0L)
  save("end",group_id=successor,occurred_at=at,quantity=1L)
  commit(edit(parent,"quantity",replacement_quantity=2L))
  stopifnot(qty(parent$entity_id)==1L,qty(successor)==0L)

  pending <- draft("register_group",label="Old",quantity=1L,cell_line_id=line,vessel_id=vessel)
  old <- draft("edit_cell_line",name="Stale",reference_id=line,reason="Check")
  save("edit_cell_line",reference_id=line,name="Revised",clone="Example clone",reason="Confirmed")
  reject(commit(old))
  reject(commit(pending))
  stopifnot(any(grepl("area source",draft("edit_vessel",reference_id=vessel,name="Plate",unit="plate",area_cm2=5)$warnings)))
  save("edit_vessel",reference_id=vessel,name="Plate",unit="plate",area_cm2=5,area_source="B",reason="Updated area")
  DBI::dbDisconnect(db)
  db <- open_database(path)
  stopifnot(group(left)$passage==12L,group(right)$passage==5L,is.null(group(unit)$passage))
  first_alloc <- detail(p)$changes$allocations[[1]]
  stopifnot(first_alloc$unit=="plate",first_alloc$vessel=="Plate",first_alloc$live_per_cm2==200,
     detail(child)$changes$quantity_unit=="plate",call("list_cultures")$cultures[[1]]$cell_line=="Revised",
     query(db,"SELECT count(*) AS n FROM reference_edits")$n==2L,
     query(db,"SELECT live_per_cm2 FROM allocations WHERE child_id=?",first)$live_per_cm2==200,
     !nrow(query(db,"PRAGMA foreign_key_check")),query(db,"PRAGMA integrity_check")[[1]]=="ok")

  # Track actual updates, including writes that leave a value unchanged.
  execute(db,"CREATE TEMP TABLE touched(kind TEXT)")
  execute(db,"CREATE TEMP TRIGGER track_density AFTER UPDATE ON allocations
    BEGIN INSERT INTO touched VALUES ('density'); END")
  execute(db,"CREATE TEMP TRIGGER track_details AFTER UPDATE ON event_details
    BEGIN INSERT INTO touched SELECT kind FROM events WHERE id=NEW.event_id; END")
  check_writes <- function(name,unit,area,expected) {
    execute(db,"DELETE FROM touched")
    save("edit_vessel",reference_id=vessel,name=name,unit=unit,area_cm2=area,area_source="C")
    stopifnot(setequal(query(db,"SELECT kind FROM touched")$kind,expected))
  }
  revision <- group(first)$revision
  check_writes("Plate","plate",5L,character())
  stopifnot(group(first)$revision==revision+1L,query(db,"SELECT count(*) AS n FROM reference_edits")$n==3L)
  check_writes("Renamed","plate",5L,"passage")
  check_writes("Renamed","dish",5L,c("passage","thaw"))
  check_writes("Renamed","dish",10L,c("passage","density"))

  # Only the change to suspension clears a stored density. Later changes to
  # the label and default volume belong in the group and passage detail.
  execute(db,"DELETE FROM touched")
  execute(db,"CREATE TEMP TRIGGER track_parents AFTER UPDATE OF parents ON suspensions
    BEGIN INSERT INTO touched VALUES ('parents'); END")
  allocation_writes <- function() query(db,"SELECT count(*) AS n FROM touched WHERE kind='density'")$n
  commit(edit(p,"destinations",destination_changes=list(list(group_id=next_id,culture_mode="suspension"))))
  stopifnot(allocation_writes()==1L,
    is.na(query(db,"SELECT live_per_cm2 FROM allocations WHERE child_id=?",next_id)$live_per_cm2))
  commit(edit(p,"destinations",destination_changes=list(list(group_id=next_id,label="Updated",volume_per_vessel_ml=3))))
  stopifnot(allocation_writes()==1L,group(next_id)$label=="Updated",
    detail(p)$changes$allocations[[2]]$volume_per_vessel_ml==3)
  commit(edit(p,"destination_quantities",replacement_quantities=rows(3L,1L)))
  stopifnot(allocation_writes()==2L,query(db,"SELECT quantity FROM allocations WHERE child_id=?",next_id)$quantity==1L,
    !nrow(query(db,"SELECT 1 FROM touched WHERE kind='parents'")))
  cat("PASS: inventory replay, pooled lineage, linked audit, stale reviews, reference edits and reopen.\n")
}
test_inventory_edits()
