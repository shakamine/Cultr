source("src/load.R")

test_plan_amounts <- function() {
  # Existing plans migrate without rewriting the rows or old audit entries.
  old <- tempfile()
  dir.create(old)
  on.exit(unlink(old,recursive=TRUE))
  stopifnot(all(file.copy(list.files("migrations","^0(0[1-9]|1[0-2])_",full.names=TRUE),old)))
  db <- open_database(":memory:",old)
  on.exit(DBI::dbDisconnect(db),add=TRUE)
  plan <- new_plan(db,"Original")
  original <- new_id(db)
  execute(db,"INSERT INTO plan_items(id,plan_id,kind) VALUES (?,?,'freeze')",original,plan)
  migrate(db,"migrations")
  item <- function(id) plan_item(db,id)
  stopifnot(is.null(item(original)$amounts),item(original)$revision==1L)
  write <- function(...) plan_write(db,decode(json(list(...))))
  create <- function(kind,amounts,...) write(op="save",mode="new",rows=list(
    list(kind=kind,amounts=amounts,...)))$ids[[1]]
  reject <- function(expr) {
    version <- plan_version(db)
    stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"),plan_version(db)==version)
  }
  save <- function(...) {
    ctx <- list(channel="shiny",client="Test")
    draft <- dispatch_tool(db,"preview_operation",object(operation=list(...)),ctx)
    dispatch_tool(db,"commit_operation",object(draft_id=draft$draft_id,request_id=new_id(db)),ctx)$entity_id
  }
  line <- save(kind="register_cell_line",name="Example")
  vessel <- save(kind="register_vessel",name="Example",unit="dish")
  groups <- lapply(1:3,function(i) save(kind="register_group",label=paste("Original",i),
    quantity=1L,vessel_id=vessel,cell_line_id=line))
  version <- change_version(db)
  quantities <- list(harvested=2L,outputs=list(NULL,
    list(quantity=3L,vessel_id=vessel,mode="ratio",dose=2.5),
    list(mode="live_cells",dose=123456L)))
  dest <- lapply(1:3,function(i) list(planned_label=paste("Future",i)))
  first <- create("passage",quantities,destinations=dest,group_id=groups[[1]])
  snapshot <- decode(json(plan_snapshot(db,"America/New_York")))
  stopifnot(identical(item(first)$amounts,quantities),
    identical(Filter(function(i)i$id==first,snapshot$items)[[1]]$amounts,quantities),
    snapshot$vessels[[1]]$id==vessel,snapshot$groups[[1]]$unit=="dish")
  write(op="template_save",name="Template",versions=stats::setNames(list(1),first))
  stopifnot(identical(plan_templates(db)[[1]]$rows[[1]]$amounts,quantities))
  current <- item(first)[c("id","revision",plan_fields)]
  dupe <- write(op="save",mode="duplicate",rows=list(current))$ids[[1]]
  stopifnot(identical(item(dupe)$amounts,quantities))
  write(op="move",id=first,revision=1L,day="2026-01-02")
  reject(write(op="save",mode="edit",rows=list(current)))
  stopifnot(identical(item(first)$amounts,quantities))
  current$revision <- item(first)$revision
  current["amounts"] <- list(NULL)
  write(op="save",mode="edit",rows=list(current))
  entry <- plan_log(db,first)[[1]]
  stopifnot(identical(entry$before$amounts,quantities),is.null(entry$after$amounts),
    is.null(item(first)$amounts),is.null(entry$reason))

  # Moving and copying a pending follow-up preserves the proposed quantities.
  targets <- lapply(groups[2:3],function(id) list(group_id=id))
  change <- list(children=targets)
  branch <- list(operation=list(kind="split_group",group_id=groups[[1]]))
  route <- list(id=dupe,revision=1L,action="copy",targets=1:2)
  write_transaction(db,apply_plan_links(db,branch,change,list(routes=list(route))))
  new_id_for_copy <- query(db,"SELECT item_id FROM plan_history WHERE source_id=?",dupe)$item_id
  stopifnot(length(new_id_for_copy)==1L,identical(item(new_id_for_copy)$amounts,quantities),
            identical(item(dupe)$amounts,quantities))

  cases <- list(
    observe=list(sampled_quantity=3L),split_group=list(quantity=2L),end=list(quantity=3L),
    seed_more=list(outputs=list(list(quantity=2L))),
    freeze=list(quantity=2L,vials=4L,cells_per_vial=123456L),
    thaw=list(quantity=2L,vials=1L,vessel_id=vessel),
    register_group=list(quantity=2L,vessel_id=vessel,seed_live_per_unit=0L),
    harvest_cells=list(volume=1.5,volume_unit="mL"),
    harvest_supernatant=list(quantity=1L,volume=125L,volume_unit="uL"))
  for (kind in names(cases)) {
    values <- cases[[kind]]
    stopifnot(identical(item(create(kind,values))$amounts,values))
  }
  wells <- list(wells_per_vial=1.25,confluence_pct=0L)
  stopifnot(identical(item(create("freeze",wells))$amounts,wells),
            is.null(item(create("passage",list(outputs=list(NULL))))$amounts))
  reject(create("task",list(quantity=1L),title="Test"))
  reject(create("feed",list(quantity=1L)))
  reject(create("freeze",list(quantity="1")))
  reject(create("freeze",list(quantity=1.5)))
  reject(create("freeze",list(vials=0L)))
  reject(create("freeze",list(wells_per_vial=1L)))
  reject(create("freeze",list(wells_per_vial=1L,confluence_pct=101L)))
  reject(create("freeze",c(wells,list(cells_per_vial=1L))))
  reject(create("harvest_cells",list(volume_unit="mL")))
  reject(create("harvest_cells",list(volume=1,volume_unit="unknown")))
  reject(create("passage",list(outputs=list(list(mode="ratio")))))
  reject(create("passage",list(outputs=list(list(mode="unknown",dose=1)))))
  reject(create("passage",list(outputs=list(list(quantity=2L,extra=1L)))))
  reject(create("passage",list(outputs=list(list(vessel_id=new_id(db))))))
  reject(create("passage",list(outputs=list(list(quantity=2L),NULL))))
  stopifnot(change_version(db)==version,nrow(query(db,"PRAGMA foreign_key_check"))==0L)
  cat("PASS: optional plan quantities, validation, upgrade, templates, routing, revision checks and audit.\n")
}

test_plan_amounts()
