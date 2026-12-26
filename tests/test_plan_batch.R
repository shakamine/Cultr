source("src/load.R")

test_plan_batch <- function() {
  path <- tempfile(fileext=".sqlite")
  db <- open_database(path)
  observer <- open_database(path)
  on.exit({
    DBI::dbDisconnect(observer)
    DBI::dbDisconnect(db)
    unlink(path)
  })
  create <- function(...,name=NULL) unlist(plan_write(db,list(op="save",mode="new",rows=list(...),name=name))$ids)
  item <- function(id) plan_item(db,id)
  versions <- function(ids) setNames(lapply(ids,function(id) item(id)$revision),ids)
  batch <- function(ids,action="cancel",...) list(op="batch",action=action,versions=versions(ids),...)
  state <- function() list(items=query(db,"SELECT * FROM plan_items"),version=plan_version(db),
                           external=query(observer,"PRAGMA data_version"))
  review <- function(a) {
    old <- state()
    p <- with_preview(db,plan_batch(db,a,preview=TRUE))
    stopifnot(identical(old,state()))
    p
  }
  preview <- function(a) vapply(review(a)$related,`[[`,"","id")
  reject <- function(a,reason=NULL) {
    old <- state()
    error <- tryCatch(plan_write(db,a),cultr_error=identity)
    stopifnot(inherits(error,"cultr_error"),identical(old,state()))
    if (!is.null(reason)) stopifnot(grepl(reason,error$message,fixed=TRUE))
  }
  start <- function(name,day,...) list(kind="passage",day=day,...,
    destinations=list(list(planned_label=name)))
  task <- function(title) list(kind="task",title=title)
  a <- create(start("Alpha","2026-12-01"),task("Open"),task("Done"),task("Canceled"),name="Week")
  plan_write(db,list(op="task",id=a[3],revision=1L,checked=TRUE))
  plan_write(db,list(op="cancel",id=a[4],revision=1L))
  plan <- item(a[1])$plan_id
  alpha <- item(a[1])$destinations[[1]]$planned_id
  b <- create(start("Beta","2026-12-02",planned_id=alpha),name="Week")
  beta <- item(b)$destinations[[1]]$planned_id
  obs <- create(list(kind="observe",planned_id=beta,day="2026-12-03"))
  result <- dispatch_tool(db,"search_records",list(domain="plans",ids=list(b),
    fields=list("planned_id","planned_outputs","amounts")),
    list(channel="mcp",client="Plan test"))$records[[1]]
  stopifnot(result$planned_id==alpha,result$planned_outputs[[1]]$planned_id==beta,
            result$planned_outputs[[1]]$label=="Beta",
            !"planned_outputs" %in% names(search_records(db,list(domain="plans"))$records[[1]]))
  # The linked schedule above must not trigger writes in an unrelated preview.
  separate <- create(list(kind="task",title="Separate",day="2026-12-01"))
  execute(db,"PRAGMA query_only=ON")
  independent <- plan_shift_preview(db,list(id=separate,days=1L,revision=1L),"UTC")
  execute(db,"PRAGMA query_only=OFF")
  stopifnot(independent$entries[[1]]$new_day=="2026-12-02",!length(independent$conflicts))
  old <- state()
  shift <- list(op="shift",id=a[1],days=2L,revision=1L,versions=versions(a[1]))
  conflicts <- plan_shift_preview(db,shift,"UTC")$conflicts
  stopifnot(length(conflicts)==1L,conflicts[[1]]$id==b,conflicts[[1]]$start=="2026-12-03",
            conflicts[[1]]$plan_id==item(b)$plan_id,identical(old,state()))
  reject(shift)
  shift$days <- 1L
  stopifnot(!length(plan_shift_preview(db,shift,"UTC")$conflicts),identical(old,state()))
  old <- lapply(a[3:4],item)
  reject(batch(a[1],plan_id=plan))
  reject(batch(a))
  req <- batch(a[1:2],plan_id=plan,reason="Change of plans")
  stopifnot(identical(preview(req),c(b,obs)))
  reject(req)
  req$related <- versions(c(b,obs))
  plan_write(db,list(op="move",id=obs,revision=1L,day="2026-12-04"))
  reject(req)
  req$related <- versions(c(b,obs))
  undo <- plan_write(db,req)
  stopifnot(!length(planned_label_keys(db)),length(undo$versions)==4L,
            identical(old,lapply(a[3:4],item)),plan_log(db,b)[[1]]$reason==req$reason)
  # A copy of just the follow-up cannot re-open a canceled output. Copying
  # start and follow-up together creates a fresh independent pair.
  row <- function(id) item(id)[c("id","revision",plan_fields)]
  reject(list(op="save",mode="duplicate",rows=list(row(obs))),"no active start")
  reject(list(op="save",mode="new",rows=list(list(kind="feed",planned_id=beta))),"no active start")
  copy <- plan_write(db,list(op="save",mode="duplicate",rows=lapply(c(obs,b,a[1]),row)))$ids
  stopifnot(item(copy[[1]])$planned_id==item(copy[[2]])$destinations[[1]]$planned_id,
            item(copy[[1]])$planned_id!=beta)
  reject(batch(obs,"restore"))
  stopifnot(identical(preview(batch(obs,"restore")),c(b,a[1])))
  plan_write(db,list(op="batch",action="restore",versions=undo$versions))
  stopifnot(identical(old,lapply(a[3:4],item)),item(obs)$status=="pending")
  req <- batch(c(b,a[1],obs))
  stopifnot(!length(preview(req)))
  plan_write(db,req)
  reject(list(op="batch",action="restore",versions=undo$versions))
  plan_write(db,batch(obs,"restore",related=versions(c(a[1],b))))
  plan_write(db,batch(c(a[1],b,obs)))
  create(start("Beta","2026-12-10"))
  reject(batch(c(a[1],b,obs),"restore"))
  # A later alternative start only protects follow-ups on or after that date.
  shared <- list(planned_key="draft:shared",planned_label="Shared")
  other <- create(list(kind="thaw",destinations=list(shared),day="2026-12-01"),
                  list(kind="thaw",destinations=list(shared),day="2026-12-08"),
                  list(kind="observe",planned_key=shared$planned_key,day="2026-12-04"),
                  list(kind="observe",planned_key=shared$planned_key,day="2026-12-09"))
  stopifnot(identical(preview(batch(other[1])),other[3]),!length(preview(batch(other[2]))))
  plan_write(db,batch(other[1],related=versions(other[3])))
  stopifnot(identical(preview(batch(other[3],"restore")),other[1]))
  plan_write(db,batch(other[3],"restore",related=versions(other[1])))
  stopifnot(all(vapply(other,function(id) item(id)$status=="pending",TRUE)))
  # The display name of a shared unnamed group follows the first active
  # start. Neither the preview nor the audit should show intermediate names.
  blank <- list(planned_key="draft:blank",planned_label="")
  pair <- create(list(kind="thaw",day="2026-12-01",destinations=list(blank)),
                 list(kind="thaw",day="2026-12-10",destinations=list(blank)),
                 list(kind="feed",day="2026-12-02",planned_key=blank$planned_key))
  feed <- pair[3]
  original <- item(feed)
  stopifnot(original$group_label=="Thaw · 2026-12-01",
            identical(review(batch(pair[1]))$related[[1]],original))
  plan_write(db,batch(pair[1],related=versions(feed)))
  canceled <- item(feed)
  log <- plan_log(db,feed)[[1]]
  stopifnot(canceled$group_label=="Thaw · 2026-12-10",
            log$before$group_label==original$group_label,log$after$group_label==canceled$group_label)
  plan_write(db,batch(feed,"restore",related=versions(pair[1])))
  log <- plan_log(db,feed)[[1]]
  stopifnot(item(feed)$group_label==original$group_label,
            log$before$group_label==canceled$group_label,log$after$group_label==original$group_label)
  # Older clients allowed a follow-up on an output whose start was canceled.
  # Undo cannot restore that start without a separate confirmation.
  past <- create(start("Legacy","2026-12-01"))
  output <- item(past)$destinations[[1]]$planned_id
  plan_write(db,batch(past))
  legacy <- plan_insert(db,list(plan_id=item(past)$plan_id,kind="observe",
                                day="2026-12-02",planned_id=output))
  request <- batch(legacy)
  warning <- review(request)$undo_warning
  stopifnot(isTRUE(grepl("start",warning)),is.null(review(batch(separate))$undo_warning))
  reject(request)
  request$undo_warning <- warning
  plan_write(db,request)
  stopifnot(item(past)$status=="canceled",identical(preview(batch(legacy,"restore")),past))
  plan_write(db,batch(legacy,"restore",related=versions(past)))
  stopifnot(item(legacy)$status=="pending",item(past)$status=="pending",
            is.null(review(batch(past))$undo_warning))
  # Restore the unique timely start, even if another start exists on that day.
  timed <- list(planned_key="draft:timed",planned_label="Timed")
  at <- function(clock) list(kind="thaw",day="2026-12-09",time=clock,destinations=list(timed))
  same <- create(at("13:00"),at("09:00"),list(kind="feed",day="2026-12-09",
                 time="10:00",planned_key=timed$planned_key),list(kind="observe",planned_key=timed$planned_key))
  plan_write(db,batch(same))
  stopifnot(identical(preview(batch(same[3:4],"restore")),same[2]))
  reject(batch(same[4],"restore"),"Several canceled starts")
  plan_write(db,batch(same[1],"restore"))
  stopifnot(identical(preview(batch(same[3],"restore")),same[2]))
  # The first scheduled target wins, counting the same ID only once.
  targets <- lapply(1:3,function(n) list(planned_key=paste0("draft:",n),planned_label=paste0("H2",n)))
  entry <- function(n,day) c(list(kind="observe",day=day),targets[[n]])
  named <- function() create(entry(2,"2026-12-25"),entry(1,"2026-12-21"),entry(3,NULL),entry(2,"2026-12-26"))
  first <- named()
  label <- "12/21 H21(+2)"
  stopifnot(item(first[1])$plan_name==label,plan_log(db,first[1])[[1]]$after$plan_name==label)
  plan_write(db,list(op="move",id=first[2],revision=1L,day="2026-12-20"))
  stopifnot(item(first[1])$plan_name==label)
  again <- lapply(first,function(id) item(id)[c("kind","day","planned_id")])
  again[[2]]$day <- "2026-12-21"
  another <- function() unlist(plan_write(db,list(op="save",mode="new",rows=again))$ids)
  stopifnot(item(another()[1])$plan_name==paste0(label,"-2"),item(another()[1])$plan_name==paste0(label,"-3"))
  undated <- create(list(kind="register_group",destinations=list(list(planned_label="Future"))))
  stopifnot(item(undated)$plan_name=="Date open Future")
  target <- item(undated)$plan_id
  append <- list(op="save",mode="new",append_to=target,rows=list(task("Late addition")))
  added <- plan_write(db,append)$ids[[1]]
  stopifnot(item(added)$plan_id==target)
  from <- item(first[1])
  moved <- plan_write(db,batch(c(first[1:2],added),"transfer",target=target))
  to <- item(first[1])
  stopifnot(moved$count==2L,to$plan_id==target,to$planned_id==from$planned_id,
            to$day==from$day,plan_log(db,to$id)[[1]]$before$plan_id==from$plan_id)
  reject(batch(a[3],"transfer",target=target))
  plan_write(db,batch(c(first[1:2],added,undated)))
  reject(append)
  reject(batch(first[3],"transfer",target=target))
  # Distinct canceled groups may have reused a name. A shared reservation
  # check must still reject restoring them together and roll back both.
  reused <- create(list(kind="thaw",destinations=list(list(planned_label="Future"))))
  plan_write(db,batch(reused))
  reject(batch(c(reused,undated),"restore"),"Another planned group")
  plan_write(db,batch(first[3],"transfer"))
  stopifnot(item(first[3])$plan_name=="Date open H23")
  stopifnot(!nrow(query(db,"PRAGMA foreign_key_check")),!nrow(query(db,"SELECT * FROM events")))
  cat("PASS: plan and selection changes, related starts, restore, undo, label conflicts and rollback.\n")
}
test_plan_batch()
