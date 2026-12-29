source("src/load.R")
source("src/plan_record_ui.R")

test_plan_amounts <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  item <- function(id) plan_item(db,id)
  write <- function(...) plan_write(db,decode(json(list(...))))
  create <- function(kind,amounts,...) write(op="save",mode="new",rows=list(
    list(kind=kind,amounts=amounts,...)))$ids[[1]]
  reject <- function(expr,reason=NULL,field="amounts") {
    version <- plan_version(db)
    error <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(error,"cultr_error"),plan_version(db)==version)
    if (!is.null(reason)) stopifnot(grepl(reason,error$message),error$code=="VALIDATION_ERROR",error$field==field)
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
    list(mode="live_cells",dose=123456L,treatment="Test",ongoing=TRUE)))
  dest <- lapply(1:3,function(i) list(planned_label=paste("Future",i)))
  first <- create("passage",quantities,destinations=dest,group_id=groups[[1]])
  snapshot <- decode(json(plan_snapshot(db,"America/New_York")))
  stopifnot(identical(item(first)$amounts,quantities),
    identical(Filter(function(i)i$id==first,snapshot$items)[[1]]$amounts,quantities),
    snapshot$vessels[[1]]$id==vessel,snapshot$groups[[1]]$unit=="dish")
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
    is.null(item(first)$amounts),has_planned_entries(item(first)),is.null(entry$reason))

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
    split_group=list(quantity=2L),end=list(quantity=3L),
    freeze=list(quantity=2L,vials=4L,cells_per_vial=123456L),
    thaw=list(quantity=2L,vials=1L,vessel_id=vessel),
    register_group=list(quantity=2L,vessel_id=vessel,seed_live_per_unit=0L),
    harvest_cells=list(volume=1.5,volume_unit="mL"),
    harvest_supernatant=list(quantity=1L,volume=125L,volume_unit="uL"))
  for (kind in names(cases)) {
    values <- cases[[kind]]
    stopifnot(identical(item(create(kind,values))$amounts,values))
  }
  empty <- list(planned_label="")
  for (kind in plan_starts) {
    named <- list(planned_label=paste("Named",kind))
    stopifnot(!has_planned_entries(item(create(kind,NULL,destinations=list(empty)))),
              has_planned_entries(item(create(kind,NULL,destinations=list(named)))),
              has_planned_entries(item(create(kind,list(quantity=1L),destinations=list(empty)))))
  }
  stopifnot(has_planned_entries(item(create("passage",NULL,destinations=list(empty,empty)))))
  reject(create("unknown",list(quantity=1L)))
  reject(create("observe",list(sampled_quantity=3L)))
  old <- create("observe",NULL)
  execute(db,"UPDATE plan_items SET amounts_json=? WHERE id=?",json(list(sampled_quantity=3L)),old)
  # A pre-M25 observation count must not reach the form, MCP or Ask Cultr.
  args <- object(domain="plans",ids=list(old),fields=list("kind","amounts"))
  found <- dispatch_read_tool(db,"search_records",args)$records
  answer <- ai_tool_result(db,"search_records",args)
  stopifnot(is.null(item(old)$amounts),length(found)==1L,found[[1]]$kind=="observe",
            is.null(found[[1]]$amounts),identical(decode(answer$content)$records,found))
  edited <- item(old)[c("id","revision",plan_fields)]
  edited$notes <- "Updated note"
  write(op="save",mode="edit",rows=list(edited))
  stopifnot(item(old)$notes==edited$notes,is.null(item(old)$amounts))
  stopifnot(snapshot$kinds$split_group=="Split",identical(names(snapshot$kinds),names(plan_kinds)))
  for (mode in c("adherent","suspension")) {
    pending <- list(culture_mode=mode,seed_method="density")
    saved <- item(create("register_group",pending))$amounts
    stopifnot(saved$seed_method=="density",saved$culture_mode==mode)
  }
  reject(create("register_group",list(seed_method="density",seed_live_per_unit=1L)))
  density <- list(culture_mode="suspension",seed_live_per_ml=0)
  stopifnot(item(create("register_group",density))$amounts$seed_live_per_ml==0)
  reject(create("passage",list(outputs=list(list(culture_mode="suspension",mode="live_cells_cm2")))),field="mode")
  wells <- list(wells_per_vial=1.25,confluence_pct=0L)
  stopifnot(identical(item(create("freeze",wells))$amounts,wells),
            !has_planned_entries(item(create("passage",list(outputs=list(NULL))))))
  reject(create("task",list(quantity=1L),title="Test"))
  reject(create("feed",list(quantity=1L)))
  reject(create("freeze",list(quantity="1")))
  reject(create("freeze",list(quantity=1.5)))
  reject(create("freeze",list(vials=0L)))
  reject(create("freeze",list(wells_per_vial=1L)),"confluence.*0 to 100")
  reject(create("freeze",list(confluence_pct=0L)),"well equivalents per vial")
  reject(create("freeze",list(wells_per_vial=1L,confluence_pct=101L)))
  reject(create("freeze",c(wells,list(cells_per_vial=1L))))
  reject(create("harvest_cells",list(volume_unit="mL")))
  reject(create("harvest_cells",list(volume=1,volume_unit="unknown")))
  method_only <- item(create("passage",list(outputs=list(list(mode="ratio")))))
  stopifnot(method_only$amounts$outputs[[1]]$mode=="ratio",is.null(method_only$amounts$outputs[[1]]$dose),
    !nzchar(method_only$destinations[[1]]$label))
  reject(create("passage",list(outputs=list(list(dose=2)))),"seeding method.*destination 1")
  reject(create("passage",list(outputs=list(NULL,list(quantity=0L))),
                destinations=list(list(planned_label="A"),list(planned_label="B"))),"Destination 2","quantity")
  reject(create("passage",list(outputs=list(list(mode="unknown",dose=1)))))
  reject(create("passage",list(outputs=list(list(quantity=2L,extra=1L)))))
  reject(create("passage",list(outputs=list(list(vessel_id=new_id(db))))))
  reject(create("passage",list(outputs=list(list(quantity=2L),NULL))))
  # A retained tab can have a nonconsecutive ID. Unnamed rows use each
  # remaining tab once, after exact matches and named rows needing blanks.
  tabs <- plan_destination_tabs
  stopifnot(
    identical(tabs(c(1L,3L),c("X",""),"A"),3L),
    identical(tabs(1:2,c("X","Y"),"A"),NA_integer_),
    identical(tabs(1:3,c("X"," b "," "),c("","A","B")),c(1L,3L,2L)),
    identical(tabs(1:2,c("X",""),c("","","")),c(1L,2L,NA_integer_)),
    identical(tabs(1:50,paste0("X",1:50),"X50"),50L))
  reject(tabs(1:50,paste0("X",1:50),"A"),"50 destinations","Destination")
  stopifnot(change_version(db)==version,nrow(query(db,"PRAGMA foreign_key_check"))==0L)
  proposed <- list(treatment="Paired marker",ongoing=TRUE)
  treatment <- create("treat",proposed,group_id=groups[[1]])
  stopifnot(identical(item(treatment)$amounts,proposed))
  passage <- create("passage",list(outputs=list(NULL,proposed)),group_id=groups[[1]],
                    destinations=list(list(planned_label="Next A"),list(planned_label="Next B")))
  search <- function(term) dispatch_read_tool(db,"search_records",object(
    domain="plans",search=term,fields=list("id","treatment")))$records
  matches <- search("RED mark")
  stopifnot(setequal(vapply(matches,`[[`,"","id"),c(treatment,passage)),
            all(vapply(matches,`[[`,"","treatment")==proposed$treatment),
            !length(search("ongoing")))
  reject(create("treat",list(ongoing=TRUE),group_id=groups[[1]]),"Keep active")
  reject(create("passage",list(outputs=list(list(ongoing=TRUE))),group_id=groups[[1]]),"Keep active")
  cat("PASS: optional plan quantities, validation, routing, revision checks and audit.\n")
}

test_plan_amounts()
