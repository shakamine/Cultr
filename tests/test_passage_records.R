source("src/load.R")

test_passage_records <- function() {
  root <- tempfile()
  dir.create(root)
  on.exit(unlink(root, recursive=TRUE))
  path <- file.path(root, "passages.sqlite")
  db <- open_database(path)
  on.exit(DBI::dbDisconnect(db), add=TRUE, after=FALSE)
  call <- function(name, ...) dispatch_tool(db, name, object(...), list(channel="mcp",client="Passage test"))
  draft <- function(op) call("preview_operation", operation=op)
  save <- function(d, key=new_id(db)) call("commit_operation", draft_id=d$draft_id, request_id=key)
  reject <- function(op, code) {
    err <- tryCatch(draft(op), cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"), err$code == code)
  }
  line <- save(draft(list(kind="register_cell_line",name="Fixture line")))$entity_id
  dish <- save(draft(list(kind="register_vessel",name="Fixture dish",unit="dish",area_cm2=55,area_source="Fixture")))$entity_id
  group <- function(label, n) save(draft(list(kind="register_group",label=label,cell_line_id=line,
    vessel_id=dish,quantity=n,passage=3L)))$entity_id
  at <- "2026-12-11T15:00:00Z"
  source <- group("Series A", 2L)
  output <- function(label, dose=5e5, mode="live_cells") list(label=label,vessel_id=dish,quantity=1L,mode=mode,dose=dose)
  pass <- function(id,n,destination,...) list(kind="passage",group_id=id,harvested=n,outputs=list(destination),occurred_at=at,...)
  initial <- save(draft(pass(source,1L,output("Earlier"),count_mode="live",concentration=1e6,volume_ml=5)), "initial-passage")
  DBI::dbDisconnect(db)
  db <- open_database(path)
  stopifnot(call("get_operation_result", request_id="initial-passage")$result$event_id == initial$event_id)
  other <- group("Other",2L)
  reject(pass(other,1L,output("Other")), "CONFLICT")
  reject(pass(source,1L,output("Other")), "CONFLICT")
  op <- pass(source,1L,output("Series A"))
  plan <- draft(op)
  stopifnot(length(plan$warnings)>0, is.null(plan$changes$allocated_ml))
  competing <- draft(op)
  execute(db,"CREATE TEMP TRIGGER fail_child BEFORE INSERT ON allocations BEGIN SELECT RAISE(ABORT,'fixture rollback'); END")
  stopifnot(inherits(try(save(plan,"full-passage"),silent=TRUE),"try-error"),
            group_snapshot(db,source)$status=="active", group_snapshot(db,source)$quantity==1L)
  execute(db,"DROP TRIGGER fail_child")
  result <- save(plan,"full-passage")
  stopifnot(identical(json(result),json(save(plan,"full-passage"))))
  conflict <- tryCatch(save(competing),cultr_error=identity)
  stopifnot(inherits(conflict,"cultr_error"), conflict$code=="CONFLICT")
  child <- result$children[[1]]$group_id
  stopifnot(child != source, group_snapshot(db,child)$passage==4, group_snapshot(db,source)$status=="ended",
            call("get_culture_history",group_id=child)$parents[[1]]$id==source)
  combined <- pass(child,1L,output("Series A"),count_mode="total",concentration=1e6,
    viability_pct=80,consumed_ml=0.0125)
  combined$outputs[[2]] <- output("From concentration",2e5)
  combined$outputs[[3]] <- output("Known fraction",2,"ratio")
  inferred <- draft(combined)
  stopifnot(inferred$changes$allocations[[2]]$ml_per_unit==0.25,is.null(inferred$changes$allocated_ml))
  combined$outputs[[4]] <- output("Excess known fraction",1,"ratio")
  warned <- function(op) {
    preview <- draft(op)
    stopifnot(!is.null(preview$changes$shortfall),preview$changes$shortfall %in% preview$warnings)
    preview
  }
  invisible(warned(combined))
  save(inferred)
  zero <- warned(pass(other,1L,output("Zero"),count_mode="live",concentration=0))
  stopifnot(is.null(zero$changes$allocations[[1]]$ml_per_unit))
  missing <- draft(pass(other,1L,output("Target only"),count_mode="live"))
  stopifnot(length(missing$warnings)>0L, is.null(missing$changes$measurement$counts))
  invisible(warned(pass(other,1L,output("No liquid"),volume_ml=1,consumed_ml=1)))
  shortage <- warned(pass(other,1L,output("Excess"),count_mode="live",concentration=1e6,volume_ml=0.1))
  invisible(warned(pass(other,1L,output("Too much sample"),volume_ml=1,consumed_ml=2)))
  duplicate <- pass(other,2L,output("Other"))
  duplicate$outputs[[2]] <- output("OTHER")
  reject(duplicate, "VALIDATION_ERROR")
  saved <- save(shortage)
  stopifnot(group_snapshot(db,other)$quantity==1L, read_detail(db,saved$event_id)$changes$allocated_ml==0.5)
  DBI::dbDisconnect(db)
  db <- open_database(path)
  ended <- call("list_cultures", status="ended", search="Series A")$cultures
  stopifnot(length(ended)==2L, query(db,"SELECT count(*) AS n FROM culture_groups WHERE label='Series A' AND status='active'")$n==1,
            is.na(query(db,"SELECT fraction_per_unit FROM allocations WHERE child_id=?",child)$fraction_per_unit),
            !nrow(query(db,"PRAGMA foreign_key_check")), query(db,"PRAGMA integrity_check")[[1]]=="ok")
  cat("PASS: durable receipts, named passage generations, target-only seeding and partial measurements.\n")
}
test_passage_records()
