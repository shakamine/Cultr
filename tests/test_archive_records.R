source("src/load.R")

test_archive_records <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Archive test")
  save <- function(kind,...) {
    d <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=d$draft_id,request_id=new_id(db)),ctx)
  }
  day <- "2026-01-02"
  line <- save("register_cell_line",name="Fixture")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  register <- function(label) save("register_group",label=label,quantity=1L,passage=1L,
    cell_line_id=line,vessel_id=dish,started_on="2026-01-01",seed_live_per_unit=100)
  dest <- function(label,n) list(label=label,vessel_id=dish,quantity=n,mode="ratio")
  child <- function(event,i) event$children[[i]]$group_id
  labels <- function(rows) vapply(rows,`[[`,"","label")
  history <- function(id,event) Filter(function(e) e$id==event$event_id,group_history(db,id)$events)[[1]]

  # The source, a passage destination and the stock all share a label.
  a <- register("A")
  b <- register("B")
  pool <- save("passage",group_id=a$entity_id,occurred_at=day,harvested=1L,
    additional_pooled_sources=list(list(group_id=b$entity_id,harvested=1L)),
    outputs=list(dest("A",2L),dest("C",1L)),freeze=list(label="A",vials=2L))
  split <- save("split_group",group_id=child(pool,1),occurred_at=day,
    outputs=list(list(label="Left",quantity=1L),list(label="Right",quantity=1L)))
  thaw <- save("thaw",stock_id=pool$stock_id,vials=1L,occurred_at=day,label="T",quantity=1L,vessel_id=dish)
  endings <- lapply(c(child(pool,2),child(split,2),thaw$entity_id),function(id)
    save("end",group_id=id,quantity=1L,occurred_at=day))
  save("correct",group_id=a$entity_id,event_id=pool$event_id,field="note",replacement_note="Keep this")
  item <- plan_insert(db,list(plan_id=new_plan(db,"Fixture"),kind="freeze",group_id=a$entity_id))
  plan_link_saved(db,plan_item(db,item),1L,pool$event_id)
  original <- record_changes(db,pool$event_id)
  snapshots <- function() c(list(query(db,"SELECT * FROM events WHERE kind!='correct'")),
    lapply(c("frozen_stocks","plan_items","plan_history","group_relations","allocations","operation_results"),
           function(table) DBI::dbReadTable(db,table)))
  before <- snapshots()
  preview <- archive_candidates(db)
  ids <- c(a$entity_id,b$entity_id,child(pool,1),child(pool,2),child(split,2),thaw$entity_id)
  proposed <- preview$proposed[match(ids,preview$id)]
  revisions <- function() vapply(ids,function(id) require_group(db,id)$revision,0L)
  prior <- revisions()
  version <- change_version(db)
  commit_archive(db,preview,ids,"Editor")
  audit <- query(db,"SELECT b.batch_id,e.id,e.group_id,e.performed_by,e.revision_before,c.after_json FROM events e
    JOIN event_corrections c ON c.correction_event_id=e.id JOIN event_details d ON d.event_id=e.id
    JOIN edit_batches b ON b.correction_event_id=e.id WHERE c.field='group_label'
    AND json_extract(d.detail_json,'$.changes.archived')=1 ORDER BY c.seq")
  stopifnot(identical(before,snapshots()),all(revisions()==prior+1L),all(audit$performed_by=="Editor"),
    change_version(db)==version+1L,length(unique(audit$batch_id))==1L,
    identical(audit$group_id,ids),all(audit$revision_before==prior),all(audit$after_json==vapply(proposed,json,"")),
    read_detail(db,a$event_id)$seed_live_per_unit==100,identical(record_changes(db,pool$event_id)[1],original),
    length(record_changes(db,pool$event_id)[[2]]$fields)==2L)

  shared <- history(child(pool,1),pool)
  transfer <- shared$details
  fork <- history(child(split,2),split)$details
  draw <- history(thaw$entity_id,thaw)$details
  stopifnot(length(shared$edits[[2]]$fields)==1L,shared$edits[[2]]$fields[[1]]$replacement==proposed[3],
    identical(labels(transfer$changes$sources),proposed[1:2]),
    identical(labels(transfer$children),proposed[3:4]),
    identical(labels(transfer$operation$outputs),labels(transfer$changes$allocations)),
    identical(labels(transfer$children),labels(transfer$operation$outputs)),transfer$operation$freeze$label=="A",
    fork$changes$source==proposed[3],identical(labels(fork$changes$successors),c("Left",proposed[5])),
    identical(labels(fork$children),labels(fork$operation$outputs)),draw$changes$source==proposed[1],
    draw$changes$destination==proposed[6],draw$operation$label==proposed[6],draw$children[[1]]$label==proposed[6],
    read_detail(db,pool$event_id)$changes$sources[[1]]$label=="A")
  fields <- utils::modifyList(export_defaults(),list(corrections=TRUE))
  records <- export_snapshot(db,child(pool,1),fields=fields)$records
  stopifnot(!grepl(proposed[4],json(records),fixed=TRUE),grepl(proposed[3],json(records),fixed=TRUE))

  # An unrelated edit must keep both archived destinations after label reuse.
  register("A")
  form <- function(event) {
    g <- group_snapshot(db,event$entity_id)
    target <- edit_target(db,event$event_id,g)
    list(kind=event$kind,event_id=event$event_id,group=g,target=target,
         destination_ids=vapply(target$detail$children,`[[`,"","group_id"),version=change_version(db))
  }
  f <- form(pool)
  op <- f$target$detail$operation
  op$outputs[[1]]$medium <- "Updated"
  commit_edit(db,f,list(branch=op,dest_ids=1:2),ctx)
  stopifnot(identical(labels(read_detail(db,pool$event_id)$children),proposed[3:4]),
    group_snapshot(db,child(pool,1))$medium=="Updated",!nrow(query(db,"PRAGMA foreign_key_check")))

  # Voiding End reopens the destination. Archive belongs to the original
  # transfer, so a correction can keep this ID but cannot remove it.
  other <- save("register_vessel",name="Other",unit="dish")$entity_id
  for (i in 1:2) {
    event <- list(pool,split)[[i]]
    id <- child(event,2)
    commit_void(db,preview_void(db,endings[[i]]$event_id))
    prior <- record_changes(db,event$event_id)
    f <- form(event)
    op <- f$target$detail$operation
    remove <- op
    remove$outputs <- remove$outputs[1]
    err <- tryCatch(review_edit(db,f,list(branch=remove,dest_ids=1L)),cultr_error=identity)
    archive_id <- substr(audit$id[audit$group_id==id],1,8)
    stopifnot(inherits(err,"cultr_error"),grepl(archive_id,err$message))
    if (event$kind=="passage") op$outputs[[2]]$vessel_id <- other
    else op$outputs[[2]]$label <- "Reopened"
    values <- list(branch=op,dest_ids=1:2)
    review_edit(db,f,values)
    commit_edit(db,f,values,ctx)
    current <- group_snapshot(db,id)
    stopifnot(current$status=="active",current$label==op$outputs[[2]]$label,
      current$vessel_id==(op$outputs[[2]]$vessel_id %||% dish),
      identical(record_changes(db,event$event_id)[seq_along(prior)],prior))

    # A different correction on the same transfer and pending work still count.
    later <- save("correct",group_id=id,event_id=event$event_id,field="passage",replacement_passage=5L)
    pending <- plan_insert(db,list(plan_id=new_plan(db,"Pending"),kind="feed",group_id=id))
    values$branch$outputs[[2]]$label <- "Blocked"
    err <- tryCatch(review_edit(db,form(event),values),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),grepl(substr(later$event_id,1,8),err$message),
      grepl(substr(pending,1,8),err$message),!grepl(archive_id,err$message))
  }

  # Free-text origins and prior corrections survive reopening a group.
  external <- save("thaw",external_source="External",vials=1L,quantity=1L,cell_line_id=line,
                   vessel_id=dish,occurred_at=day,label="External")
  id <- external$entity_id
  ending <- save("end",group_id=id,quantity=1L,occurred_at=day)
  commit_archive(db,archive_candidates(db),id)
  register("External")
  archived <- history(id,ending)$details$changes$source
  stopifnot(archived==require_group(db,id)$label,archived!="External")
  commit_void(db,preview_void(db,ending$event_id))
  voided <- history(id,ending)
  stopifnot(!is.null(voided$voided),identical(voided$details$changes$source,archived))
  row <- history(id,external)
  stopifnot(require_group(db,id)$status=="active",row$details$changes$source=="External",
    row$details$changes$destination==require_group(db,id)$label,is.null(row$edits[[1]]$editor),
    row$edits[[1]]$fields[[1]]$previous=="External")
  cat("PASS: archived labels, shared transfers, history, exports and subsequent edits.\n")
}

test_archive_records()
