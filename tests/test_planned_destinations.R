source("src/load.R")

test_planned_destinations <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  write <- function(mode,...) unlist(plan_write(db,list(op="save",mode=mode,rows=list(...)))$ids)
  item <- function(id) plan_item(db,id)
  row <- function(id) item(id)[c("id","revision",plan_fields)]
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  one <- list(planned_key="draft:history:one",planned_label="")
  two <- list(planned_key="draft:history:two",planned_label="")
  passage <- list(kind="passage",day="2026-01-02",destinations=list(one,two),
                  amounts=list(outputs=list(list(quantity=2L,mode="live_cells"),list(quantity=3L))))
  ids <- write("new",list(kind="observe",planned_key=two$planned_key),passage,c(list(kind="feed"),one))
  original <- item(ids[2])
  first <- original$destinations[[1]]$planned_id
  second <- original$destinations[[2]]$planned_id
  stopifnot(first!=second,item(ids[1])$planned_id==second,item(ids[3])$planned_id==first,
    planned_display(original$destinations[[2]])=="Destination 2",
    grepl("Destination 2 · Unassigned · 2026-01-02",item(ids[1])$group_label,fixed=TRUE),
    all(vapply(plan_snapshot(db,"UTC")$planned,function(g) !nzchar(g$label),TRUE)),
    !length(planned_label_keys(db)))
  copies <- write("duplicate",row(ids[1]),row(ids[2]),row(ids[3]))
  copied <- item(copies[2])
  stopifnot(copied$destinations[[1]]$planned_id!=first,copied$destinations[[2]]$planned_id!=second,
    item(copies[1])$planned_id==copied$destinations[[2]]$planned_id,
    item(copies[3])$planned_id==copied$destinations[[1]]$planned_id)

  # Editing only notes must preserve the existing destination rows.
  execute(db,"CREATE TEMP TRIGGER keep_destinations BEFORE DELETE ON plan_destinations
    BEGIN SELECT RAISE(ABORT,'unexpected destination rewrite'); END")
  edit <- row(ids[2])
  edit$notes <- "Check quantities"
  write("edit",edit)
  audit <- plan_log(db,ids[2])[[1]]
  stopifnot(identical(audit$before,original),audit$after$revision==original$revision+1L,
    identical(audit$after$notes,edit$notes),identical(audit$after$destinations,original$destinations))
  execute(db,"DROP TRIGGER keep_destinations")

  edit <- row(ids[2])
  edit$destinations <- rev(edit$destinations)
  edit$amounts$outputs <- rev(edit$amounts$outputs)
  edit$destinations[[1]]$planned_label <- "Proposal"
  edit$destinations[[2]]$planned_label <- " proposal "
  reject(write("edit",edit))
  stopifnot(!length(planned_label_keys(db)),item(ids[1])$revision==1L)
  edit$destinations[[2]]$planned_label <- ""
  write("edit",edit)
  revised <- item(ids[2])
  stopifnot(revised$destinations[[1]]$planned_id==second,revised$destinations[[1]]$label=="Proposal",
    revised$amounts$outputs[[1]]$quantity==3L,revised$amounts$outputs[[2]]$quantity==2L,
    item(ids[1])$planned_id==second,item(ids[1])$group_label=="Proposal",item(ids[1])$revision==2L,
    item(ids[3])$planned_id==first,grepl("Destination 2",item(ids[3])$group_label),
    !nzchar(item(copies[2])$destinations[[2]]$label),
    !nzchar(plan_log(db,ids[2])[[1]]$before$destinations[[2]]$label),
    identical(planned_label_keys(db),"proposal"))
  reject(write("edit",edit))
  reject(write("new",list(kind="task",title="Unavailable",planned_key="draft:missing")))
  # Named future targets can also be referenced before their defining item.
  passage$destinations[[2]]$planned_label <- "Future A"
  named <- write("new",list(kind="feed",planned_key=two$planned_key),passage)
  stopifnot(item(named[1])$group_label=="Future A",!nrow(query(db,"PRAGMA foreign_key_check")))
  cat("PASS: anonymous destinations, stable pending references, copying, naming, quantities and audit.\n")
}
test_planned_destinations()
