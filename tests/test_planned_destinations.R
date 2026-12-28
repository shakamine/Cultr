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
  start <- list(kind="thaw",day="2026-02-02",time="12:00",destinations=list(one))
  later <- list(kind="feed",day=start$day,time="13:00",planned_key=one$planned_key)
  add <- write("new",later,start)
  stopifnot(item(add[1])$planned_id==item(add[2])$destinations[[1]]$planned_id,
    item(add[1])$group_label=="Thaw · 2026-02-02",
    planned_display(item(add[2])$destinations[[1]])==item(add[1])$group_label)
  reject(plan_write(db,list(op="move",id=add[2],revision=1L,day="2026-02-03")))
  reject(plan_write(db,list(op="cancel",id=add[2],revision=1L)))
  earlier <- row(add[1])
  earlier$time <- "11:00"
  reject(write("edit",earlier))
  stopifnot(item(add[2])$revision==1L)
  earlier$time <- NULL
  write("edit",earlier)
  # Earlier versions could give several starts the same planned group ID.
  shared <- list(planned_key="draft:shared",planned_label="Repeated start")
  begin <- function(day=NULL,time=NULL) list(kind="passage",day=day,time=time,destinations=list(shared))
  starts <- write("new",begin("2026-12-08"),begin("2026-12-01","15:00"),begin("2026-12-01","09:00"))
  ref <- item(starts[1])$destinations[[1]]$planned_id
  feed <- function(day,time=NULL) list(kind="feed",planned_id=ref,day=day,time=time)
  between <- write("new",feed("2026-12-03"))
  move <- function(id,day) plan_write(db,list(op="move",id=id,revision=item(id)$revision,day=day))
  cancel <- function(id) plan_write(db,list(op="cancel",id=id,revision=item(id)$revision))
  move(between,"2026-12-04")
  move(starts[1],"2026-12-09")
  reject(move(between,"2026-11-30"))
  stopifnot(item(between)$day=="2026-12-04",!starts[3] %in% protected_starts(db,list(item(starts[3]))))
  reject(write("new",feed("2026-12-01","08:59")))
  timed <- write("new",feed("2026-12-01","09:00"),feed("2026-12-01","11:00"))
  reject(cancel(starts[3]))
  reject(move(starts[3],"2026-12-02"))
  stopifnot(item(starts[3])$status=="pending",item(starts[3])$day=="2026-12-01")
  for (id in timed) cancel(id)
  cancel(starts[3])
  reject(write("new",feed("2026-12-01","11:00")))
  write("new",feed("2026-12-01"))
  # An undated start cannot mask a dated one. A date-only start permits its entire day.
  write("new",list(kind="thaw",destinations=list(list(planned_id=ref))))
  reject(write("new",feed("2026-11-30")))
  write("new",list(kind="thaw",day="2026-12-01",destinations=list(list(planned_id=ref))))
  write("new",feed("2026-12-01","08:00"))
  # Moving the first-created start onto the same date-only slot wins the tie.
  move(starts[1],"2026-12-01")
  links <- plan_dependencies(db)
  stopifnot(links$producer[links$id==between][1]==starts[1],
    !"entry_order" %in% names(item(starts[1])))
  # Unnamed groups show the same first date that the editor enforces.
  unnamed <- write("new",list(kind="thaw",day="2026-02-08",destinations=list(one)),start,later)
  stopifnot(item(unnamed[3])$group_label=="Thaw · 2026-02-02")
  # Keep a new follow-up in the copy that owns its start, even in reverse order.
  a <- write("new",list(kind="observe",day=start$day))
  b <- row(add[2])
  b$destinations <- list(one)
  follow <- list(kind="feed",day="2026-02-03",planned_key=one$planned_key)
  extra <- list(kind="observe",day="2026-02-04")
  reject(write("duplicate",row(a),b,extra))
  extra$plan_id <- item(ids[1])$plan_id
  reject(write("duplicate",row(a),b,extra))
  reject(write("duplicate",b,extra))
  auto <- write("duplicate",b,list(kind="observe",day=extra$day))
  stopifnot(item(auto[1])$plan_id==item(auto[2])$plan_id)
  extra$plan_id <- item(a)$plan_id
  separate <- write("duplicate",row(a),follow,b,extra)
  stopifnot(item(separate[1])$plan_id==item(separate[4])$plan_id,
    item(separate[2])$plan_id==item(separate[3])$plan_id,
    item(separate[1])$plan_id!=item(separate[2])$plan_id)
  shift <- list(op="shift",id=separate[3],revision=1L,days=2L,
                versions=setNames(list(1L,1L),separate[2:3]))
  plan_write(db,shift)
  stopifnot(item(separate[2])$day=="2026-02-05",item(separate[3])$day=="2026-02-04",
            item(separate[1])$day==start$day,item(add[2])$day==start$day)
  cat("PASS: anonymous destinations, stable pending references, copying, naming, quantities and audit.\n")
}
test_planned_destinations()
