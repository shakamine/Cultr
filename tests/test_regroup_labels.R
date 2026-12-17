source("src/load.R")

test_regroup_labels <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Regroup labels test")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  line <- save("register_cell_line",name="Fixture")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  day <- "2026-01-02"
  register <- function(label) save("register_group",label=label,quantity=1L,cell_line_id=line,
    vessel_id=dish,started_on="2026-01-01")$entity_id
  passage <- function(id,label,n) save("passage",group_id=id,occurred_at=day,harvested=n,
    outputs=list(list(label=label,vessel_id=dish,quantity=3L,mode="ratio",dose=3)))
  rename <- function(id,label) save("split_group",group_id=id,occurred_at=day,retained_label=label,outputs=list())
  find <- function(label,status="active",show=FALSE) {
    rows <- list_cultures(db,list(status=status,search=label),show_archived=show)$cultures
    vapply(rows,`[[`,"","id")
  }
  planned <- function(label) plan_write(db,list(op="save",mode="new",
    rows=list(list(kind="feed",planned_label=label))))$ids[[1]]
  reservations <- function(rows,id) {
    claims <- decode(rows$reservations[rows$id==id])
    stats::setNames(vapply(claims,`[[`,0L,"needed"),vapply(claims,`[[`,"","label"))
  }

  # A name passed on at Passage belongs to both the ended parent and the
  # successor. Renaming the latter twice must keep both earlier names.
  parent <- register("Batch01")
  birth <- passage(parent,"Batch01",1L)
  child <- birth$children[[1]]$group_id
  fork <- save("split_group",group_id=child,occurred_at=day,retained_label="Batch02",
    outputs=list(list(label="Side",quantity=1L)))
  rename(child,"BATCH02")
  rename(child,"Batch03")
  stopifnot(group_has_rename(db,child),!group_has_rename(db,parent),
    identical(find("bAtCh01"),child),identical(find("atch02"),child),identical(find("Batch"),child),
    group_label_status(db," Batch02 ",child)=="taken",group_label_status(db,"Batch03",child)=="reusable",
    next_group_label(db,"Batch00")=="Batch04")
  reject(register("batch02"))
  reject(planned("BATCH02"))
  reject(passage(child,"Batch02",2L))
  reject(rename(fork$children[[1]]$group_id,"batch02"))
  ending <- save("end",group_id=child,occurred_at=day,quantity=2L)
  reject(register("Batch02"))
  rows <- archive_candidates(db)
  held <- reservations(rows,child)
  stopifnot(identical(find("Batch02","ended"),child),length(held)==3L,
    held["batch01"]==2L,held["batch02"]==1L,held["batch03"]==1L)
  commit_archive(db,rows,parent)
  reject(commit_archive(db,rows,child))
  stopifnot(group_label_status(db,"Batch01")=="taken",next_group_label(db,"Batch00")=="Batch04")
  rows <- archive_candidates(db)
  stopifnot(all(reservations(rows,child)==1L))
  commit_archive(db,rows,child)
  archived <- group_snapshot(db,child)$label
  stopifnot(!length(find("Batch02","ended")),identical(find("Batch02","ended",TRUE),child),
    next_group_label(db,"Batch00")=="Batch01",group_label_status(db,"Batch03")=="available",
    read_detail(db,birth$event_id)$children[[1]]$label=="Batch01",
    read_history_record(db,fork$event_id)$details$changes$rename$previous=="Batch01")
  fresh <- register("Batch02")
  stopifnot(setequal(find("Batch02","all"),c(fresh,child)))

  # A rename after reopening the archived group must not reclaim names that
  # were released earlier. Voiding this new change removes it from search.
  commit_void(db,preview_void(db,ending$event_id))
  later <- rename(child,"Current")
  stopifnot(group_label_status(db,archived)=="taken",group_label_status(db,"Batch01")=="available",
    identical(find("Batch01"),child))
  commit_void(db,preview_void(db,later$event_id))
  stopifnot(!length(find("Current")),group_snapshot(db,child)$label==archived)

  # Registration can match a planned group. Archive releases only the
  # culture's reservation, even if it held the name before a rename.
  item <- planned("Pending01")
  group <- register("Pending01")
  rename(group,"Pending02")
  save("end",group_id=group,occurred_at=day,quantity=1L)
  rows <- archive_candidates(db)
  stopifnot(reservations(rows,group)["pending01"]==2L)
  commit_archive(db,rows,group)
  reject(check_labels(db,list(list(label="Pending01"))))
  stopifnot(next_group_label(db,"Pending00")=="Pending02")
  plan_write(db,list(op="cancel",id=item,revision=1L))
  stopifnot(next_group_label(db,"Pending00")=="Pending01",!nrow(query(db,"PRAGMA foreign_key_check")))

  # All case-insensitive lookups must match the reservation check, including
  # non-ASCII names. Filter before applying the page boundary.
  greek <- register("βeta")
  rename(greek,"Γamma")
  reject(register("Βeta"))
  stopifnot(identical(find("ΒETA"),greek),identical(find("γAMMA"),greek),
    !length(find("βeta[")),!length(find("βetaΓamma")))
  page <- list_cultures(db,list(search="ΒETA",limit=1L,sort="label_asc"),prior_ids=character())
  stopifnot(identical(page$order,greek),page$cultures[[1]]$id==greek)
  cat("PASS: previous group names, search, shared reservations and archive reuse.\n")
}

test_regroup_labels()
