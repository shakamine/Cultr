source("src/load.R")

test_passage_labels <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Passage label test")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  line <- save("register_cell_line",name="Fixture")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  day <- "2026-01-02"
  register <- function(label) save("register_group",label=label,quantity=2L,
    cell_line_id=line,vessel_id=dish,started_on="2026-01-01")
  pass <- function(id,label,backup=NULL) {
    output <- list(label=label,vessel_id=dish,quantity=2L,mode="ratio",dose=2)
    if (is.null(backup)) save("passage",group_id=id,occurred_at=day,harvested=2L,outputs=list(output))
    else save("passage",group_id=id,occurred_at=day,harvested=1L,outputs=list(output),retained_label=backup)
  }
  child <- function(event) event$children[[1]]$group_id
  rename <- function(id,label) save("split_group",group_id=id,occurred_at=day,retained_label=label,outputs=list())
  close_group <- function(id) save("end",group_id=id,occurred_at=day,quantity=group_snapshot(db,id)$quantity)
  void <- function(event) commit_void(db,preview_void(db,event$event_id))
  correct_count <- function(birth,n) save("correct",group_id=birth$entity_id,event_id=birth$event_id,
    field="quantity",replacement_quantity=n)

  # Only the recipient and later Keeps may continue using a transferred
  # name. An older parent can already share it through an ordinary Keep.
  prior <- register("Line01")
  source <- child(pass(prior$entity_id,"Line01"))
  rename(source,"LINE01")
  first <- pass(source,"line01","Backup")
  recipient <- child(first)
  stopifnot(group_label_status(db,"Line01",source)=="taken",
    group_label_status(db,"Line01",recipient)=="reusable",next_group_label(db,"Line00")=="Line02")
  reject(register("Line01"))
  ended <- close_group(recipient)
  reject(correct_count(prior,3L))
  void(ended)
  next_pass <- pass(recipient,"Line01")
  later <- child(next_pass)
  stopifnot(group_label_status(db,"line01",later)=="reusable")
  reject(void(first))
  change <- rename(later,"Different")
  reject(correct_count(prior,3L))
  reject(save("correct",group_id=source,event_id=first$event_id,field="destinations",
    destination_changes=list(list(group_id=recipient,quantity=3L))))
  reject(void(next_pass))
  void(change)
  void(next_pass)
  stopifnot(group_label_status(db,"LINE01",recipient)=="reusable")

  # Archive the recipient before its backup. The previous name is still
  # held until both the ordinary parent and the backup are archived.
  close_group(recipient)
  close_group(source)
  rows <- archive_candidates(db)
  claims <- decode(rows$reservations[rows$id==source])
  current <- decode(rows$reservations[rows$id==recipient])[[1]]
  stopifnot(current$label=="line01",current$needed==3L,length(claims)==2L,
    any(vapply(claims,function(x) x$label=="line01" && x$needed==3L,TRUE)))
  commit_archive(db,rows,c(recipient,prior$entity_id))
  reject(register("Line01"))
  stopifnot(group_label_status(db,"Line01")=="taken")
  commit_archive(db,archive_candidates(db),source)
  stopifnot(next_group_label(db,"Line00")=="Line01",group_label_status(db,"Backup")=="available")

  # Correct the source after the recipient has been renamed. The correction
  # must preserve both current labels and leave at least one backup vessel.
  other <- register("Series01")
  handed <- pass(other$entity_id,"series01","Reserve")
  renamed <- rename(child(handed),"Different")
  correct_count(other,3L)
  reject(correct_count(other,1L))
  stopifnot(group_snapshot(db,other$entity_id)$label=="Reserve",group_snapshot(db,other$entity_id)$quantity==2L,
    group_snapshot(db,child(handed))$label=="Different",group_label_status(db,"series01")=="taken")
  void(renamed)

  # Archive the backup first. The active child can still pass on the label.
  close_group(other$entity_id)
  commit_archive(db,archive_candidates(db),other$entity_id)
  reject(void(handed))
  inherited <- child(pass(child(handed),"SERIES01"))
  stopifnot(group_label_status(db,"Series01",inherited)=="reusable")

  # Renaming without handing off keeps the former name reserved as usual.
  alone <- register("Unused")
  split <- pass(alone$entity_id,"Seeded","Remaining")
  reject(register("unused"))
  reject(pass(child(split),"Unused"))
  void(split)
  stopifnot(group_snapshot(db,alone$entity_id)$label=="Unused",
    group_label_status(db,"Remaining")=="available",!nrow(query(db,"PRAGMA foreign_key_check")))

  # Archive changes the child's displayed label, but not its handoff identity.
  given <- register("Given")$entity_id
  transfer <- pass(given,"Given","Stored")
  inherited <- child(transfer)
  correction <- function(record,change) save("correct",group_id=record$entity_id,
    event_id=record$event_id,field="destinations",destination_changes=list(change))
  closed <- close_group(inherited)
  commit_archive(db,archive_candidates(db),inherited)
  detail <- read_detail(db,transfer$event_id)
  stopifnot(detail$changes$rename$recipient_id==inherited,
    label_recipient_id(detail)==inherited,detail$children[[1]]$label!="Given")
  detail$changes$rename$recipient_id <- NULL
  stopifnot(label_recipient_id(detail,db,transfer$event_id)==inherited)
  void(closed)
  reject(correction(transfer,list(group_id=inherited,label="Changed")))
  close_group(given)
  commit_archive(db,archive_candidates(db),given)
  correction(transfer,list(label="Given",quantity=1L,vessel_id=dish,mode="ratio",dose=2))
  added <- read_detail(db,transfer$event_id)$children[[2]]$group_id
  correction(transfer,list(group_id=added,label="Corrected"))
  stopifnot(group_snapshot(db,added)$label=="Corrected")

  # A non-inheriting destination may take a released name in a correction.
  unlinked <- register("Free")$entity_id
  no_transfer <- pass(unlinked,"Other","Held")
  close_group(unlinked)
  commit_archive(db,archive_candidates(db),unlinked)
  correction(no_transfer,list(group_id=child(no_transfer),label="Free"))
  stopifnot(is.null(label_recipient_id(read_detail(db,no_transfer$event_id),db,no_transfer$event_id)))
  correction(no_transfer,list(group_id=child(no_transfer),label="Another"))

  # The original source reopens under its old label. A later successor
  # owns the interim name and must remain untouched.
  for (combined in c(FALSE,TRUE)) {
    label <- if (combined) "Combined" else "Split"
    backup <- paste0(label,"-backup")
    id <- register(label)$entity_id
    original <- if (combined) save("passage",group_id=id,occurred_at=day,harvested=1L,
      retained_label=backup,outputs=list(list(label=label,quantity=1L,vessel_id=dish,mode="ratio",dose=2)),
      freeze=list(vials=1L,label="Unused stock")) else
      save("split_group",group_id=id,occurred_at=day,retained_label=backup,
           outputs=list(list(label="Side",quantity=1L)))
    successor <- child(save("passage",group_id=id,occurred_at=day,harvested=1L,
      outputs=list(list(label=backup,quantity=1L,vessel_id=dish,mode="ratio",dose=2))))
    void(original)
    stopifnot(group_snapshot(db,id)$quantity==1L,group_snapshot(db,id)$label==label,
      group_snapshot(db,successor)$label==backup,group_snapshot(db,successor)$status=="active",
      !nrow(query(db,"SELECT 1 FROM culture_groups WHERE id=?",child(original))),
      !nrow(query(db,"PRAGMA foreign_key_check")))
  }
  cat("PASS: partial Passage handoffs, later Keep, reopening, voiding and archive reservations.\n")
}

test_passage_labels()
