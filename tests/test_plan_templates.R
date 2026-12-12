source("src/load.R")

test_plan_templates <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  write <- function(...) plan_write(db,list(...),"America/New_York")
  schedule <- function(...) unlist(write(op="save",mode="new",rows=list(...))$ids)
  item <- function(id) plan_item(db,id)
  versions <- function(ids) stats::setNames(lapply(ids,function(id) item(id)$revision),ids)
  template <- function(name,ids)
    write(op="template_save",name=name,versions=versions(ids))$id
  reject <- function(expr) {
    v <- plan_template_version(db)
    stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"),
              identical(v,plan_template_version(db)))
  }
  ctx <- list(channel="shiny",client="Template test")
  preview <- function(...) dispatch_tool(db,"preview_operation",object(operation=list(...)),ctx)
  commit <- function(d,links=NULL) dispatch_tool(db,"commit_operation",
    object(draft_id=d$draft_id,request_id=new_id(db)),c(ctx,list(plan_links=links)))
  line <- commit(preview(kind="register_cell_line",name="Example"))$entity_id
  vessel <- commit(preview(kind="register_vessel",name="Example",unit="dish"))$entity_id
  source <- commit(preview(kind="register_group",label="Original",quantity=2L,
                           cell_line_id=line,vessel_id=vessel))$entity_id
  next_group <- list(planned_label="Future",planned_key="draft:1")
  ids <- schedule(
    list(kind="passage",day="2026-03-07",group_id=source,destinations=list(next_group)),
    c(list(kind="task",title="Check notes",notes="Review",time="12:10",day="2026-03-09"),next_group),
    list(kind="task",title="Undated"),
    list(kind="task",title="Other",day="2026-03-08",group_id=source))
  stale <- versions(ids)
  write(op="task",id=ids[4],revision=stale[[4]],checked=TRUE)
  stopifnot(!length(plan_templates(db)),plan_template_version(db)==0)
  reject(template("   ",ids))
  reject(template("Empty",character()))
  reject(write(op="template_save",name="Missing",versions=list(1)))
  reject(write(op="template_save",name="Stale",versions=stale))
  reject(write(op="template_save",name="Unknown",versions=stats::setNames(list(1),new_id(db))))

  initial <- lapply(ids,item)
  version <- plan_version(db)
  actual_version <- change_version(db)
  id <- template("  Weekly  ",rev(ids))
  reject(template("WEEKLY",ids))
  t <- plan_templates(db)[[1]]
  stopifnot(plan_template_version(db)==1,identical(id,t$id),t$name=="Weekly",
    identical(t$roles,list(list(key="A",destination=FALSE),list(key="B",destination=TRUE))),
    identical(lapply(t$rows,`[[`,"role"),list("A","A","B",NULL)),
    identical(lapply(t$rows,`[[`,"offset"),list(0L,1L,2L,NULL)),
    identical(t$rows[[1]]$destinations,list("B")),is.null(t$rows[[1]]$title),
    t$rows[[3]]$time=="12:10",t$rows[[3]]$notes=="Review",t$rows[[3]]$title=="Check notes",
    is.null(t$rows[[4]]$time),identical(lapply(ids,item),initial),
    identical(version,plan_version(db)),identical(actual_version,change_version(db)))
  snapshot <- query(db,"SELECT snapshot_json FROM plan_templates WHERE id=?",id)$snapshot_json
  stopifnot(!grepl("Original|Future|2026-|[a-f0-9]{32}|status|revision|completed_at",snapshot))

  # One audited assignment links the proposed destination to the actual
  # record despite the label change. Future template copies keep the role.
  d <- preview(kind="passage",group_id=source,harvested=1L,occurred_at="2026-03-07T15:00:00Z",
    outputs=list(list(label="Renamed",quantity=1L,vessel_id=vessel,mode="ratio",dose=10)))
  opts <- plan_link_preview(db,d,ids[1])
  input <- list(plan_link=ids[1])
  input[[paste0("plan_assign_",ids[1],"_",item(ids[2])$planned_id)]] <- "1"
  result <- commit(d,plan_link_inputs(opts,input))
  stopifnot(item(ids[2])$group_id==result$children[[1]]$group_id)
  template("With links",ids)
  saved <- plan_templates(db)
  stopifnot(identical(t,saved[[1]]),identical(t$roles,saved[[2]]$roles),
            identical(t$rows,saved[[2]]$rows))
  apply_template <- function(...) write(op="save",mode="new",template_id=id,rows=list(...))$ids[[1]]
  fresh <- apply_template(list(kind="task",title="Review"))
  stopifnot(item(fresh)$status=="pending",!item(fresh)$plan_id %in% item(ids[1])$plan_id,
            query(db,"SELECT action FROM plan_history WHERE item_id=?",fresh)$action=="Created from template Weekly")
  reject(apply_template(list(kind="task",title="Review",plan_id=item(fresh)$plan_id)))
  write(op="template_archive",id=id)
  reject(apply_template(list(kind="task",title="Review")))
  stopifnot(plan_template_version(db)==3,length(plan_templates(db))==1L,
    identical(plan_templates(db)[[1]],saved[[2]]))
  reject(write(op="template_archive",id=id))
  replacement <- template("Weekly",ids[3])
  single <- plan_templates(db)[[1]]
  stopifnot(id!=replacement,identical(single$roles,list()),length(single$rows)==1L,
            is.null(single$rows[[1]]$offset),is.null(single$rows[[1]]$role))

  # The first selected use can precede the destination definition. Preserve
  # identity across plans, even past the first 26 role keys.
  refs <- lapply(1:27,function(i) list(planned_label=paste("Draft",i)))
  many <- do.call(schedule,lapply(refs,function(g) c(list(kind="task",title="Review"),g)))
  extra <- schedule(list(kind="passage",group_id=source,
    destinations=list(list(planned_id=item(many[1])$planned_id))))
  template("Many",c(many,extra))
  roles <- plan_templates(db)[[1]]
  stopifnot(length(roles$roles)==28L,roles$roles[[1]]$destination,
    identical(vapply(roles$roles,`[[`,"","key"),c(LETTERS,"AA","AB")),
    identical(roles$rows[[28]]$destinations,list("A")))
  cat("PASS: named templates, role substitution, relative dates, archived names and stale selection checks.\n")
}
test_plan_templates()
