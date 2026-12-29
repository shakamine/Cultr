source("src/load.R")

test_plans <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  zone <- "America/New_York"
  ctx <- list(channel="shiny",client="Plans test")
  source("tests/fixtures/record.R",local=TRUE)
  record <- function(...) record_fixture(db,ctx,...)
  write <- function(...) plan_write(db,list(...),zone)
  create <- function(...,name=NULL) unlist(write(op="save",mode="new",rows=list(...),name=name)$ids)
  item <- function(id) plan_item(db,id)
  log <- function(id) plan_log(db,id)
  row <- function(id,...) {
    fields <- item(id)[c("id","revision","plan_id",plan_fields)]
    changes <- list(...)
    fields[names(changes)] <- changes
    fields
  }
  act <- function(id,op,...,revision=item(id)$revision) write(op=op,id=id,revision=revision,...)
  reject <- function(expr,reason=NULL) {
    before <- plan_version(db)
    error <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(error,"cultr_error"),identical(before,plan_version(db)))
    if (!is.null(reason)) stopifnot(grepl(reason,error$message))
  }
  overdue <- function(id,utc) {
    snapshot <- plan_snapshot(db,zone,as.POSIXct(utc,tz="UTC"))
    Filter(function(i) i$id==id,snapshot$items)[[1]]$overdue
  }
  plans <- function(ids) vapply(ids,function(id) item(id)$plan_id,"",USE.NAMES=FALSE)
  versions <- function(ids) setNames(lapply(ids,function(id) item(id)$revision),ids)
  task <- function(title,...) list(kind="task",title=title,...)

  # A33, A53. Creating plans and planned groups does not register actual cultures.
  single <- create(list(kind="observe"))
  shared <- create(task("Review",planned_label="Future",planned_key="draft:shared",day="2026-12-12",time="14:30"),
    list(kind="feed",planned_label="Future",planned_key="draft:shared",day="2026-12-12"),
    task("Check",planned_label="Future",planned_key="draft:shared"),name="Draft")
  planned <- item(shared[1])$planned_id
  stopifnot(item(single)$plan_name=="Date open Plan",is.null(item(single)$group_id),
    !is.null(planned),all(vapply(shared,function(id) item(id)$planned_id==planned,TRUE)),
    length(unique(plans(shared)))==1L,nrow(query(db,"SELECT * FROM culture_groups"))==0L,
    nrow(query(db,"SELECT * FROM events"))==0L)
  reject(create(task("  ")))
  reject(create(task("\u3000")))
  reject(create(task("Line one\r\nLine two")))
  stopifnot(plan_text("\u00a0A\r\nB\u3000","Notes")=="A\nB")
  reject(create(list(kind="observe",time="10:00")))
  reject(create(task("Bad date",day="2026-02-29")))
  reject(create(task("Bad time",day="2026-12-12",time="25:00")))
  reject(create(task("Missing local time",day="2026-03-08",time="02:15")))
  reject(create(task("First",planned_key="draft:1",planned_label="Repeated"),
                task("Second",planned_key="draft:2",planned_label=" repeated ")))
  reject(create(task("First",planned_label="Same name"),
                task("Second",planned_label="Same name")))
  reject(create(task("Taken",planned_label="FUTURE")),"already uses.*FUTURE.*different planned group label")
  reject(create(task("Taken",planned_label="Future\u3000")))
  same <- create(task("First",planned_key="draft:1",planned_label="Repeated"),
                 task("Third",planned_key="draft:1",planned_label="Repeated"))
  stopifnot(item(same[1])$planned_id==item(same[2])$planned_id)

  # A54. Same labels never link implicitly. Check both membership and revision
  # drift after preview, including a stale sibling and an item no longer pending.
  line <- record("register_cell_line",name="Test")$entity_id
  vessel <- record("register_vessel",name="Synthetic",unit="dish")$entity_id
  group <- record("register_group",label="Future",cell_line_id=line,vessel_id=vessel,quantity=2L)$entity_id
  # A pending sibling keeps the reservation. Releasing the last one would
  # make Undo conflict with the actual, still unlinked culture.
  cancellation <- function(ids) list(op="batch",action="cancel",versions=versions(ids))
  warning <- function(ids) with_preview(db,plan_batch(db,cancellation(ids),preview=TRUE))$undo_warning
  stopifnot(is.null(warning(shared[1])),grepl("Future",warning(shared)))
  reject(plan_write(db,cancellation(shared)),"Undo availability changed")
  history <- culture_history(db,list(group_id=group))
  inventory <- group_snapshot(db,group)
  version <- change_version(db)
  stopifnot(is.null(item(shared[1])$group_id),item(shared[1])$planned_id==planned)
  old <- versions(shared)
  act(shared[3],"task",checked=TRUE)
  reject(act(shared[1],"assign",group_id=group,versions=old))
  stale <- versions(shared[1:2])
  act(shared[2],"move",day="2026-12-13")
  reject(act(shared[1],"assign",group_id=group,versions=stale))
  stopifnot(is.null(item(shared[1])$group_id),is.null(item(shared[2])$group_id))
  assigned <- act(shared[1],"assign",group_id=group,versions=versions(shared[1:2]))
  stopifnot(assigned$count==2L,item(shared[1])$group_id==group,item(shared[2])$group_id==group,
    is.null(item(shared[2])$planned_id),item(shared[2])$status=="pending",
    item(shared[3])$planned_id==planned,log(shared[1])[[1]]$before$planned_id==planned,
    log(shared[1])[[1]]$after$group_id==group,is.null(item(single)$group_id))
  act(single,"assign",group_id=group)
  stopifnot(item(single)$group_id==group)

  # A planned passage can name several destinations, then reference one of
  # them from a later item. Edits and copies retain the intended group IDs.
  actual <- record("register_group",label="X1",cell_line_id=line,vessel_id=vessel,quantity=1L)$entity_id
  version <- change_version(db)
  reject(create(task("Taken",planned_label="x1")))

  # A proposal stays reserved until its last pending source or destination
  # is gone. Reusing the name creates a new ID without changing history.
  proposal <- list(planned_label="Batch01",planned_key="draft:batch")
  batch <- create(list(kind="passage",group_id=actual,destinations=list(proposal)),
                  c(task("Review"),proposal))
  proposal_id <- item(batch[2])$planned_id
  next_label <- function() next_group_label(db,"Batch00")
  stopifnot(next_label()=="Batch02","batch01" %in% reserved_plan_labels(db,group),
            !"batch01" %in% reserved_plan_labels(db,actual))
  reject(act(batch[1],"cancel"),"Batch01")
  act(batch[2],"task",checked=TRUE)
  stopifnot(next_label()=="Batch02","batch01" %in% reserved_plan_labels(db,group))
  act(batch[1],"cancel")
  stopifnot(next_label()=="Batch01",!"batch01" %in% reserved_plan_labels(db))
  old <- lapply(batch,item)
  replacement <- create(task("New",planned_label=" batch01 "))
  stopifnot(item(replacement)$planned_id!=proposal_id,next_label()=="Batch02")
  reject(act(batch[1],"restore"),"Batch01")
  reject(act(batch[2],"task",checked=FALSE),"Batch01")
  copied <- write(op="save",mode="duplicate",rows=list(row(batch[1])))$ids[[1]]
  stopifnot(!nzchar(item(copied)$destinations[[1]]$label))
  reject(create(task("Old proposal",planned_id=proposal_id)),"Batch01")
  stopifnot(identical(old,lapply(batch,item)))
  act(replacement,"cancel")
  reject(create(task("Old",planned_id=proposal_id),task("New",planned_label="Batch01")))
  reject(create(task("New",planned_label="Batch01"),task("Old",planned_id=proposal_id)))
  act(batch[1],"restore")
  stopifnot(next_label()=="Batch02")
  act(batch[2],"task",checked=FALSE)
  stopifnot(item(batch[2])$planned_id==proposal_id,
            item(batch[1])$destinations[[1]]$planned_id==proposal_id)
  # The formerly planned name can also become a real group label.
  reject(act(shared[3],"task",checked=FALSE),"Future")

  nextA <- list(planned_key="draft:1",planned_label="New A")
  nextB <- list(planned_key="draft:2",planned_label="New B")
  passage <- list(kind="passage",group_id=actual,destinations=list(nextB,nextA))
  reject(create(list(kind="feed",destinations=list(nextA))))
  reject(create(list(kind="passage",destinations=list(nextA,nextA))),"Destination 2.*destination 1")
  reject(create(c(list(kind="passage",destinations=list(nextB)),nextB)),"Destination 1.*source group")
  reject(create(list(kind="passage",destinations=list(list(group_id=actual)))))
  check <- create(passage,c(task("Review later"),nextA))
  dest <- item(check[1])$destinations
  stopifnot(identical(vapply(dest,`[[`,"","label"),c("New B","New A")),
            dest[[2]]$planned_id==item(check[2])$planned_id,
            identical(dest,log(check[1])[[1]]$after$destinations))
  reject(create(task("Taken",planned_label="New b")))

  # An output with no follow-up yet can get its first one in the same edit
  # that removes it. Check the final schedule, regardless of row order.
  pair <- create(list(kind="passage",destinations=list(list(planned_label="Alpha"))),task("Inspect"))
  outputs <- item(pair[1])$destinations
  remove <- row(pair[1],destinations=list())
  follow <- row(pair[2],planned_id=outputs[[1]]$planned_id)
  reject(write(op="save",mode="edit",rows=list(remove,follow)),"reassign Task for Alpha")
  reject(write(op="save",mode="edit",rows=list(follow,remove)),"reassign Task for Alpha")
  stopifnot(identical(item(pair[1])$destinations,outputs),is.null(item(pair[2])$planned_id))
  create(list(kind="thaw",destinations=outputs))
  write(op="save",mode="edit",rows=list(remove,follow))
  stopifnot(item(pair[2])$group_label=="Alpha")
  write(op="save",mode="edit",rows=list(row(pair[2],planned_id=item(same[1])$planned_id)))
  stopifnot(item(pair[2])$group_label=="Repeated")

  copy <- write(op="save",mode="duplicate",rows=list(row(check[1])))$ids[[1]]
  fresh <- item(copy)$destinations
  stopifnot(all(vapply(fresh,function(d) !nzchar(d$label),TRUE)),
            !any(vapply(fresh,`[[`,"","planned_id") %in% vapply(dest,`[[`,"","planned_id")))
  write(op="save",mode="edit",rows=list(row(copy,destinations=rev(fresh))))
  reordered <- item(copy)$destinations
  stopifnot(identical(vapply(reordered,`[[`,"","planned_id"),rev(vapply(fresh,`[[`,"","planned_id"))),identical(item(check[1])$destinations,dest))
  write(op="save",mode="edit",rows=list(row(copy,kind="feed",destinations=list())))
  stopifnot(!length(item(copy)$destinations),identical(log(copy)[[1]]$before$destinations,reordered))

  # A37–A40, A46, A48–A49. Local time, date-only and undated rows have distinct
  # deadlines. Undo is a new revision and must never overwrite a later change.
  timed <- shared[1]
  day <- shared[2]
  stopifnot(!overdue(timed,"2026-12-12 19:30:00"),overdue(timed,"2026-12-12 19:31:00"),
    !overdue(day,"2026-12-14 04:59:59"),overdue(day,"2026-12-14 05:00:00"),
    !overdue(single,"2026-12-31 00:00:00"))
  move <- act(timed,"move",day="2026-12-18")
  stopifnot(item(timed)$time=="14:30",!overdue(timed,"2026-12-13 12:00:00"))
  act(timed,"undo",revision=move$revision)
  changes <- log(timed)
  stopifnot(item(timed)$day=="2026-12-12",item(timed)$time=="14:30",
    changes[[1]]$before$day=="2026-12-18",changes[[2]]$before$day=="2026-12-12")
  reject(act(timed,"undo"))
  act(timed,"task",checked=TRUE)
  stopifnot(item(timed)$status=="completed",!is.null(item(timed)$completed_at),
    is.null(item(timed)$event_id),!overdue(timed,"2026-12-13 12:00:00"))
  reject(act(timed,"move",day="2026-12-18"))
  reject(act(single,"task",checked=TRUE))
  act(timed,"task",checked=FALSE)
  stopifnot(is.null(item(timed)$completed_at),item(timed)$status=="pending")
  move <- act(day,"move",day="2026-12-15")
  stopifnot(is.null(item(day)$time))
  act(day,"cancel",reason="Postponed")
  stopifnot(item(day)$status=="canceled",!overdue(day,"2026-12-16 12:00:00"))
  act(day,"restore")
  reject(act(day,"undo",revision=move$revision))
  stopifnot(log(day)[[2]]$reason=="Postponed",is.null(log(day)[[1]]$reason),
    overdue(day,"2026-12-16 12:00:00"))

  # A47. A plan rename also revises unselected siblings. Bulk edits fail
  # atomically if a row is stale or a later row fails validation.
  prior <- row(day)
  write(op="save",mode="edit",rows=list(row(timed,title="Read notes")),name="Revised")
  stopifnot(item(timed)$title=="Read notes",item(day)$plan_name=="Revised",
    item(day)$revision>prior$revision,log(day)[[1]]$before$plan_name=="Draft",
    log(day)[[1]]$after$plan_name=="Revised")
  reject(write(op="save",mode="edit",rows=list(row(timed,title="Discard"),prior)),
         "Medium change.*Future.*2026-12-15.*changed.*Reopen")
  reject(write(op="save",mode="edit",rows=list(row(timed,title="Discard"),row(day,day="invalid"))))
  stopifnot(item(timed)$title=="Read notes")
  write(op="save",mode="edit",rows=list(row(timed,notes="Check"),row(day,day=NULL)))
  stopifnot(item(timed)$notes=="Check",is.null(item(day)$day),log(day)[[1]]$before$day=="2026-12-15")
  appended <- write(op="save",mode="edit",rows=list(row(day),task("Extra")))$ids[[2]]
  stopifnot(item(appended)$plan_id==item(day)$plan_id)

  # A41–A43. Preserve identities across same-name plans and two separate
  # unnamed items. Copies of completed work start pending with distinct IDs.
  other <- create(task("Separate"),name="Revised")
  alone <- create(task("Unassigned"))
  act(alone,"task",checked=TRUE)
  selected <- c(timed,day,other,single,alone)
  original <- lapply(selected,item)
  rows <- lapply(selected,row)
  rows[[1]]$day <- "2026-12-22"
  copies <- unlist(write(op="save",mode="duplicate",rows=rows,combine=FALSE)$ids)
  stopifnot(length(copies)==5L,length(unique(plans(copies)))==4L,
    !any(plans(copies) %in% plans(selected)),identical(plans(copies)[1],plans(copies)[2]),
    item(copies[1])$day=="2026-12-22",is.null(item(copies[2])$day),
    item(copies[5])$status=="pending",is.null(item(copies[5])$completed_at),
    log(copies[5])[[1]]$source_id==alone)
  merged <- unlist(write(op="save",mode="duplicate",rows=rows,combine=TRUE,name=NULL)$ids)
  stopifnot(length(merged)==5L,length(unique(plans(merged)))==1L,nzchar(item(merged[1])$plan_name),
    identical(original,lapply(selected,item)),identical(version,change_version(db)),
    identical(inventory,group_snapshot(db,group)),identical(history,culture_history(db,list(group_id=group))))

  # A50–A51. Recording a branch without routing leaves pending items reviewable.
  record("split_group",group_id=group,occurred_at="2026-12-11T10:00:00Z",
         outputs=list(list(label="Successor",quantity=1L)))
  stopifnot(item(timed)$needs_review==1L,item(day)$needs_review==1L,item(timed)$group_id==group)
  act(timed,"keep")
  stopifnot(item(timed)$needs_review==0L,item(day)$needs_review==1L,
            nrow(query(db,"PRAGMA foreign_key_check"))==0L)

  # A previous name stays reserved through End without becoming a group choice.
  record("split_group",group_id=actual,occurred_at="2026-12-11",retained_label="X2",outputs=list())
  snapshot <- decode(json(plan_snapshot(db,zone)))
  stopifnot(identical(snapshot$previous_label_keys,list("x1")),
    identical(vapply(Filter(function(g) g$id==actual,snapshot$groups),`[[`,"","label"),"X2"))
  reject(create(task("Taken",planned_label=" x1 ")),"already uses")
  record("end",group_id=actual,occurred_at="2026-12-12",quantity=1L)
  stopifnot(identical(plan_snapshot(db,zone)$previous_label_keys,list("x1")))
  commit_archive(db,archive_candidates(db),actual)
  stopifnot(identical(plan_snapshot(db,zone)$previous_label_keys,list()))
  create(task("Released",planned_label="X1"))
  cat("PASS: plans, group assignment, bulk edits, duplication, overdue, audit, undo and review.\n")
}

test_plans()
