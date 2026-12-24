source("src/load.R")

test_split_sort <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  call <- function(name,...) dispatch_tool(db,name,object(...),list(channel="mcp",client="Split test"))
  draft <- function(kind,...) call("preview_operation",operation=list(kind=kind,...))
  commit <- function(d) call("commit_operation",draft_id=d$draft_id,request_id=new_id(db))
  save <- function(...) commit(draft(...))
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  group <- function(id) group_snapshot(db,id)
  child <- function(event,i=1L) event$children[[i]]$group_id
  line <- save("register_cell_line",name="Test")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  register <- function(label,...) save("register_group",label=label,quantity=6L,vessel_id=vessel,cell_line_id=line,...)
  at <- "2026-01-07T10:00:00Z"
  original <- register("B",started_at="2026-01-01T00:00:00Z")
  b <- original$entity_id
  a <- register("A",started_on="2026-01-04")$entity_id
  c_id <- register("C")$entity_id
  save("observe",group_id=a,occurred_at="2026-01-05T16:00:00Z",confluence_pct=40)
  obs <- save("observe",group_id=b,occurred_at=at,confluence_pct=60)
  labels <- function(...) vapply(call("list_cultures",...)$cultures,function(x) x$label,"")
  stopifnot(identical(labels(),c("B","A","C")),identical(labels(offset=1L,limit=1L),"A"),
    identical(labels(sort="last_observation_asc"),c("A","B","C")),
    identical(labels(sort="time_since_start_desc"),c("B","A","C")),
    identical(labels(sort="time_since_start_asc"),c("A","B","C")))
  for (sort in culture_sorts) {
    page <- list_cultures(db,list(sort=sort),prior_ids=character())
    stopifnot(identical(vapply(page$cultures,`[[`,"","label"),labels(sort=sort)))
  }
  reject(labels(sort="other"))
  save("feed",group_id=a,occurred_at=at)
  moved <- function(n) draft("split_group",group_id=b,occurred_at=at,outputs=list(list(label="Moved",quantity=n)))
  reject(moved(7L))
  whole <- moved(6L)
  stopifnot(is_rename_only(whole),whole$changes$remaining==6L,!length(whole$changes$successors))
  partial <- moved(2L)
  stale <- moved(3L)
  previous <- list_cultures(db,list(limit=2L),prior_ids=character())$order
  stopifnot(identical(previous,c(b,a,c_id)))
  stopifnot(partial$changes$remaining==4L,group(b)$quantity==6L)
  split <- commit(partial)
  reject(commit(stale))
  branch <- child(split)
  # The open inventory shows fresh balances and appends the new group after
  # existing matches. MCP still returns the current database sort immediately.
  first_page <- list_cultures(db,list(limit=2L),prior_ids=previous)
  last_page <- list_cultures(db,list(limit=2L,offset=2L),prior_ids=first_page$order)
  stopifnot(identical(first_page$order,c(previous,branch)),
            first_page$cultures[[1]]$quantity==4L,
            identical(vapply(last_page$cultures,`[[`,"","id"),c(c_id,branch)))
  stopifnot(identical(labels(limit=2L),c("B","Moved")),
            identical(labels(sort="last_observation_asc"),c("A","B","Moved","C")))
  stopifnot(group(b)$quantity==4L, group(b)$status=="active",group(branch)$quantity==2L,
            group(b)$episode_id==group(branch)$episode_id,group(branch)$vessel_id==vessel)
  later <- save("end",group_id=b,quantity=2L,occurred_at=at)
  inherited <- vapply(call("get_culture_history",group_id=branch)$events,function(e) e$id,"")
  stopifnot(obs$event_id %in% inherited, !later$event_id %in% inherited)
  resize <- function(n) draft("correct",group_id=b,event_id=split$event_id,field="destination_quantities",
                              replacement_quantities=list(list(quantity=n)))
  reject(resize(5L))
  commit(resize(3L))
  stopifnot(group(branch)$quantity==3L,group(b)$quantity==1L,read_detail(db,later$event_id)$changes$quantity_after==1L)
  save("correct",group_id=b,event_id=original$event_id,field="quantity",replacement_quantity=7L)
  stopifnot(group(branch)$quantity==3L,group(b)$quantity==2L,read_detail(db,split$event_id)$changes$remaining==4L)
  dest <- function(name) list(label=name,vessel_id=vessel,mode="ratio",dose=10,quantity=1L)
  p <- save("passage",group_id=branch,harvested=1L,occurred_at=at,destination_passage=7L,
            outputs=list(dest("One"),dest("Two"),dest("More")))
  stopifnot(is.null(group(branch)$passage),is.null(group(b)$passage),group(child(p))$passage==7L,
            group(child(p,2L))$passage==7L,group(child(p,3L))$passage==7L)
  reject(draft("passage",group_id=child(p),harvested=1L,occurred_at=at,destination_passage=3L,outputs=list(dest("Bad"))))
  save("correct",group_id=branch,event_id=split$event_id,field="passage",replacement_passage=9L)
  stopifnot(group(child(p))$passage==10L,group(child(p,3L))$passage==10L,is.null(group(b)$passage))
  inherited <- save("split_group",group_id=branch,occurred_at=at,outputs=list(list(label="Inherited",quantity=1L)))
  stopifnot(group(child(inherited))$passage==9L)
  done <- draft("end",group_id=c_id,occurred_at=at,quantity=6L)
  stopifnot(!length(done$warnings))
  closed <- commit(done)
  revise <- function(...) save("correct",group_id=c_id,event_id=closed$event_id,field="note",...)
  revise(replacement_note="Completed")
  revise(clear_value=TRUE)
  stopifnot(is.null(read_detail(db,closed$event_id)$operation$note),group(c_id)$status=="ended",
            query(db,"SELECT count(*) n FROM event_corrections WHERE target_event_id=? AND reason IS NULL",closed$event_id)$n==2L)
  collected <- save("harvest_supernatant",group_id=a,occurred_at=at,quantity=1L)
  stopifnot(is.na(query(db,"SELECT volume_ml FROM harvest_samples WHERE id=?",collected$sample_id)$volume_ml))
  save("edit_cell_line",reference_id=line,name="Updated")
  stopifnot(is.na(query(db,"SELECT reason FROM reference_edits")$reason),!nrow(query(db,"PRAGMA foreign_key_check")))
  # All events below share the same timestamp. Only the selected path's
  # transfers belong in the child's history, regardless of later corrections.
  root <- register("H3")$entity_id
  observe <- function(id,n) save("observe",group_id=id,occurred_at=at,
                                 confluence_pct=n)
  first <- observe(root,60)
  other <- save("split_group",group_id=root,occurred_at=at,outputs=list(list(label="H5",quantity=1L)))
  other_split <- save("split_group",group_id=root,occurred_at=at,outputs=list(list(label="H6",quantity=1L)))
  selected <- save("split_group",group_id=root,occurred_at=at,outputs=list(list(label="H7",quantity=1L)))
  next_obs <- observe(root,85)
  foreign_edit <- save("correct",group_id=root,event_id=other$event_id,field="note",replacement_note="Other branch")
  save("correct",group_id=root,event_id=first$event_id,field="confluence_pct",replacement_pct=65)
  event_ids <- function(id,...) vapply(call("get_culture_history",group_id=id,...)$events,function(e) e$id,"")
  h <- event_ids(child(selected))
  other_ids <- c(other$event_id,other_split$event_id,foreign_edit$event_id,next_obs$event_id)
  stopifnot(!any(other_ids %in% h), all(other_ids %in% event_ids(root)),
    all(c(other$event_id,foreign_edit$event_id) %in% event_ids(child(other))),
    match(first$event_id,h)<match(selected$event_id,h),identical(h,rev(event_ids(child(selected),order="desc"))))
  row <- call("list_cultures",search="H7")$cultures[[1]]
  stopifnot(row$last_observation_group_id==root,row$last_observation_group_label=="H3",
    row$last_confluence_pct==65,is.null(row$last_scope),is.null(row$last_sampled_quantity))
  reject(event_ids(root,order="alphabetical"))
  cat("PASS: ordered inventory, partial split reconciliation, reported destination passage and optional details.\n")
}
test_split_sort()
