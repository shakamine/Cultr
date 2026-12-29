source("src/load.R")

test_mcp_edits <- function() {
  db <- open_database(tempfile(fileext=".sqlite"))
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="MCP correction test")
  invoke <- function(name,...) dispatch_tool(db,name,decode(json(object(...))),ctx)
  preview <- function(kind,...) invoke("preview_operation",operation=list(kind=kind,...))
  commit <- function(p) invoke("commit_operation",draft_id=p$draft_id,request_id=new_id(db))
  save <- function(...) commit(preview(...))
  edit <- function(e,field,...) preview("correct",group_id=e$entity_id,event_id=e$event_id,field=field,...)
  group <- function(e) group_snapshot(db,e$entity_id)
  detail <- function(e) read_detail(db,e$event_id)
  reject <- function(expr,code=c("VALIDATION_ERROR","CONFLICT")) {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),err$code %in% code)
    err$message
  }
  day <- "2026-04-01"
  line <- save("register_cell_line",name="One")$entity_id
  other <- save("register_cell_line",name="Two")$entity_id
  vessel <- save("register_vessel",unit="dish",name="Original")$entity_id
  changed <- save("register_vessel",unit="plate",name="Second")$entity_id
  root <- save("register_group",cell_line_id=line,vessel_id=vessel,label="A",quantity=5L,started_on=day)
  external <- save("thaw",cell_line_id=line,vessel_id=vessel,label="B",quantity=1L,vials=1L,occurred_at=day)
  for (e in list(root,external)) {
    name <- paste0(group(e)$label,"1")
    p <- edit(e,"group_label",replacement_text=name)
    stopifnot(is.null(p$edit),group(e)$label==p$changes$previous)
    commit(p)
    commit(edit(e,"vessel_id",replacement_id=changed))
    commit(edit(e,"cell_line_id",replacement_id=other))
    commit(edit(e,"initial_treatment",replacement_text="Recorded"))
    stopifnot(group(e)$label==name,group(e)$vessel_id==changed,
              group(e)$cell_line_id==other,group(e)$treatment=="Recorded")
    commit(edit(e,"initial_treatment",clear_value=TRUE))
    stopifnot(is.null(group(e)$treatment))
  }
  reject(edit(root,"group_label",replacement_text="B1"))
  reject(edit(root,"group_label",clear_value=TRUE))
  reject(edit(root,"cells_per_vial",replacement_value=1))
  reject(edit(root,"vessel_id",replacement_id=vessel,replacement_text="extra"))
  reject(edit(external,"measurement",replacement_measurement=object()))
  reject(edit(external,"measurement",replacement_measurement=list(concentration=100)))
  commit(edit(root,"seed_live_per_unit",replacement_value=0))
  commit(edit(external,"cells_per_vial",replacement_value=0))
  stopifnot(identical(detail(root)$seed_live_per_unit,0L),detail(external)$changes$cells_per_vial==0,
            detail(external)$operation$cell_line_id==other,detail(external)$operation$vessel_id==changed)
  commit(edit(root,"seed_live_per_unit",clear_value=TRUE))
  commit(edit(external,"cells_per_vial",clear_value=TRUE))
  stopifnot(is.null(detail(root)$seed_live_per_unit),is.null(detail(external)$operation$cells_per_vial))

  stock <- save("freeze",group_id=root$entity_id,occurred_at=day,quantity=1L,vials=2L)
  managed <- save("thaw",stock_id=stock$stock_id,occurred_at=day,label="C",vessel_id=vessel,quantity=1L,vials=1L)
  reject(edit(managed,"cell_line_id",replacement_id=line))
  reject(edit(root,"cell_line_id",replacement_id=line))
  branch <- save("passage",group_id=root$entity_id,occurred_at=day,harvested=1L,volume_ml=2,consumed_ml=0.01,
                 outputs=list(list(label="D",quantity=1L,vessel_id=vessel,mode="ratio",dose=2)))
  reading <- list(count_mode="live",concentration=100L,volume_ml=2L)
  for (e in list(stock,managed,external,branch)) {
    before <- detail(e)
    p <- edit(e,"measurement",replacement_measurement=reading)
    stopifnot(identical(detail(e),before),p$changes$field=="measurement")
    stopifnot(p$changes$measurement$counts$live_cells==200)
    commit(p)
    missing <- edit(e,"measurement",replacement_measurement=list(count_mode="live"))
    stopifnot(any(grepl("counter reading",unlist(missing$warnings))))
    current <- detail(e)
    stopifnot(current$changes$measurement$counts$live_cells==200,is.null(current$operation$consumed_ml))
    if (e$kind=="passage") stopifnot(current$changes$allocations[[1]]$live_per_unit==100)
    reject(edit(e,"measurement",replacement_measurement=reading))
    commit(edit(e,"measurement",clear_value=TRUE))
    stopifnot(!length(measurement_input(detail(e)$operation)),is.null(detail(e)$changes$measurement$counts))
  }
  reject(edit(stock,"freeze",replacement_freeze=list(vials=1)))
  p <- edit(branch,"freeze",replacement_freeze=list(vials=2L,label="Combined"))
  stopifnot(is.null(detail(branch)$stock_id))
  saved <- commit(p)
  id <- detail(branch)$stock_id
  stopifnot(identical(id,saved$stock_id))
  commit(edit(branch,"freeze",replacement_freeze=list(vials=3L,label="Revised")))
  stopifnot(detail(branch)$stock_id==id,detail(branch)$operation$freeze$label=="Revised")
  commit(edit(branch,"freeze",clear_value=TRUE))
  stopifnot(is.null(detail(branch)$stock_id),!nrow(query(db,"SELECT 1 FROM frozen_stocks WHERE id=?",id)))
  commit(edit(branch,"freeze",replacement_freeze=list(vials=1L)))
  save("thaw",stock_id=detail(branch)$stock_id,occurred_at=day,label="E",vessel_id=vessel,quantity=1L,vials=1L)
  reject(edit(branch,"freeze",clear_value=TRUE))
  stopifnot(group(root)$quantity==3L)

  # Only the schedule changes between preview and save, including an edit
  # that restores the same text but advances the item revision.
  plan <- new_plan(db,"Work")
  add <- function(id) plan_insert(db,list(plan_id=plan,group_id=id,kind="observe",day=day))
  partial <- save("end",group_id=root$entity_id,occurred_at=day,quantity=1L)
  close_all <- function(event) edit(event,"quantity",replacement_quantity=3L)
  stale <- close_all(partial)
  id <- add(root$entity_id)
  reject(commit(stale),"CONFLICT")
  p <- close_all(partial)
  pending <- p$changes$pending_items
  stopifnot(length(pending)==1L,identical(pending[[1]]$id,id),pending[[1]]$revision==1L,
            any(grepl("need review",unlist(p$warnings))),!plan_item(db,id)$needs_review)
  plan_change(db,id,1L,list(notes="Edited"),"Edited")
  plan_change(db,id,2L,list(notes=NULL),"Edited")
  reject(commit(p),"CONFLICT")
  stopifnot(group(root)$quantity==2L,!plan_item(db,id)$needs_review)
  p <- close_all(partial)
  unrelated <- add(external$entity_id)
  saved <- commit(p)
  stopifnot(group(root)$status=="ended",plan_item(db,id)$needs_review==1L,
            !plan_item(db,unrelated)$needs_review,is.null(detail(saved)$changes$pending_items))

  # The same 100-item limit covers single-field and destination edits,
  # including canceled assignments on a withdrawn destination.
  owner <- save("register_group",cell_line_id=line,vessel_id=vessel,label="Source",quantity=6L)
  split <- save("split_group",group_id=owner$entity_id,occurred_at=day,
    outputs=lapply(c("Left","Middle","Right"),function(label) list(label=label,quantity=1L)))
  partial <- save("end",group_id=owner$entity_id,occurred_at=day,quantity=1L)
  left <- split$children[[1]]$group_id
  replace_branch <- function() edit(split,"destinations",destination_changes=list(
    list(group_id=left,remove=TRUE),list(group_id=split$children[[2]]$group_id,quantity=4L)))
  ids <- write_transaction(db,replicate(100,add(owner$entity_id)))
  stopifnot(length(close_all(partial)$changes$pending_items)==100L)
  stale <- replace_branch()
  canceled <- add(left)
  plan_write(db,list(op="cancel",id=canceled,revision=1L))
  reject(commit(stale),"CONFLICT")
  stopifnot(grepl("101 items",reject(replace_branch())),plan_item(db,canceled)$group_id==left)
  extra <- add(owner$entity_id)
  stopifnot(grepl("101 items",reject(close_all(partial))))
  for (i in c(extra,ids[1])) plan_write(db,list(op="cancel",id=i,revision=1L))
  p <- replace_branch()
  stopifnot(length(p$changes$pending_items)==99L,identical(p$changes$canceled_items,list(plan_item(db,canceled))),
            any(grepl("unassigned",unlist(p$warnings))))
  commit(p)
  stopifnot(is.null(plan_item(db,canceled)$group_id),plan_item(db,ids[2])$needs_review==1L)
}

test_mcp_edits()
cat("PASS: MCP group properties, measurements, stock edits and schedule impacts.\n")
