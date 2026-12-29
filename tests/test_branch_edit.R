source("src/load.R")
source("src/ui.R")

test_branch_edits <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Branch edits")
  source("tests/fixtures/record.R",local=TRUE)
  save <- function(...) record_fixture(db,ctx,...)
  reject <- function(expr,pattern=NULL) {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),is.null(pattern) || grepl(pattern,err$message))
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish",area_cm2=10,area_source="Fixture")$entity_id
  group <- function(label) save("register_group",label=label,cell_line_id=line,vessel_id=vessel,
    quantity=5L,passage=1L,started_on="2026-01-01")$entity_id
  day <- "2026-01-02"
  row <- function(label,n=1L) list(label=label,quantity=n)
  dest <- function(label,n=1L) list(label=label,vessel_id=vessel,quantity=n,mode="ratio",dose=10)
  form <- function(event) {
    g <- group_snapshot(db,event$entity_id)
    target <- edit_target(db,event$event_id,g)
    ids <- vapply(target$detail$children,`[[`,"","group_id")
    list(kind=event$kind,event_id=event$event_id,group=g,target=target,
      destination_ids=c(ids,new_id(db)),version=change_version(db))
  }
  values <- function(f,positions,outputs) {
    op <- f$target$detail$operation
    op$outputs <- outputs
    list(branch=op,dest_ids=positions,fields=list(),editor="Editor")
  }
  exists_group <- function(id) nrow(query(db,"SELECT id FROM culture_groups WHERE id=?",id))==1L
  remaining <- function(id) group_snapshot(db,id)$quantity
  source <- group("A")
  observed <- save("observe",group_id=source,occurred_at=day,
    confluence_pct=70)
  first <- save("split_group",group_id=source,occurred_at=day,outputs=list(row("B",2L),row("C",3L)))
  b <- first$children[[1]]$group_id
  c_id <- first$children[[2]]$group_id
  later <- save("feed",group_id=c_id,occurred_at=day,medium="Recorded")
  f <- form(first)
  reject(review_edit(db,f,values(f,1:2,list(row("c",2L),row("C",3L)))),"Two destinations")
  reject(review_edit(db,f,values(f,1:2,list(row("B",2L),row("Renamed",3L)))),substr(later$event_id,1,8))
  reject(review_edit(db,f,values(f,1L,list(row("B")))),substr(later$event_id,1,8))
  reject(review_edit(db,f,values(f,2:3,list(row("C",3L),row("D",3L)))))
  reject(review_edit(db,f,values(f,2L,list(row("C",5L)))))
  v <- values(f,2:3,list(row("C",2L),row("D")))
  d <- f$destination_ids[3]
  preview <- review_edit(db,f,v)
  effect <- Filter(function(i) grepl(substr(later$event_id,1,8),i$metric,fixed=TRUE),preview$impact)
  stopifnot(preview$required,preview$removed[[1]]$group_id==b,preview$added[[1]]$group_id==d,
    length(effect)==1L,effect[[1]]$previous==3L,effect[[1]]$replacement==2L,
    grepl(paste0(day," · "),effect[[1]]$metric,fixed=TRUE),
    remaining(source)==0L,remaining(c_id)==3L,exists_group(b),!exists_group(d))
  # A plan added after preview must be detected without a culture revision.
  p <- plan_insert(db,list(plan_id=new_plan(db,"Fixture"),kind="observe",group_id=b))
  reject(commit_edit(db,f,v,ctx),"plan item")
  stopifnot(exists_group(b),remaining(source)==0L)
  plan_write(db,list(op="cancel",id=p,revision=1L))
  reject(commit_edit(db,f,v,ctx),"Canceled plan items changed")
  preview <- review_edit(db,f,v)
  stopifnot(identical(preview$canceled_items,list(plan_item(db,p))),
            grepl("unassigned",as.character(review_edit_ui(preview,"UTC",f))))
  v$canceled_items <- preview$canceled_items
  commit_edit(db,f,v,ctx)
  stopifnot(!exists_group(b),remaining(source)==2L,remaining(c_id)==2L,remaining(d)==1L,
    group_snapshot(db,d)$episode_id==group_snapshot(db,source)$episode_id,
    group_snapshot(db,d)$started_on=="2026-01-01",
    query(db,"SELECT target_quantity FROM events WHERE id=?",later$event_id)$target_quantity==2L,
    query(db,"SELECT target_quantity FROM events WHERE id=?",observed$event_id)$target_quantity==5L,
    plan_item(db,p)$status=="canceled",is.null(plan_item(db,p)$group_id))
  history <- record_changes(db,first$event_id)
  stopifnot(length(history)==1L,history[[1]]$fields[[1]]$previous[[1]]$group_id==b)
  reject(commit_edit(db,f,v,ctx),"changed")

  primary <- group("E")
  secondary <- group("F")
  passage <- save("passage",group_id=primary,occurred_at=day,harvested=1L,
    additional_pooled_sources=list(list(group_id=secondary,harvested=2L)),
    outputs=list(dest("G"),dest("H")))
  h <- passage$children[[2]]$group_id
  old <- passage$children[[1]]$group_id
  note <- save("note",group_id=h,occurred_at=day,note="Existing record")
  plan_write(db,list(op="save",mode="new",rows=list(list(kind="feed",planned_label="Reserved"))))
  f <- form(passage)
  reject(review_edit(db,f,values(f,1:2,list(dest("Reserved"),dest("H")))),"reserved")
  reject(review_edit(db,f,values(f,1L,list(dest("G")))),substr(note$event_id,1,8))
  excess <- review_edit(db,f,values(f,2:3,list(dest("H"),dest("I",31L))))
  stopifnot(excess$required,!is.null(excess$shortfall))
  v <- values(f,2:3,list(dest("H",2L),dest("I")))
  v$branch$outputs[[2]]$dose <- NULL
  v$fields <- list(list(field="note",replacement_note="Included another destination"))
  added <- f$destination_ids[3L]
  review_edit(db,f,v)
  commit_edit(db,f,v,ctx)
  stopifnot(!exists_group(old),remaining(h)==2L,remaining(added)==1L,remaining(primary)==4L,
    remaining(secondary)==3L,group_snapshot(db,added)$passage==2L,
    group_snapshot(db,added)$started_on==day,
    query(db,"SELECT count(*) AS n FROM events WHERE kind='passage'")$n==1L,
    query(db,"SELECT count(*) AS n FROM group_relations WHERE child_id=?",added)$n==2L,
    is.na(query(db,"SELECT dose FROM allocations WHERE child_id=?",added)$dose),
    length(record_changes(db,passage$event_id))==1L)
  f <- form(passage)
  v <- values(f,1:2,f$target$detail$operation$outputs)
  reject(review_edit(db,f,v),"No changes")
  v$branch$harvested <- 2L
  v$branch$volume_ml <- 3
  commit_edit(db,f,v,ctx)
  stopifnot(remaining(primary)==3L,remaining(secondary)==3L,
    query(db,"SELECT parents FROM suspensions WHERE event_id=?",passage$event_id)$parents==4L,
    !nrow(query(db,"PRAGMA foreign_key_check")))

  # Only the fully harvested pooled source can pass its label to a destination.
  f <- form(passage)
  v <- values(f,1:2,f$target$detail$operation$outputs)
  v$branch$additional_pooled_sources[[1]]$harvested <- 5L
  v$branch$outputs[[2]]$label <- "E"
  reject(review_edit(db,f,v),"fully harvested")
  v$branch$outputs[[2]]$label <- "F"
  saved <- commit_edit(db,f,v,ctx)
  stopifnot(identical(ended_by_edit(saved$impact),secondary),remaining(primary)==3L,
    remaining(secondary)==0L,group_snapshot(db,added)$label=="F")

  # Removing the first destination shifts the second into its position. Compare
  # the retained ID once, using the final inputs for the entire edit.
  src <- group("Allocation source")
  first <- dest("Removed")
  first$dose <- 5
  entry <- save("passage",group_id=src,occurred_at=day,harvested=1L,count_mode="live",
    concentration=100,volume_ml=10,outputs=list(first,dest("Retained")))
  kept <- entry$children[[2]]$group_id
  f <- form(entry)
  v <- values(f,2:3,list(dest("Retained"),dest("Added")))
  v$branch$harvested <- 2L
  v$branch$volume_ml <- 8
  proposal <- review_edit(db,f,v)
  effects <- Filter(function(i) i$group_id!=src,proposal$impact)
  saved_ml <- function() query(db,"SELECT ml_per_unit FROM allocations WHERE child_id=?",kept)$ml_per_unit
  stopifnot(proposal$required,saved_ml()==1,all(vapply(effects,function(i) i$group_id==kept,TRUE)),
    identical(vapply(effects,`[[`,"","metric"),c("Live cells per unit","mL per unit","Live cells per cm²")),
    identical(vapply(effects,`[[`,0,"previous"),c(100,1,10)),
    identical(vapply(effects,`[[`,0,"replacement"),c(40,0.4,4)))
  saved <- commit_edit(db,f,v,ctx)
  stopifnot(identical(saved$impact,proposal$impact),saved_ml()==0.4)
  # A measurement change alone also requires review. Volume is unchanged.
  f <- form(entry)
  v <- values(f,1:2,f$target$detail$operation$outputs)
  v$branch$concentration <- 200
  proposal <- review_edit(db,f,v)
  stopifnot(proposal$required,length(proposal$impact)==4L,
    !any(vapply(proposal$impact,function(i) i$metric=="mL per unit",TRUE)))

  # Earlier edits use positions. A destination removed later must never give
  # its correction history to the surviving row at that position.
  src <- group("J")
  split <- save("split_group",group_id=src,occurred_at=day,outputs=list(row("K"),row("L",2L)))
  deleted <- split$children[[1]]$group_id
  kept <- split$children[[2]]$group_id
  quantities <- function(a,b) save("correct",group_id=src,event_id=split$event_id,
    field="destination_quantities",replacement_quantities=list(list(quantity=a),list(quantity=b)))
  hidden <- quantities(2L,2L)
  shown <- quantities(1L,3L)
  f <- form(split)
  commit_edit(db,f,values(f,2L,list(row("L",2L))),ctx)
  opts <- utils::modifyList(export_defaults(),list(corrections=TRUE))
  rows <- export_snapshot(db,kept,fields=opts)$records
  ids <- vapply(rows,`[[`,"","id")
  old <- rows[[match(shown$event_id,ids)]]
  recent <- Filter(function(e) identical(e$field,"destinations"),rows)[[1]]
  stopifnot(!hidden$event_id %in% ids,!grepl(deleted,json(rows),fixed=TRUE),
    length(old$previous)==1L,old$previous[[1]]$group_id==kept,
    old$previous[[1]]$quantity==2L,old$replacement[[1]]$quantity==3L,
    length(recent$previous)==1L,recent$previous[[1]]$group_id==kept,
    recent$previous[[1]]$quantity==3L,recent$replacement[[1]]$quantity==2L,
    recent$replacement[[1]]$label=="L")

  # An inherited value is recorded once. Clearing it on a correction survives
  # later changes to both source and destination quantities.
  source <- save("register_group",label="M",cell_line_id=line,vessel_id=vessel,
    quantity=5L,medium="Default",location="Room 1",started_on="2026-01-01")$entity_id
  initial <- save("passage",group_id=source,occurred_at=day,harvested=1L,
    outputs=list(dest("N"),dest("O")))
  kept <- initial$children[[2]]$group_id
  f <- form(initial)
  stopifnot(f$target$detail$operation$outputs[[2]]$medium=="Default")
  commit_edit(db,f,values(f,2L,list(dest("O",2L))),ctx)
  save("correct",group_id=source,event_id=initial$event_id,field="destination_quantities",
       replacement_quantities=list(list(quantity=3L)))
  detail <- read_detail(db,initial$event_id)
  stopifnot(is.null(detail$operation$outputs[[1]]$medium),is.null(detail$changes$allocations[[1]]$location),
    is.null(group_snapshot(db,kept)$location),remaining(kept)==3L,!nrow(query(db,"PRAGMA foreign_key_check")))

  # A past instrument edit appended the field after consumed_ml in JSON.
  # Reopening the passage must not invent a change to dependent measurements.
  src <- group("Q")
  prior <- save("passage",group_id=src,occurred_at=day,harvested=5L,count_mode="live",
    concentration=100,volume_ml=2,uncorrected_dilution=1.5,consumed_ml=0.01,outputs=list(dest("Q")))
  save("correct",group_id=src,event_id=prior$event_id,field="instrument",replacement_text="Recorded")
  f <- form(prior)
  # The form shows the effective concentration. A note-only save must
  # retain both the original inputs and the previously calculated amounts.
  shown <- list(harvested=5L,count_mode="live",concentration=150,volume_ml=2,
    dest_1_label="Q",dest_1_vessel_id=vessel,dest_1_quantity=1L,dest_1_mode="ratio",dest_1_ratio=10,
    note="Added note")
  original <- f$target$detail$changes
  noted <- commit_edit(db,f,record_edit_values(f,shown,"UTC",1L,character()),ctx)
  f <- form(prior)
  stopifnot(length(noted$fields)==1L,noted$fields[[1]]$field=="note",
    identical(f$target$detail$changes,original),
    identical(measurement_input(f$target$detail$operation),measurement_input(original$measurement$input)))
  v <- values(f,1L,list(dest("Q",2L)))
  result <- commit_edit(db,f,v,ctx)
  stopifnot(length(result$fields)==1L,result$fields[[1]]$field=="destinations",
    read_detail(db,prior$event_id)$changes$measurement$input$instrument=="Recorded")
  save("end",group_id=prior$children[[1]]$group_id,occurred_at=day,quantity=2L)
  f <- form(prior)
  v$branch$harvested <- 4L
  reject(review_edit(db,f,v),"different destination label")

  # The successor keeps its label and later records. Renaming the exhausted
  # source makes it possible to reopen that source under its current name.
  src <- group("Reuse")
  transfer <- save("passage",group_id=src,occurred_at=day,harvested=5L,outputs=list(dest("Reuse")))
  successor <- transfer$children[[1]]$group_id
  save("note",group_id=successor,occurred_at=day,note="Later")
  registration <- list(entity_id=src,event_id=group_creation_event(db,src)$id)
  commit_edit(db,form(registration),list(birth=list(group_label="Prior")),ctx)
  f <- form(transfer)
  v <- values(f,1L,list(dest("Reuse")))
  v$branch$harvested <- 4L
  preview <- review_edit(db,f,v)
  stopifnot(preview$required,remaining(src)==0L,preview$fields[[1]]$previous[[1]]$label=="Prior",
            preview$fields[[1]]$replacement[[1]]$label=="Prior")
  commit_edit(db,f,v,ctx)
  stopifnot(remaining(src)==1L,group_snapshot(db,src)$label=="Prior",
            remaining(successor)==1L,group_snapshot(db,successor)$label=="Reuse",
            read_detail(db,transfer$event_id)$changes$sources[[1]]$label=="Reuse")

  # Corrected entry conditions reach later splits without changing dated Treat records.
  src <- group("Media source")
  out <- c(dest("Original",2L),list(medium="One"))
  parent <- save("passage",group_id=src,occurred_at=day,harvested=1L,outputs=list(out))
  split <- save("split_group",group_id=parent$children[[1]]$group_id,occurred_at=day,
                outputs=list(row("Copy")))
  child <- split$children[[1]]$group_id
  save("treat",group_id=child,occurred_at=day,treatment="Dated")
  out$medium <- "Two"
  out$treatment <- "Revised"
  out$location <- "Room 2"
  revision <- group_snapshot(db,child)$revision
  f <- form(parent)
  revised <- values(f,1L,list(out))
  stopifnot(review_edit(db,f,revised)$required)
  commit_edit(db,f,revised,ctx)
  conditions <- inventory_conditions(db,list(group_snapshot(db,child)))[[1]]
  stopifnot(conditions$medium=="Two",conditions$initial_treatment=="Revised",conditions$treatment=="Dated",
            conditions$location=="Room 2",conditions$revision==revision+1L)
  cat("PASS: combined branch corrections, dependency checks, immutable source history and pooled destinations.\n")
}

test_branch_edits()
