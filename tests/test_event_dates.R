source("src/load.R")
source("src/ui.R")

test_event_dates <- function() {
  zone <- "America/New_York"
  Sys.setenv(CULTR_TZ=zone)
  mixed <- c("2026-01-01","2026-01-01T01:00:00Z","2026-11-01T05:30:00Z","2026-11-01T06:30:00Z",NA)
  stopifnot(identical(local_day(mixed),c("2026-01-01","2025-12-31","2026-11-01","2026-11-01",NA)),
            identical(local_day(mixed[1:2],"Asia/Tokyo"),rep("2026-01-01",2L)),
            identical(local_day(character()),character()))
  stopifnot(identical(date_with_weekday(c("2026-12-18","2026-12-20")),c("2026-12-18 Fri","2026-12-20 Sun")))
  file <- tempfile(fileext=".sqlite")
  db <- open_database(file)
  on.exit(DBI::dbDisconnect(db))
  api <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="mcp",client="Calendar dates"))
  draft <- function(kind,...) api("preview_operation",operation=list(kind=kind,...))
  commit <- function(d,key=new_id(db)) api("commit_operation",draft_id=d$draft_id,request_id=key)
  save <- function(...) commit(draft(...))
  reject <- function(expr,field=NULL,...) {
    error <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(error,"cultr_error"))
    if (!is.null(field)) {
      stopifnot(error$code=="VALIDATION_ERROR",identical(error$field,field))
      for (text in c(...)) stopifnot(grepl(text,error$message,fixed=TRUE))
    }
  }
  entry <- function(id) Filter(function(r) r$id==id,api("list_cultures")$cultures)[[1]]
  history <- function(id,order="asc") api("get_culture_history",group_id=id,order=order)$events
  ids <- function(id,...) vapply(history(id,...),`[[`,"","id")
  line <- save("register_cell_line",name="Date fixture")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  group <- function(label,...) save("register_group",cell_line_id=line,vessel_id=vessel,
    label=label,quantity=8L,...)$entity_id
  day <- "2026-03-08"
  next_day <- "2026-03-09"
  morning <- "2026-03-08T13:37:00Z"
  late <- "2026-03-09T03:53:00Z"
  id <- group("First",started_at=morning)
  stopifnot(identical(day_bounds(day),c("2026-03-08T05:00:00Z","2026-03-09T03:59:59Z")),
            identical(day_bounds("2026-11-01"),c("2026-11-01T04:00:00Z","2026-11-02T04:59:59Z")))
  reject(draft("feed",group_id=id,occurred_at="2026-03-07"),"occurred_at",
    'Feed for "First"',"before Culture start (2026-03-08 09:37)")
  reject(draft("feed",group_id=id,occurred_at="2026-02-30"))
  early <- save("feed",group_id=id,occurred_at=morning,medium="Earlier")
  d <- draft("treat",group_id=id,occurred_at=day,treatment="First")
  t <- commit(d,"day-only")
  stopifnot(commit(d,"day-only")$event_id==t$event_id,identical(d$operation$occurred_at,day))
  obs <- save("observe",group_id=id,occurred_at=day,scope="group_estimate",confluence_pct=15)
  stopifnot(entry(id)$last_observed_at==day,entry(id)$recent_treatments[[1]]$occurred_at==day)
  last <- save("feed",group_id=id,occurred_at=late,medium="Evening")
  undated_time <- save("feed",group_id=id,occurred_at=day,medium="Same day")
  stopifnot(identical(head(ids(id),5L),c(early$event_id,t$event_id,obs$event_id,last$event_id,undated_time$event_id)),
            identical(ids(id,"desc"),rev(ids(id))),entry(id)$medium=="Same day",entry(id)$medium_at==day)
  edit <- function(at) save("correct",group_id=id,event_id=t$event_id,field="occurred_at",replacement_at=at)
  reject(edit("2026-03-07"))
  edit("2026-03-08T11:29:00-04:00")
  stopifnot(entry(id)$treatment_at=="2026-03-08T15:29:00Z")
  edit(day)
  stopifnot(entry(id)$treatment_at==day,query(db,"SELECT count(*) AS n FROM event_corrections
    WHERE target_event_id=?",t$event_id)$n==2L)
  split <- save("split_group",group_id=id,occurred_at=day,outputs=list(list(label="Subset",quantity=2L)))
  sub <- split$children[[1]]$group_id
  reject(draft("feed",group_id=sub,occurred_at="2026-03-07"),"occurred_at",
    'Feed for "Subset"','before Split for "First" (2026-03-08)')
  save("treat",group_id=sub,occurred_at=day,treatment="Second")
  stopifnot(entry(sub)$treatment_count==2L)

  # A collection can precede a logged Feed, but cannot cross a vessel removal.
  samples <- group("Samples",started_on=day)
  save("harvest_cells",group_id=samples,quantity=1L,occurred_at="2026-03-08T08:30-04:00")
  feed <- save("feed",group_id=samples,occurred_at="2026-03-08T10:00-04:00")
  collected <- "2026-03-08T09:00-04:00"
  sample <- save("harvest_supernatant",group_id=samples,quantity=1L,occurred_at=collected)
  ordered <- ids(samples)
  stopifnot(match(sample$event_id,ordered)<match(feed$event_id,ordered),entry(samples)$quantity==7L)
  reject(draft("harvest_supernatant",group_id=samples,quantity=1L,occurred_at="2026-03-08T08:29-04:00"),
    "occurred_at","before Harvest cells")
  reject(draft("harvest_cells",group_id=samples,quantity=1L,occurred_at=collected),"occurred_at","before Feed")

  dest <- function(label) list(label=label,vessel_id=vessel,quantity=2L,mode="ratio",dose=10)
  # A date-only transfer can move on its own day until it reaches a known
  # time in the branch. Neither a preview nor a rejected edit shifts a key.
  other <- group("Bounds",started_at=morning)
  arrival <- save("passage",group_id=other,occurred_at=day,harvested=1L,outputs=list(dest("Start bound")))
  reject(draft("feed",group_id=arrival$children[[1]]$group_id,occurred_at="2026-03-08T13:36:00Z"))
  prior <- save("feed",group_id=other,occurred_at="2026-03-08T14:12:00Z")
  next_group <- save("passage",group_id=other,occurred_at=day,harvested=1L,outputs=list(dest("Feed bound")))
  later <- next_group$children[[1]]$group_id
  reject(draft("feed",group_id=later,occurred_at="2026-03-08T14:11:00Z"),"occurred_at",
    'before Passage for "Bounds" (2026-03-08)',"2026-03-08 10:12 or later")
  save("observe",group_id=later,occurred_at="2026-03-08T16:00:00Z",scope="group_estimate",confluence_pct=20)
  revise <- function(at) draft("correct",group_id=other,event_id=prior$event_id,field="occurred_at",replacement_at=at)
  position <- function() query(db,"SELECT sort_at FROM ordered_events WHERE id=?",next_group$event_id)$sort_at
  adjustment <- revise("2026-03-08T15:32:00Z")
  stopifnot(position()=="2026-03-08T14:12:00Z")
  commit(adjustment)
  reject(revise("2026-03-08T16:01:00Z"),"replacement_at","Changing Feed",
    'Passage for "Bounds" (2026-03-08)','after Observation for "Feed bound" (2026-03-08 12:00)')
  stopifnot(position()=="2026-03-08T15:32:00Z")
  commit(revise(day))
  stopifnot(position()==morning)

  # Both sources' start times constrain later day-only links, even though
  # the primary owns the pooled record.
  ctx <- list(channel="shiny",client="Calendar edits")
  secondary <- save("register_group",label="Secondary",cell_line_id=line,vessel_id=vessel,
                    quantity=2L,passage=1L,started_on="2026-03-07")
  primary <- save("register_group",label="Primary",cell_line_id=line,vessel_id=vessel,
                  quantity=2L,passage=1L,started_at=morning)
  pool <- save("passage",group_id=primary$entity_id,occurred_at=day,harvested=1L,
    additional_pooled_sources=list(list(group_id=secondary$entity_id,harvested=1L)),
    outputs=list(dest("Pooled")))
  linked <- save("split_group",group_id=pool$children[[1]]$group_id,occurred_at=day,
                 outputs=list(list(label="Linked",quantity=1L)))
  leaf <- linked$children[[1]]$group_id
  limit <- "2026-03-08T16:00:00Z"
  too_late <- "2026-03-08T16:01:00Z"
  save("observe",group_id=leaf,occurred_at=limit,confluence_pct=10)
  check_order <- function(expected) {
    rows <- query(db,"SELECT occurred_at,sort_at FROM ordered_events WHERE id IN (?,?)",
                  pool$event_id,linked$event_id)
    stopifnot(nrow(rows)==2L,all(rows$occurred_at==day),all(rows$sort_at==expected))
  }
  form <- function(record) {
    g <- group_snapshot(db,record$entity_id)
    list(kind=record$kind,group=g,target=edit_target(db,record$event_id,g),
         event_id=record$event_id,version=change_version(db),
         destination_ids=vapply(record$children,`[[`,"","group_id"))
  }
  start_edit <- function(at) list(birth=list(culture_start=at))
  reject(review_edit(db,form(secondary),start_edit(next_day)),"culture_start",
    'Culture start for "Secondary"','after Passage for "Primary" (2026-03-08)')
  reject(commit_edit(db,form(secondary),start_edit(next_day),ctx))
  reject(review_edit(db,form(secondary),start_edit(too_late)))
  reject(commit_edit(db,form(secondary),start_edit(too_late),ctx))
  changed <- "2026-03-08T14:00:00Z"
  stopifnot(review_edit(db,form(secondary),start_edit(changed))$required,
            group_snapshot(db,secondary$entity_id)$started_on=="2026-03-07")
  check_order(morning)
  commit_edit(db,form(secondary),start_edit(changed),ctx)
  check_order(changed)
  reject(draft("feed",group_id=leaf,occurred_at=morning))
  reject(review_edit(db,form(primary),start_edit(too_late)))
  reject(commit_edit(db,form(primary),start_edit(too_late),ctx))
  stopifnot(review_edit(db,form(primary),start_edit(limit))$required,
            group_snapshot(db,primary$entity_id)$started_at==morning)
  check_order(changed)
  commit_edit(db,form(primary),start_edit(limit),ctx)
  check_order(limit)
  reject(draft("feed",group_id=leaf,occurred_at=changed))
  commit_edit(db,form(primary),start_edit(NULL),ctx)
  check_order(changed)
  commit_edit(db,form(secondary),start_edit(NULL),ctx)
  check_order(day_bounds(day)[1])
  # An exact note also belongs within its own group's lifetime.
  save("note",group_id=pool$children[[1]]$group_id,occurred_at=morning,note="Dated entry")
  reject(review_edit(db,form(secondary),start_edit(changed)))
  reject(review_edit(db,form(primary),start_edit(changed)))
  check_order(day_bounds(day)[1])

  # A note belongs to the source's lifetime. It bounds a date-only transfer
  # without changing how earlier or later observations are ranked.
  parent <- group("Note source",started_on=day)
  note <- save("note",group_id=parent,occurred_at=changed,note="Time recorded")
  save("observe",group_id=parent,occurred_at=day,confluence_pct=15)
  save("observe",group_id=parent,occurred_at=morning,confluence_pct=20)
  stopifnot(entry(parent)$last_observed_at==morning)
  fork <- save("split_group",group_id=parent,occurred_at=day,
    outputs=list(list(label="Note child",quantity=4L),list(label="Note sibling",quantity=4L)))
  child <- fork$children[[1]]$group_id
  reject(draft("observe",group_id=child,occurred_at=morning,confluence_pct=30))
  save("observe",group_id=child,occurred_at=limit,confluence_pct=30)
  move_note <- function(at) list(fields=list(list(field="occurred_at",replacement_at=at)))
  reject(review_edit(db,form(note),move_note(too_late)))
  reject(commit_edit(db,form(note),move_note(too_late),ctx))
  stopifnot(edit_target(db,note$event_id,group_snapshot(db,parent))$occurred_at==changed)
  commit_edit(db,form(note),move_note(limit),ctx)
  stopifnot(match(note$event_id,ids(child))<match(fork$event_id,ids(child)),
            entry(fork$children[[2]]$group_id)$last_observed_at==morning)

  passage <- save("passage",group_id=sub,occurred_at=day,harvested=2L,outputs=list(dest("Later"),dest("Other")))
  child <- passage$children[[1]]$group_id
  stopifnot(is.null(entry(child)$started_at),entry(child)$started_on==day,entry(child)$start_precision=="date",
            entry(child)$last_feed_at==day,entry(child)$treatment_count==0L)
  stopifnot(entry(passage$children[[2]]$group_id)$started_on==day)
  reject(draft("feed",group_id=child,occurred_at="2026-03-07"))
  stock <- save("freeze",group_id=child,quantity=1L,vials=2L,occurred_at=next_day)
  stopifnot(stock_names(db,zone)[[stock$stock_id]]==paste("Unlabeled",next_day))
  thaw <- function(at) save("thaw",stock_id=stock$stock_id,occurred_at=at,
    label="Restored",quantity=3L,vessel_id=vessel,vials=1L)
  reject(thaw(day),"occurred_at",'Thaw for "Restored"',"before the Freeze for this stock (2026-03-09)")
  restored <- thaw(next_day)$entity_id
  stopifnot(entry(restored)$started_on==next_day)
  save("harvest_supernatant",group_id=restored,quantity=1L,occurred_at=next_day)
  save("harvest_cells",group_id=restored,quantity=1L,occurred_at=next_day)
  tracked <- save("split_group",group_id=restored,occurred_at=next_day,
    outputs=list(list(label="Tracked",quantity=1L)))$children[[1]]$group_id
  stopifnot(entry(tracked)$started_on==next_day,entry(tracked)$episode_id==entry(restored)$episode_id)
  save("end",group_id=tracked,quantity=1L,occurred_at=next_day)
  DBI::dbDisconnect(db)
  db <- open_database(file)
  data <- lineage_data(db,tracked,observe=TRUE,feed=TRUE)
  for (mode in c("timeline","tree")) {
    html <- as.character(lineage_view(data,tracked,zone,mode))
    stopifnot(!grepl("NA%|NaN|2026-03-09 00:00",html),grepl(next_day,html))
  }
  saved <- Filter(function(e) e$id==t$event_id,history(id))[[1]]
  stopifnot(saved$occurred_at==day,saved$details$operation$occurred_at==day,
            nchar(saved$recorded_at)==20L, is.null(saved$sort_at),
            nrow(query(db,"PRAGMA foreign_key_check"))==0L)
  # Different seconds in one minute share the same stored performed time.
  timed <- group("Minutes",started_at="2026-12-10T10:15-05:00")
  event <- save("feed",group_id=timed,occurred_at="2026-12-10T10:15:23-05:00",medium="Old")
  at <- function() query(db,"SELECT occurred_at FROM events WHERE id=?",event$event_id)$occurred_at
  stopifnot(entry(timed)$started_at=="2026-12-10T15:15:00Z",at()=="2026-12-10T15:15:00Z")
  change <- function(at) draft("correct",group_id=timed,event_id=event$event_id,
                               field="occurred_at",replacement_at=at)
  reject(change("2026-12-10T15:15Z"))
  reject(draft("feed",group_id=timed,occurred_at="2026-12-10T15:14:59Z"))
  newer <- save("feed",group_id=timed,occurred_at="2026-12-10T15:15:49Z",medium="New")
  stopifnot(entry(timed)$medium=="New",at()==entry(timed)$started_at,
            match(event$event_id,ids(timed))<match(newer$event_id,ids(timed)))
  # The two charts must not plot a new entry before a start in the same minute.
  scale <- lineage_scale(lineage_data(db,timed)$groups,zone)
  chart <- compare_data(db,timed,zone)
  start <- Filter(function(g) g$id==timed,chart$groups)[[1]]$started_at
  points <- Filter(function(e) e$group_id==timed,chart$events)
  stopifnot(scale$starts==scale$at(start),length(points)==2L,
            all(vapply(points,function(e) e$occurred_at==start && e$sort_at==start,TRUE)))
  commit(change("2026-12-10T15:16:47Z"))
  stopifnot(at()=="2026-12-10T15:16:00Z",entry(timed)$medium=="Old")

  # The second 01:30 is after the first 01:45. Name the thaw, including its
  # zone, for new work and for edits that would cross it.
  incoming <- save("thaw",cell_line_id=line,label="Incoming",quantity=3L,vessel_id=vessel,
    vials=1L,occurred_at="2026-11-01T01:30-05:00")$entity_id
  earlier <- "2026-11-01T01:45-04:00"
  reject(draft("passage",group_id=incoming,occurred_at=earlier,harvested=1L,outputs=list(dest("Early"))),
    "occurred_at",'Passage for "Incoming"',"before Thaw (2026-11-01 01:30 EST)")
  observed <- save("observe",group_id=incoming,occurred_at="2026-11-01T01:30-05:00",confluence_pct=20)
  move <- function(at) draft("correct",group_id=incoming,event_id=observed$event_id,
    field="occurred_at",replacement_at=at)
  reject(move(earlier),"replacement_at",'Observation for "Incoming"',"before Thaw (2026-11-01 01:30 EST)")
  frozen <- save("freeze",group_id=incoming,quantity=1L,vials=2L,occurred_at="2026-11-01T02:10-05:00")
  reject(move("2026-11-01T02:11-05:00"),"replacement_at","after Freeze (2026-11-01 02:10)")
  save("thaw",stock_id=frozen$stock_id,occurred_at="2026-11-01T03:10-05:00",
    label="First thaw",quantity=1L,vessel_id=vessel,vials=1L)
  reject(draft("thaw",stock_id=frozen$stock_id,occurred_at="2026-11-01T03:09-05:00",
    label="Next thaw",quantity=1L,vessel_id=vessel,vials=1L),"occurred_at",
    'Thaw for "Next thaw"','previous Thaw from this stock for "First thaw" (2026-11-01 03:10)')
  joint <- save("passage",group_id=incoming,occurred_at="2026-11-01T02:30-05:00",harvested=1L,
    freeze=list(label="Combined",vials=1L),outputs=list(dest("Combined destination")))
  reject(draft("thaw",stock_id=joint$stock_id,occurred_at="2026-11-01T02:29-05:00",
    label="Combined thaw",quantity=1L,vessel_id=vessel,vials=1L),"occurred_at",
    "before the Freeze & Passage for this stock (2026-11-01 02:30)")
  cat("PASS: calendar dates across records, ordering, revisions, inventory, lineage and restart.\n")
}
test_event_dates()
