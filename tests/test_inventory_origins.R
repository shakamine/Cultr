source("src/load.R")

test_inventory_origins <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Inventory origins test")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  child <- function(x,i=1L) x$children[[i]]$group_id
  line <- save("register_cell_line",name="Fixture")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  register <- function(label) save("register_group",label=label,quantity=3L,vessel_id=dish,
    cell_line_id=line,passage=2L,started_on="2026-01-01")
  output <- function(label) list(label=label,vessel_id=dish,quantity=1L,mode="ratio",dose=2)
  stopifnot(!length(inventory_origins(db,character())))

  # Both branches of the pool lead back to one registration, even after a rename.
  registration <- register("Root")
  root <- registration$entity_id
  fork <- save("split_group",group_id=root,occurred_at="2026-01-02",retained_label="Remaining",
    outputs=list(list(label="Left",quantity=1L),list(label="Right",quantity=1L)))
  siblings <- child(save("passage",group_id=child(fork),harvested=1L,occurred_at="2026-01-03",
    additional_pooled_sources=list(list(group_id=child(fork,2L),harvested=1L)),
    outputs=list(output("Siblings"))))
  accession <- query(db,"SELECT occurred_at FROM events WHERE id=?",registration$event_id)$occurred_at
  expected <- list(id=root,label="Root",kind="register_group",occurred_at=accession,display="Root")
  ids <- c(root,child(fork),child(fork,2L),siblings)
  origins <- inventory_origins(db,ids)
  for (id in ids) stopifnot(identical(names(origins[[id]]),root),identical(origins[[id]][[root]],expected))

  # A second, independent contributor remains distinct when its label is reused.
  external <- save("thaw",label="Vial",quantity=1L,vials=1L,vessel_id=dish,cell_line_id=line,
    passage=3L,occurred_at="2026-01-03")$entity_id
  mixed <- save("passage",group_id=siblings,harvested=1L,occurred_at="2026-01-04",
    additional_pooled_sources=list(list(group_id=external,harvested=1L)),
    outputs=list(output("Joint")),freeze=list(label="Pooled stock",vials=1L))
  commit_archive(db,archive_candidates(db),external)
  fresh <- register("Vial")$entity_id
  joint <- child(mixed)
  origins <- inventory_origins(db,c(joint,fresh,external))
  stopifnot(identical(names(origins[[joint]]),sort(c(root,external),method="radix")),
    identical(origins[[joint]][[root]],expected),
    identical(origins[[joint]][[external]],list(id=external,label="Vial",kind="thaw",occurred_at="2026-01-03",
      display=paste("Vial ·",substr(external,1,8)))),
    identical(origins[[external]][[external]],origins[[joint]][[external]]),
    identical(names(origins[[fresh]]),fresh),origins[[fresh]][[fresh]]$display!=origins[[joint]][[external]]$display)

  # Thawing the pooled stock starts over. Its corrected time reaches descendants.
  thaw <- save("thaw",stock_id=mixed$stock_id,label="New thaw",vials=1L,quantity=1L,
    vessel_id=dish,occurred_at="2026-01-05")
  id <- thaw$entity_id
  next_group <- child(save("passage",group_id=id,occurred_at="2026-01-07",harvested=1L,
    outputs=list(output("New thaw"))))
  group <- group_snapshot(db,id)
  form <- list(kind="correct",group=group,target=edit_target(db,thaw$event_id,group),
    event_id=thaw$event_id,version=change_version(db))
  commit_edit(db,form,list(birth=list(occurred_at="2026-01-06"),editor="Editor"),ctx)
  origins <- inventory_origins(db,c(id,next_group))
  stopifnot(identical(names(origins[[id]]),id),identical(origins[[next_group]],origins[[id]]),
    identical(origins[[id]][[id]],list(id=id,label="New thaw",kind="thaw",occurred_at="2026-01-06",display="New thaw")))

  # Start a section on page one and continue it on page two. A reused label
  # matches both origins by text, while a header selects one exact ID.
  branch <- child(save("split_group",group_id=fresh,occurred_at="2026-01-08",
    outputs=list(list(label="AAA",quantity=1L))))
  page <- function(offset=0L,limit=10L,search=NULL,origin_id=NULL,prior=character()) {
    list_cultures(db,list(status="active",sort="label_asc",offset=offset,limit=limit,search=search),
      prior_ids=prior,group_by_lineage=TRUE,origin_id=origin_id)
  }
  first <- page(limit=1L)
  second <- page(offset=1L,limit=1L,prior=first$flat_order)
  hidden <- page(search="absent",origin_id=external)
  stopifnot(!length(hidden$cultures),identical(hidden$origin_display,paste("Vial ·",substr(external,1,8))))
  stopifnot(identical(first$order,c(branch,fresh,joint,next_group,root)),
    identical(first$flat_order,c(branch,joint,next_group,root,fresh)),
    identical(first$order,second$order),first$cultures[[1]]$id==branch,second$cultures[[1]]$id==fresh,
    identical(unname(first$keys),unname(second$keys)),identical(page(search="vial")$order,c(branch,fresh,joint)),
    identical(page(origin_id=external)$order,joint),identical(page(origin_id=fresh)$order,c(branch,fresh)),
    identical(page(origin_id=root)$order,c(joint,root)),!length(page(search="absent")$cultures))
  cat("PASS: inventory origins across regrouping, pooled passages, label reuse and corrected thaws.\n")
}

test_inventory_origins()
