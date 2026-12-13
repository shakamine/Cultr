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
  other <- save("identify",group_id=root,occurred_at=day,label="Other")
  split <- save("split_group",group_id=root,occurred_at=day,
                outputs=list(list(label="Left",quantity=3L),list(label="Right",quantity=2L),
                             list(label="Sibling",quantity=1L)))
  left <- child(split)
  right <- child(split,2L)
  tracked <- child(save("identify",group_id=left,occurred_at=day,label="Tracked"))
  between <- observe(root,65)
  later <- child(save("identify",group_id=root,occurred_at=day,label="Later"))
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

  # Both paths to the pool converge on Root. Additional seeding takes its
  # cutoff from collection. A thaw takes its cutoff from freezing.
  pool <- save("passage",group_id=left,occurred_at=day,harvested=1L,
               additional_pooled_sources=list(list(group_id=right,harvested=1L)),
               outputs=list(output("First allocation")))
  post_pool <- observe(right,80)
  more <- save("seed_more",suspension_id=pool$suspension_id,occurred_at=day,outputs=list(output("More",2L)))
  added <- child(more)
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
    all(ids(pooled,"source_event_id")==pool$event_id),all(ids(pooled,"event_id")==more$event_id),
    all(ids(pooled,"suspension_id")==pool$suspension_id),
    one(source$events,early[1L])$confluence_pct==12,
    !any(c(post_pool,post_freeze,first$event_id,between,sibling_edit$event_id) %in% ids(source$events)))
  from_stock <- Filter(function(x) x$child_id==chosen,source$links)[[1L]]
  stopifnot(from_stock$stock_id==freeze$stock_id,from_stock$source_event_id==freeze$event_id)

  # Unknown passage numbers and a reused label do not change the budget.
  # Include the boundary group's own entry, even when its owner is outside.
  original <- save("register_group",label="Same",quantity=1L,vessel_id=vessel,cell_line_id=line)$entity_id
  old <- observe(original,25)
  start <- save("passage",group_id=original,occurred_at=day,harvested=1L,outputs=list(output("Same",3L)))
  same <- child(start)
  moved <- child(save("split_group",group_id=same,occurred_at=day,outputs=list(list(label="Moved",quantity=2L))))
  unit <- child(save("identify",group_id=moved,occurred_at=day,label="Unit"))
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
