source("src/load.R")

test_plan_shift <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  zone <- "America/New_York"
  write <- function(...) plan_write(db,list(...),zone)
  create <- function(...,name=NULL) unlist(write(op="save",mode="new",rows=list(...),name=name)$ids)
  task <- function(title,day=NULL,time=NULL,...) list(kind="task",title=title,day=day,time=time,...)
  item <- function(id) plan_item(db,id)
  request <- function(id,days=1L) list(id=id,revision=item(id)$revision,days=days)
  preview <- function(a) plan_shift_preview(db,a,zone)
  confirm <- function(a,entries=preview(a)$entries) {
    a$op <- "shift"
    a$versions <- setNames(lapply(entries,`[[`,"revision"),vapply(entries,`[[`,"","id"))
    a$reason <- "Updated schedule"
    a
  }
  state <- function() list(items=DBI::dbReadTable(db,"plan_items"),version=plan_version(db))
  reject <- function(expr) {
    before <- state()
    stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"),identical(state(),before))
  }

  # A timed anchor includes ties and later dates in its own plan only.
  day <- "2026-03-07"
  ids <- create(task("Earlier","2026-03-06"),task("Untimed",day),task("Morning",day,"10:59"),
    task("Anchor",day,"11:00",planned_label="A",notes="Keep notes"),task("Tie",day,"11:00"),
    list(kind="observe",day=day,time="17:00",planned_label="B"),
    task("Later","2026-03-09"),task("Done","2026-03-10"),task("Canceled","2026-03-10"),
    task("Undated"),name="Schedule")
  other <- create(task("Separate","2026-03-12"),name="Schedule")
  write(op="task",id=ids[8],revision=1L,checked=TRUE)
  write(op="cancel",id=ids[9],revision=1L)
  anchor <- ids[4]
  original <- state()
  outside <- c(ids[c(1:3,8:10)],other)
  unchanged <- lapply(outside,item)
  a <- request(anchor)
  p <- preview(a)
  stopifnot(identical(state(),original),p$plan_name=="Schedule",p$days==1L,
    identical(vapply(p$entries,`[[`,"","id"),ids[4:7]),p$entries[[3]]$title=="Observation",
    p$entries[[1]]$new_day=="2026-03-08",p$entries[[1]]$time=="11:00",
    p$entries[[4]]$new_day=="2026-03-10",is.null(p$entries[[4]]$time),
    identical(vapply(preview(request(ids[2]))$entries,`[[`,"","id"),ids[2:7]))
  for (id in ids[8:10]) reject(preview(request(id)))
  for (n in list(NULL,0L,-1L,1.5,"1",TRUE,NA_real_,Inf,c(1L,2L),1e20)) reject(preview(request(anchor,n)))
  reject(plan_write(db,c(a,list(op="shift")),zone))
  commit <- confirm(a,p$entries)
  before <- item(anchor)
  untitled <- item(ids[6])
  actual_version <- change_version(db)
  # The locked batch supplies each original. Only the audit rereads each saved row.
  tracked <- new.env(parent=environment(plan_write))
  sys.source("src/load.R",envir=tracked)
  reads <- integer()
  tracked$plan_item <- function(db,id) {
    row <- plan_item(db,id)
    reads <<- c(reads,row$revision)
    row
  }
  result <- tracked$plan_write(db,decode(json(commit)),zone)
  stopifnot(identical(reads,rep(2L,4L)))
  entry <- plan_log(db,anchor)[[1]]
  stopifnot(result$count==4L,identical(lapply(outside,item),unchanged),change_version(db)==actual_version,
    plan_version(db)==original$version+4L,entry$action=="Postponed by 1 day",entry$reason==commit$reason,
    entry$before$day==day,entry$after$day=="2026-03-08",entry$after$time=="11:00",
    is.null(untitled$title),identical(plan_log(db,ids[6])[[1]]$before,untitled),
    item(anchor)$planned_id==before$planned_id,item(anchor)$notes==before$notes,
    item(ids[7])$day=="2026-03-10",is.null(item(ids[7])$time))
  reject(plan_write(db,commit,zone))

  # Detect revision changes and changes to membership, including inserted items.
  stale <- confirm(request(anchor,2L))
  write(op="move",id=ids[7],revision=item(ids[7])$revision,day="2026-03-11")
  reject(plan_write(db,stale,zone))
  stale <- confirm(request(anchor,2L))
  create(task("New","2026-03-15",plan_id=p$plan_id))
  reject(plan_write(db,stale,zone))
  stale <- confirm(request(anchor,2L))
  write(op="cancel",id=ids[7],revision=item(ids[7])$revision)
  reject(plan_write(db,stale,zone))

  # Reject nonexistent wall times and dates beyond the supported year.
  missing <- create(task("Spring",day,"02:15"))
  reject(preview(request(missing)))
  last <- create(task("Last","9999-12-31"))
  reject(preview(request(last)))
  pair <- create(task("First","2028-02-28"),task("Second","2028-12-31"))
  batch <- confirm(request(pair[1],2L))
  # A database failure on the second write rolls back the first and its audit.
  execute(db,"CREATE TEMP TRIGGER fail_second BEFORE UPDATE ON plan_items
    WHEN OLD.title='Second' BEGIN SELECT RAISE(ABORT,'test failure'); END")
  original <- state()
  failure <- tryCatch(plan_write(db,batch,zone),error=identity)
  stopifnot(inherits(failure,"error"),grepl("test failure",conditionMessage(failure)),identical(state(),original))
  execute(db,"DROP TRIGGER fail_second")
  stopifnot(plan_write(db,batch,zone)$count==2L,item(pair[1])$day=="2028-03-01",
    item(pair[2])$day=="2029-01-02",nrow(query(db,"PRAGMA foreign_key_check"))==0L)
  cat("PASS: postponement preview, time cutoffs, calendar days, stale batches, audit and rollback.\n")
}

test_plan_shift()
