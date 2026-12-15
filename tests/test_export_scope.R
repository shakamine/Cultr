source("src/load.R")

test_export_scope <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  api <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="shiny",client="Export scope test"))
  save <- function(kind,...) {
    draft <- api("preview_operation",operation=list(kind=kind,...))
    api("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  child <- function(x,i=1L) x$children[[i]]$group_id
  ids <- function(rows,key="id") vapply(rows,`[[`,"",key)
  one <- function(rows,id) {
    found <- rows[ids(rows)==id]
    stopifnot(length(found)==1L)
    found[[1L]]
  }
  read <- function(groups,scope="current",n=NULL) {
    data <- DBI::dbWithTransaction(db,export_scope(db,groups,scope,n))
    stopifnot(!anyDuplicated(ids(data$groups)),!anyDuplicated(ids(data$events)))
    for (e in data$events)
      stopifnot(is.list(e$applies_to),length(e$applies_to)>0L,!anyDuplicated(e$applies_to),
                all(unlist(e$applies_to) %in% groups))
    for (link in data$links)
      stopifnot(all(c(link$parent_id,link$child_id) %in% ids(data$groups)),
                all(c(link$event_id,link$source_event_id) %in% ids(data$events)))
    data
  }
  day <- "2026-05-02"
  line <- save("register_cell_line",name="Example",clone="A")$entity_id
  vessel <- save("register_vessel",name="Test dish",unit="dish",area_cm2=15)$entity_id
  output <- function(label,n=1L) list(label=label,vessel_id=vessel,quantity=n,mode="ratio",dose=10)
  observe <- function(id,pct) save("observe",group_id=id,occurred_at=day,
                                    scope="representative",confluence_pct=pct)$event_id

  # Two selected groups inherit different prefixes from a continuing source.
  # Date-only events share a date and the first observations span several pages.
  registration <- save("register_group",label="Root",quantity=10L,passage=2L,
    vessel_id=vessel,cell_line_id=line,started_on="2026-05-01",medium="Initial",
    treatment="Private",note="Private",location="Private",performed_by="Private")
  root <- registration$entity_id
  early <- vapply(1:55,function(i) observe(root,i),"")
  other <- save("split_group",group_id=root,occurred_at=day,outputs=list(list(label="Other",quantity=1L)))
  split <- save("split_group",group_id=root,occurred_at=day,
                outputs=list(list(label="Left",quantity=3L),list(label="Right",quantity=2L),
                             list(label="Sibling",quantity=1L)))
  left <- child(split)
  right <- child(split,2L)
  tracked <- child(save("split_group",group_id=left,occurred_at=day,outputs=list(list(label="Tracked",quantity=1L))))
  between <- observe(root,65)
  later <- child(save("split_group",group_id=root,occurred_at=day,outputs=list(list(label="Later",quantity=1L))))
  after <- observe(root,75)
  edit <- save("correct",group_id=root,event_id=early[1L],field="confluence_pct",replacement_pct=12)
  note <- save("correct",group_id=root,event_id=early[1L],field="note",replacement_note="Revised")
  late_edit <- save("correct",group_id=root,event_id=after,field="confluence_pct",replacement_pct=74)
  sibling_edit <- save("correct",group_id=child(split,3L),event_id=split$event_id,
                       field="passage",replacement_passage=8L)

  view <- read(c(tracked,later))
  changes <- one(view$events,early[1L])
  g <- one(view$groups,root)
  stopifnot(setequal(ids(view$groups),c(tracked,later,left,root)),
    all(early %in% ids(view$events)),changes$confluence_pct==12,changes$note=="Revised",
    changes$occurred_at==day,changes$target_quantity==10L,
    setequal(unlist(changes$applies_to),c(tracked,later)),
    setequal(unlist(one(view$events,edit$event_id)$applies_to),c(tracked,later)),
    identical(one(view$events,between)$applies_to,list(later)),
    identical(one(view$events,split$event_id)$applies_to,list(tracked)),
    one(view$events,note$event_id)$details$changes$target_event_id==early[1L],
    !any(c(other$event_id,after,late_edit$event_id,sibling_edit$event_id) %in% ids(view$events)),
    g$truncated,!"quantity" %in% names(g),is.null(g$status),g$entry_quantity==10L,g$entry_medium=="Initial",
    g$cell_line_id==line,g$clone=="A",g$quantity_unit=="dish",g$vessel_id==vessel,g$area_cm2==15,
    g$started_on=="2026-05-01",is.null(g$started_at),!grepl("Private",json(view$groups)),
    one(view$groups,left)$entry_quantity==3L,one(view$groups,tracked)$quantity==1L,
    one(view$groups,tracked)$episode_id==g$episode_id,length(view$links)==3L)
  own <- read(c(tracked,root))
  stopifnot(identical(one(own$events,after)$applies_to,list(root)),
            one(own$groups,root)$quantity==2L,one(own$groups,root)$status=="active")

  # Two paths to a pooled passage converge on Root. A thaw stops at its freeze.
  pool <- save("passage",group_id=left,occurred_at=day,harvested=1L,
               additional_pooled_sources=list(list(group_id=right,harvested=1L)),
               outputs=list(output("First allocation"),output("More",2L)))
  post_pool <- observe(right,80)
  added <- child(pool,2L)
  freeze <- save("freeze",group_id=added,occurred_at=day,quantity=1L,vials=2L)
  post_freeze <- observe(added,85)
  thaw <- function(label) save("thaw",stock_id=freeze$stock_id,occurred_at=day,
                               vials=1L,label=label,quantity=1L,vessel_id=vessel)
  first <- thaw("First thaw")
  second <- thaw("Second thaw")
  chosen <- second$entity_id
  current <- read(chosen)
  stopifnot(identical(ids(current$groups),chosen),identical(ids(current$events),second$event_id),
            !length(current$links))
  stock_source <- read(added)
  stopifnot(freeze$event_id %in% ids(stock_source$events),
            !any(c(first$event_id,second$event_id) %in% ids(stock_source$events)))
  source <- read(chosen,"previous",1L)
  pooled <- Filter(function(x) x$child_id==added,source$links)
  stopifnot(identical(source,read(chosen,"ancestors")),
    setequal(ids(source$groups),c(root,left,right,added,chosen)),
    setequal(ids(pooled,"parent_id"),c(left,right)),length(pooled)==2L,
    all(ids(pooled,"source_event_id")==pool$event_id),all(ids(pooled,"event_id")==pool$event_id),
    all(ids(pooled,"suspension_id")==pool$suspension_id),
    one(source$events,early[1L])$confluence_pct==12,
    !any(c(post_pool,post_freeze,first$event_id,between,sibling_edit$event_id) %in% ids(source$events)))
  from_stock <- Filter(function(x) x$child_id==chosen,source$links)[[1L]]
  stopifnot(from_stock$stock_id==freeze$stock_id,from_stock$source_event_id==freeze$event_id)

  # Follow both pooled sources to one passage, without bringing its other
  # destinations or either group's post-transfer observations into a thaw.
  parent <- function(label) save("register_group",label=label,quantity=2L,passage=2L,
    vessel_id=vessel,cell_line_id=line,started_on="2026-05-01")$entity_id
  a <- parent("Input A")
  b <- parent("Input B")
  stock <- list(label="Joint stock",vials=2L,cells_per_vial=15,storage_location="ShelfOld")
  combined <- save("passage",group_id=a,harvested=1L,occurred_at=day,
    additional_pooled_sources=list(list(group_id=b,harvested=1L)),count_mode="live",
    concentration=100,volume_ml=2,freeze=stock,outputs=list(output("Unrelated seed")))
  later_ids <- c(observe(a,60),observe(b,70))
  draw <- save("thaw",stock_id=combined$stock_id,vials=1L,label="Joint thaw",
               quantity=1L,vessel_id=vessel,occurred_at=day)
  thaw_id <- draw$entity_id
  review <- function(storage=FALSE) api("get_review_snapshot",group_ids=list(thaw_id),
    scope="ancestors",fields=list(corrections=TRUE,storage=storage))
  view <- review()
  row <- one(view$records,combined$event_id)
  stopifnot(identical(ids(read(thaw_id)$events),draw$event_id),
    identical(read(thaw_id,"previous",1L),read(thaw_id,"ancestors")),
    setequal(ids(view$groups),c(a,b,thaw_id)),setequal(ids(view$links,"parent_id"),c(a,b)),
    length(view$links)==2L,all(ids(view$links,"source_event_id")==combined$event_id),
    all(ids(view$links,"suspension_id")==combined$suspension_id),
    !any(later_ids %in% ids(view$records)),!grepl("Unrelated seed|Shelf",json(view)),
    !grepl(child(combined),json(view),fixed=TRUE),!length(row$destinations),
    identical(row$stock_id,combined$stock_id),isTRUE(row$freeze$cells_per_vial==15),
    length(row$sources)==2L,isTRUE(row$measurement$counts$live_cells==200))

  # A storage-only edit is invisible when exporting without storage, down
  # to its audit reason and the ID used to page through the review.
  revise <- function(reason) {
    g <- group_snapshot(db,a)
    target <- edit_target(db,combined$event_id,g)
    f <- list(kind="passage",event_id=combined$event_id,group=g,target=target,
              destination_ids=child(combined),version=change_version(db))
    op <- target$detail$operation
    op$freeze <- stock
    commit_edit(db,f,list(branch=op,dest_ids=1L,reason=reason),list(channel="shiny",client="Export scope"))
  }
  stock$storage_location <- "ShelfNew"
  revise("ShelfReason")
  stopifnot(identical(view$snapshot_id,review()$snapshot_id))
  stock$label <- "Updated joint stock"
  revise("Relabeled")
  updated <- review()
  corrections <- Filter(function(e) e$kind=="correct",updated$records)
  stopifnot(length(corrections)==1L,identical(corrections[[1]]$field,"freeze"),
    identical(corrections[[1]]$previous$label,"Joint stock"),
    identical(corrections[[1]]$replacement$label,stock$label),
    identical(one(updated$records,draw$event_id)$stock_label,stock$label),
    identical(one(updated$records,combined$event_id)$freeze$label,stock$label),
    !grepl("Shelf|storage_location",json(updated$records)),grepl("ShelfReason",json(review(TRUE)$records)))

  # Unknown passage numbers and a reused label do not change the budget.
  # Include the boundary group's own entry, even when its owner is outside.
  original <- save("register_group",label="Same",quantity=1L,vessel_id=vessel,cell_line_id=line)$entity_id
  old <- observe(original,25)
  start <- save("passage",group_id=original,occurred_at=day,harvested=1L,outputs=list(output("Same",3L)))
  same <- child(start)
  moved <- child(save("split_group",group_id=same,occurred_at=day,outputs=list(list(label="Moved",quantity=2L))))
  unit <- child(save("split_group",group_id=moved,occurred_at=day,outputs=list(list(label="Unit",quantity=1L))))
  recent <- observe(unit,40)
  last <- child(save("passage",group_id=unit,occurred_at=day,harvested=1L,outputs=list(output("Last"))))
  execute(db,"PRAGMA query_only=ON")
  short <- read(last,"previous",1L)
  full <- read(last,"previous",2L)
  stopifnot(setequal(ids(short$groups),c(same,moved,unit,last)),!old %in% ids(short$events),
    all(c(recent,start$event_id) %in% ids(short$events)),length(short$links)==3L,
    is.null(one(short$groups,last)$passage),one(short$events,start$event_id)$group_id==original,
    identical(full,read(last,"ancestors")),old %in% ids(full$events),
    one(full$groups,same)$label==one(full$groups,original)$label,
    one(full$groups,same)$episode_id!=one(full$groups,original)$episode_id)
  joint <- read(c(last,unit),"previous",1L)
  stopifnot(identical(one(joint$events,old)$applies_to,list(unit)),
            setequal(unlist(one(joint$events,recent)$applies_to),c(last,unit)))
  cat("PASS: export scope, shared corrections, passage limits, pools and stock cutoffs.\n")
}
test_export_scope()
