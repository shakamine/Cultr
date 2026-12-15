source("src/load.R")

test_external_thaw <- function() {
  path <- tempfile(fileext = ".sqlite")
  db <- open_database(path)
  on.exit({DBI::dbDisconnect(db); unlink(c(path, paste0(path, c("-wal","-shm"))))})
  call <- function(tool, ...) dispatch_tool(db, tool, object(...), list(channel="mcp", client="External thaw test"))
  preview <- function(kind, ...) call("preview_operation", operation=list(kind=kind, ...))
  commit <- function(d, key=new_id(db)) call("commit_operation", draft_id=d$draft_id, request_id=key)
  line <- commit(preview("register_cell_line", name="Fixture line"))$entity_id
  dish <- commit(preview("register_vessel", name="Fixture dish", unit="dish"))$entity_id
  at <- "2026-12-11T15:15:00Z"
  op <- list(kind="thaw", external_source="Incoming lot B", cell_line_id=line, vials=2L,
             label="Direct thaw", vessel_id=dish, quantity=3L, occurred_at=at)
  d <- call("preview_operation", operation=op)
  result <- commit(d, "external-thaw")
  stopifnot(identical(result, commit(d, "external-thaw")), is.null(result$stock_id))
  DBI::dbDisconnect(db)
  db <- open_database(path)
  r <- call("list_cultures")$cultures[[1]]
  h <- call("get_culture_history", group_id=result$entity_id)
  ev <- h$events[[1]]
  stopifnot(r$label == op$label, r$quantity == 3, r$started_at == at, is.null(r$passage),
            !length(h$parents), length(h$events) == 1, ev$kind == "thaw",
            ev$details$changes$source_type == "external", ev$details$changes$source == op$external_source,
            ev$details$changes$vials_used == 2, is.null(ev$details$changes$vials_after),
            query(db,"SELECT count(*) AS n FROM thaw_draws")$n == 0,
            !length(call("get_reference_data")$frozen_stocks))
  other <- modifyList(op, list(label="Another thaw", passage=4L))
  id <- commit(call("preview_operation", operation=other))$entity_id
  stopifnot(group_snapshot(db,id)$passage == 4L)
  other$label <- "Invalid thaw"
  reject <- function(operation) {
    err <- tryCatch(call("preview_operation", operation=operation), cultr_error=identity)
    stopifnot(inherits(err, "cultr_error"), err$code == "VALIDATION_ERROR")
  }
  reject(modifyList(other, list(cell_line_id=NULL)))
  reject(modifyList(other, list(cells_per_vial=-1)))
  reject(modifyList(other, list(concentration=120)))
  reject(modifyList(other, list(count_mode="total",viability_pct=101)))
  reject(modifyList(other, list(count_mode="live",volume_ml=0)))
  unknown <- call("preview_operation",operation=modifyList(other, list(external_source=NULL)))
  stopifnot(!length(unknown$warnings))
  reject(modifyList(other, list(stock_id=new_id(db))))
  reject(modifyList(other, list(cell_line_id=new_id(db))))
  stock <- commit(preview("freeze", group_id=id, occurred_at=at, quantity=1L, vials=2L,
                          storage_location="Box", label="Managed lot"))$stock_id
  managed <- modifyList(other,list(external_source=NULL,cell_line_id=NULL,passage=NULL,stock_id=stock,vials=1L))
  reject(modifyList(managed,list(passage=0L)))
  reject(modifyList(managed,list(cell_line_id=line)))
  stopifnot(call("get_reference_data")$frozen_stocks[[1]]$remaining_vials == 2)

  # A Thaw rename must respect the same reservations as a new Thaw, even
  # if a plan is added after the operator opened the edit preview.
  ctx <- list(channel="shiny",client="Thaw label test")
  g <- group_snapshot(db,result$entity_id)
  form <- list(kind="correct",group=g,event_id=result$event_id,version=change_version(db),
               target=edit_target(db,result$event_id,g))
  rename <- list(birth=list(group_label="h01"))
  review_edit(db,form,rename)
  item <- plan_write(db,list(op="save",mode="new",rows=list(list(kind="passage",group_id=id,
    destinations=list(list(planned_label="H01"))))))$ids[[1]]
  reserved <- function(expr) {
    e <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(e,"cultr_error"),grepl("reserved for a planned group",e$message,fixed=TRUE))
  }
  reserved(call("preview_operation",operation=modifyList(managed,list(label="h01"))))
  reserved(review_edit(db,form,rename))
  reserved(commit_edit(db,form,rename,ctx))
  stopifnot(group_snapshot(db,g$id)$label==g$label,!length(record_changes(db,result$event_id)))
  plan_write(db,list(op="cancel",id=item,revision=1L))
  commit_edit(db,form,rename,ctx)
  stopifnot(group_snapshot(db,g$id)$label=="h01")
  cat("PASS: external thaw provenance, unknown/reported passage, isolated stock ledger and durable replay.\n")
}
test_external_thaw()
