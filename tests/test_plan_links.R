source("src/load.R")
source("src/ui.R")

test_plan_links <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Plan link test")
  draft <- function(kind,...) dispatch_tool(db,"preview_operation",object(operation=list(kind=kind,...)),ctx)
  commit <- function(d,links=NULL,key=new_id(db),dispatch=dispatch_tool) dispatch(db,"commit_operation",
    object(draft_id=d$draft_id,request_id=key),c(ctx,list(plan_links=links)))
  save <- function(...) commit(draft(...))
  reject <- function(expr,reason=NULL) {
    error <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(error,"cultr_error"))
    if (!is.null(reason)) stopifnot(grepl(reason,error$message))
  }
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Example",unit="dish")$entity_id
  group <- function(label) save("register_group",label=label,quantity=5L,cell_line_id=line,vessel_id=vessel)$entity_id
  source <- group("G01")
  other <- group("G02")
  at <- "2026-01-08T15:00:00Z"
  plan <- new_plan(db,"Follow-up")
  add <- function(kind="task",target=source) plan_insert(db,list(plan_id=plan,kind=kind,
    title=if(kind=="task") "Check records",day="2026-01-05",group_id=target))
  item <- function(id) plan_item(db,id)
  nrecords <- function() query(db,"SELECT count(*) n FROM events")$n
  activity <- function() query(db,"SELECT count(*) n FROM plan_history")$n
  link <- function(id,event) plan_write(db,list(op="link",id=id,revision=item(id)$revision,event_id=event))

  ref <- list(planned_key="draft:start",planned_label="Next")
  new_ids <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="register_group",destinations=list(ref)),c(list(kind="observe"),ref))))$ids
  birth <- draft("register_group",label="Actual",quantity=1L,cell_line_id=line,vessel_id=vessel)
  links <- plan_link_preview(db,birth,new_ids[[1]])
  selected <- item(new_ids[[1]])
  input <- list(plan_link=selected$id)
  input[[plan_assignment_key(selected,selected$destinations[[1]])]] <- "1"
  made <- commit(birth,plan_link_inputs(links,input))
  stopifnot(item(new_ids[[1]])$status=="completed",item(new_ids[[2]])$group_id==made$entity_id)
  # A34-A36. Display a suggestion, explicitly decline, then confirm a link
  # from Preview or attach an existing event after the fact.
  one <- add("feed")
  two <- add("feed")
  unmatched <- add("feed",other)
  task <- add()
  d <- draft("feed",group_id=source,occurred_at=at)
  offers <- plan_link_preview(db,d,one)
  controls <- as.character(plan_link_controls(offers))
  stopifnot(setequal(vapply(offers$candidates,`[[`,"","id"),c(one,two)),
            grepl("Complete scheduled item",controls),grepl(paste("·",substr(one,1,8)),controls),
            grepl(paste("·",substr(two,1,8)),controls),
            item(one)$status=="pending")
  reject(plan_link_preview(db,d,unmatched))
  reject(plan_link_inputs(offers,list(plan_link=task)))
  # After Back the form supplies the latest choice, even when it matches
  # the initial suggestion that the operator overrode in Preview.
  relinked <- remember_plan_choices(offers,list(plan_link="none"),NULL)
  unlinked <- plan_link_preview(db,d)
  declined <- remember_plan_choices(unlinked,list(plan_link=one),NULL)
  stopifnot(grepl(paste0('value="',one,'" selected'),
                  as.character(plan_link_controls(offers,previous=relinked)),fixed=TRUE),
            grepl('value="none" selected',
                  as.character(plan_link_controls(unlinked,previous=declined)),fixed=TRUE))
  first <- commit(d,plan_link_inputs(offers,list(plan_link="none")))
  stopifnot(item(one)$status=="pending",item(two)$status=="pending")
  d <- draft("feed",group_id=source,occurred_at=at)
  choice <- plan_link_inputs(plan_link_preview(db,d),list(plan_link=one))
  key <- new_id(db)
  confirmed <- commit(d,choice,key)
  stopifnot(item(one)$event_id==confirmed$event_id,item(one)$status=="completed",
            item(two)$status=="pending",item(unmatched)$status=="pending")
  count <- nrecords()
  stopifnot(commit(d,choice,key)$event_id==confirmed$event_id)
  reject(commit(d,NULL,key))
  matches <- plan_link_candidates(db,two)
  stopifnot(length(matches)==1L,matches[[1]]$id==first$event_id,!length(plan_link_candidates(db,task)))
  reject(link(two,confirmed$event_id),"already links.*unlinked record")
  reject(link(unmatched,first$event_id),"unlinked Medium change record.*G02")
  reject(link(task,first$event_id),"Complete task")

  # Each write reads the current item once and the saved revision for its audit.
  tracked <- new.env(parent=environment(plan_write))
  sys.source("src/load.R",envir=tracked)
  check_write <- function(op,revision,...) {
    revisions <- integer()
    tracked$plan_item <- function(db,id) {
      row <- plan_item(db,id)
      revisions <<- c(revisions,row$revision)
      row
    }
    tracked$plan_write(db,list(op=op,id=two,revision=revision,...))
    stopifnot(identical(revisions,c(revision,revision+1L)))
  }
  check_write("move",1L,day="2026-01-06")
  check_write("cancel",2L)
  check_write("restore",3L)
  reject(plan_write(db,list(op="link",id=two,revision=1L,event_id=first$event_id)))
  check_write("link",4L,event_id=first$event_id)
  audit <- plan_log(db,two)[[1]]
  stopifnot(nrecords()==count,item(two)$day=="2026-01-06",item(two)$performed_at==at,
            audit$before$status=="pending",is.null(audit$before$event_id),
            audit$after$event_id==first$event_id,audit$after$performed_at==at)

  # Routing and assignment load the originals together. Only the audit
  # should read each affected item individually after the change.
  commit_batch <- function(ids,d,links,key=new_id(db)) {
    reads <- character()
    tracked$plan_item <- function(db,id) {
      if (id %in% ids) reads <<- c(reads,id)
      plan_item(db,id)
    }
    result <- commit(d,links,key,tracked$dispatch_tool)
    stopifnot(identical(sort(reads),sort(ids)))
    result
  }

  # A50, A52. Branch changes, matching, audit and request receipt are atomic.
  pending <- add("split_group")
  move <- add()
  copy <- add("feed")
  cancel <- add()
  later <- add()
  split <- function() draft("split_group",group_id=source,occurred_at=at,
    outputs=list(list(label="G03",quantity=1L),list(label="G04",quantity=1L)))
  choices <- list(plan_link=pending)
  choices[[paste0("plan_route_",task)]] <- "keep"
  choices[[paste0("plan_route_",move)]] <- "move_2"
  choices[[paste0("plan_route_",copy)]] <- "copy"
  choices[[paste0("plan_route_",cancel)]] <- "cancel"
  d <- split()
  opts <- plan_link_preview(db,d,pending)
  reject(plan_link_inputs(opts,choices),"copy Medium change.*G01.*at least two destinations")
  choices[[paste0("plan_route_",copy,"_targets")]] <- c("1","2")
  stopifnot(length(opts$affected)==6L,grepl("Move to G04",as.character(plan_link_controls(opts))))
  previous <- remember_plan_choices(opts,choices,1:2)
  restored <- as.character(plan_link_controls(opts,previous=previous,rows=1:2))
  stopifnot(grepl('value="move_2" selected',restored,fixed=TRUE),
            grepl('value="copy" selected',restored,fixed=TRUE),
            length(regmatches(restored,gregexpr('checked="checked"| checked[ >]',restored))[[1]])==2L)
  pick <- plan_link_inputs(opts,choices)
  stopifnot(length(pick$routes)==5L,item(move)$group_id==source,item(later)$needs_review==0L)
  plan_change(db,cancel,1L,list(notes="Revised in another tab"),"Edited")
  before <- activity()
  reject(commit(d,pick))
  stopifnot(activity()==before,nrecords()==count,item(pending)$status=="pending",
            item(move)$group_id==source,require_group(db,source)$quantity==5L)
  d <- split()
  pick <- plan_link_inputs(plan_link_preview(db,d,pending),choices)
  result <- commit_batch(c(task,move,copy,cancel,later),d,pick)
  g3 <- result$children[[1]]$group_id
  g4 <- result$children[[2]]$group_id
  additional <- query(db,"SELECT item_id FROM plan_history WHERE source_id=?",copy)$item_id
  stopifnot(length(additional)==1L,item(additional)$group_id==g4,item(copy)$group_id==g3,
            item(move)$group_id==g4,item(task)$group_id==source,item(task)$needs_review==0L,
            item(cancel)$status=="canceled",item(later)$needs_review==1L,
            identical(plan_log(db,cancel)[[1]]$before$notes,"Revised in another tab"),
            item(pending)$event_id==result$event_id,item(pending)$needs_review==0L,
            item(unmatched)$needs_review==0L,item(two)$event_id==first$event_id)

  # A51. Ending a group without successors never requires a routing decision.
  d <- draft("end",group_id=g4,occurred_at=at,quantity=1L)
  closing <- plan_link_preview(db,d)
  stopifnot(!length(closing$targets),length(closing$affected)==2L)
  commit(d,plan_link_inputs(closing,list(plan_link=one)))
  stopifnot(item(move)$group_id==g4,item(move)$needs_review==1L,item(additional)$needs_review==1L)

  # A52. A non-interactive commit must not transfer items by display label.
  d <- draft("passage",group_id=other,harvested=5L,occurred_at=at,
    outputs=list(list(label="G02",quantity=1L,vessel_id=vessel,mode="ratio",dose=10)))
  out <- dispatch_tool(db,"commit_operation",object(draft_id=d$draft_id,request_id=new_id(db)),
    list(channel="mcp",client="Plan link test"))
  stopifnot(out$children[[1]]$group_id!=other,item(unmatched)$group_id==other,
            item(unmatched)$needs_review==1L,nrow(query(db,"PRAGMA foreign_key_check"))==0L)
  reject(plan_record_group(db,item(unmatched)),"active")

  # A new group has no actual ID until commit. Only a confirmed, unassigned
  # item can acquire that ID. A planned group with the same name stays separate.
  # Reproduce a legacy source-only registration without using the new writer.
  future <- list(plan_insert(db,list(plan_id=plan,kind="register_group",planned_id=new_planned_group(db,"G05"))),
                 add("register_group",NULL))
  d <- draft("register_group",label="G05",quantity=2L,vessel_id=vessel,cell_line_id=line)
  available <- plan_link_preview(db,d,future[[2]])
  stopifnot(length(available$candidates)==1L,available$preferred==future[[2]])
  registration <- commit(d,plan_link_inputs(available,list(plan_link=future[[2]])))
  stopifnot(item(future[[2]])$group_id==registration$entity_id,
            item(future[[1]])$status=="pending",!is.null(item(future[[1]])$planned_id),
            !length(plan_link_candidates(db,future[[1]])))

  # Inherited history entries remain on the original group and do not qualify
  # as late matches on its successor.
  g5 <- registration$entity_id
  save("feed",group_id=g5,occurred_at=at)
  split_plan <- add("split_group",g5)
  d <- draft("split_group",group_id=g5,outputs=list(list(label="G06",quantity=1L)),occurred_at=at)
  prepared <- plan_link_preview(db,d,split_plan)
  divided <- commit(d,plan_link_inputs(prepared,list(plan_link=split_plan)))
  next_feed <- add("feed",divided$children[[1]]$group_id)
  stopifnot(item(split_plan)$event_id==divided$event_id,!length(plan_link_candidates(db,next_feed)),
            nrow(query(db,"PRAGMA foreign_key_check"))==0L)

  # Planned destination labels express intent. Only an explicit mapping on
  # the linked passage moves pending items, even if another label matches.
  origin <- group("Origin")
  primary <- list(planned_label="Proposed",planned_key="draft:1")
  second <- list(planned_label="Unchanged",planned_key="draft:2")
  ids <- unlist(plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="passage",group_id=origin,destinations=list(primary,second)),
    c(list(kind="task",title="Review",day="2026-01-09"),primary),
    c(list(kind="feed"),second),c(list(kind="task",title="Done"),primary))))$ids)
  plan_write(db,list(op="task",id=ids[4],revision=item(ids[4])$revision,checked=TRUE))
  proposed <- item(ids[2])$planned_id
  unchanged <- item(ids[3])$planned_id
  alternate <- add("passage",origin)
  d <- draft("passage",group_id=origin,harvested=1L,occurred_at=at,outputs=list(
    list(label="Unchanged",quantity=1L,vessel_id=vessel,mode="ratio",dose=10),
    list(label="Renamed",quantity=1L,vessel_id=vessel,mode="ratio",dose=10)))
  preview <- function() plan_link_preview(db,d,ids[1])
  opts <- preview()
  html <- as.character(plan_link_controls(opts))
  stopifnot(grepl("Origin → Proposed, Unchanged",html,fixed=TRUE),grepl("Assign to Renamed",html),
    grepl("Review",html),!grepl("Done",html),length(opts$followups[[proposed]])==1L)
  input <- list(plan_link=ids[1])
  stopifnot(is.null(plan_link_inputs(opts,input)$link$assignments))
  control <- paste0("plan_assign_",ids[1],"_",proposed)
  input[[control]] <- "3"
  reject(plan_link_inputs(opts,input))
  input[[control]] <- "2"
  # Preview started with the other passage selected. Switching to this one
  # also makes the original passage available to move to the second output.
  input[[paste0("plan_route_",alternate)]] <- "move_2"
  previous <- remember_plan_choices(plan_link_preview(db,d,alternate),input,1:2)
  check_restored <- function(expected,rows=1:2) {
    html <- as.character(plan_link_controls(preview(),previous=previous,rows=rows))
    stopifnot(grepl('value="2" selected',html,fixed=TRUE)==expected,
              grepl('value="move_2" selected',html,fixed=TRUE)==expected)
  }
  # A new row with the same name and position is still a different destination.
  check_restored(TRUE)
  check_restored(FALSE,c(1L,3L))
  # A separate group's new start and follow-up do not change this choice.
  unrelated <- list(planned_key="draft:separate",planned_label="Separate child")
  plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="passage",group_id=g5,destinations=list(unrelated)),c(list(kind="feed"),unrelated))))
  check_restored(TRUE)
  pick <- plan_link_inputs(opts,input)
  input$plan_link <- "none"
  stopifnot(is.null(plan_link_inputs(opts,input)$link),pick$link$assignments[[proposed]]$target==2L)
  input$plan_link <- ids[1]
  wrong <- pick
  names(wrong$link$assignments) <- item(future[[1]])$planned_id
  count <- nrecords()
  reject(commit(d,wrong))
  plan_change(db,ids[2],item(ids[2])$revision,list(notes="Other tab"),"Edited")
  check_restored(FALSE)
  reject(commit(d,pick))
  previous <- remember_plan_choices(preview(),input,1:2)
  pick <- plan_link_inputs(preview(),input)
  extra <- plan_write(db,list(op="save",mode="new",rows=list(list(kind="feed",planned_id=proposed))))$ids[[1]]
  check_restored(FALSE)
  before <- activity()
  reject(commit(d,pick))
  stopifnot(nrecords()==count,activity()==before,item(ids[1])$status=="pending",
    item(ids[2])$planned_id==proposed,require_group(db,origin)$quantity==5L)
  pick <- plan_link_inputs(preview(),input)
  key <- new_id(db)
  result <- commit_batch(c(ids[2],extra,alternate),d,pick,key)
  target <- result$children[[2]]$group_id
  stopifnot(item(ids[1])$event_id==result$event_id,item(ids[1])$group_id==origin,
    item(alternate)$group_id==target,item(alternate)$status=="pending",
    item(ids[2])$group_id==target,item(extra)$group_id==target,item(ids[2])$status=="pending",
    item(ids[3])$planned_id==unchanged,is.null(item(ids[3])$group_id),item(ids[4])$planned_id==proposed,
    identical(plan_log(db,ids[2])[[1]]$before$notes,"Other tab"),
    plan_log(db,ids[2])[[1]]$before$planned_id==proposed,plan_log(db,ids[2])[[1]]$after$group_id==target,
    commit(d,pick,key)$event_id==result$event_id,nrow(query(db,"PRAGMA foreign_key_check"))==0L)

  # The unused proposal is now history. The unresolved follow-up still
  # reserves the other name, which also belongs to its actual destination.
  stopifnot(!"proposed" %in% planned_label_keys(db),"unchanged" %in% planned_label_keys(db))
  check_labels(db,list(list(label="Proposed")))
  replacement <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="feed",planned_label="proposed"))))$ids[[1]]
  stopifnot(item(replacement)$planned_id!=proposed,item(ids[1])$destinations[[1]]$label=="Proposed")
  reject(plan_write(db,list(op="task",id=ids[4],revision=item(ids[4])$revision,checked=FALSE)),"Proposed")

  # Archiving frees only the culture's claim. Canceling the remaining
  # follow-up leaves the completed passage's original proposal intact.
  child <- result$children[[1]]$group_id
  save("end",group_id=child,occurred_at=at,quantity=1L)
  archive <- archive_candidates(db)
  claim <- decode(archive$reservations[archive$id==child])[[1]]
  stopifnot(claim$label=="unchanged",claim$needed==2L)
  commit_archive(db,archive,child)
  reject(check_labels(db,list(list(label="Unchanged"))),"reserved")
  plan_write(db,list(op="cancel",id=ids[3],revision=item(ids[3])$revision))
  check_labels(db,list(list(label="Unchanged")))
  stopifnot(item(ids[1])$destinations[[2]]$label=="Unchanged",item(ids[3])$planned_id==unchanged)

  # Void returns the proposal to Pending and removes its actual destination.
  # A competing plan must release a reused name before that can happen.
  linked_plan <- plan_write(db,list(op="save",mode="new",rows=list(list(kind="passage",group_id=origin,
    destinations=list(list(planned_label="Own"),list(planned_label="Unused"))))))$ids[[1]]
  actual <- save("passage",group_id=origin,harvested=1L,occurred_at=at,outputs=list(
    list(label="Own",quantity=1L,vessel_id=vessel,mode="ratio",dose=10)))
  link(linked_plan,actual$event_id)
  reused <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="observe",planned_label="Unused"))))$ids[[1]]
  reject(preview_void(db,actual$event_id),"Unused")
  plan_write(db,list(op="cancel",id=reused,revision=1L))
  commit_void(db,preview_void(db,actual$event_id))
  stopifnot(item(linked_plan)$status=="pending",all(c("own","unused") %in% planned_label_keys(db)))

  # Duplicating a completed item schedules new work without copying the record link.
  linked <- item(one)
  copy <- plan_write(db,list(op="save",mode="duplicate",
    rows=list(linked[c("id","revision","plan_id",plan_fields)])))$ids[[1]]
  stopifnot(item(copy)$status=="pending",is.null(item(copy)$event_id),is.null(item(copy)$performed_at),
            item(copy)$group_id==source,item(one)$event_id==confirmed$event_id,item(one)$status=="completed")

  # An edit that closes a group must review pending work in the same transaction.
  edit_form <- function(receipt) {
    owner <- group_snapshot(db,receipt$entity_id)
    t <- edit_target(db,receipt$event_id,owner)
    list(kind=receipt$kind,event_id=receipt$event_id,group=owner,target=t,version=change_version(db),
         destination_ids=vapply(t$detail$children,`[[`,"","group_id"))
  }
  ending <- group("Closing")
  partial <- save("end",group_id=ending,occurred_at=at,quantity=1L)
  waiting <- add("task",ending)
  cancel <- add("observe",ending)
  keep <- add("feed",ending)
  f <- edit_form(partial)
  close_all <- list(fields=list(list(field="quantity",replacement_quantity=5L)))
  review <- review_edit(db,f,close_all)
  stopifnot(review$required,length(review$links$affected)==3L,!length(review$links$targets),
            grepl("Needs review",as.character(plan_link_controls(review$links))),
            !item(waiting)$needs_review,require_group(db,ending)$quantity==4L)
  input <- stats::setNames(list("cancel","keep"),paste0("plan_route_",c(cancel,keep)))
  routes <- plan_link_inputs(review$links,input)$routes
  plan_change(db,keep,1L,list(notes="Changed in another tab"),"Edited")
  reject(commit_edit(db,f,close_all,ctx,routes))
  stopifnot(item(cancel)$status=="pending",!item(waiting)$needs_review,require_group(db,ending)$quantity==4L)
  routes <- plan_link_inputs(review_edit(db,f,close_all)$links,input)$routes
  late <- add("task",ending)
  commit_edit(db,f,close_all,ctx,routes)
  stopifnot(require_group(db,ending)$status=="ended",item(waiting)$needs_review==1L,
            item(late)$needs_review==1L,item(cancel)$status=="canceled",
            !item(keep)$needs_review,item(keep)$group_id==ending)

  # A corrected split can also close the source and route to an active successor.
  parent <- group("Split source")
  split <- save("split_group",group_id=parent,occurred_at=at,
    outputs=list(list(label="Left",quantity=1L),list(label="Right",quantity=1L)))
  task <- add("task",parent)
  f <- edit_form(split)
  edits <- list(branch=f$target$detail$operation,dest_ids=1:2)
  edits$branch$outputs[[1]]$quantity <- 4L
  links <- review_edit(db,f,edits)$links
  stopifnot(identical(links$targets,c("Left","Right")))
  move <- stats::setNames(list("move_2"),paste0("plan_route_",task))
  commit_edit(db,f,edits,ctx,plan_link_inputs(links,move)$routes)
  stopifnot(item(task)$group_id==split$children[[2]]$group_id,!item(task)$needs_review)

  # Copying a scheduled passage to successors keeps its anonymous follow-ups
  # on the first branch. A deliberately named planned group stays shared.
  parent <- group("Before split")
  ids <- unlist(plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="passage",group_id=parent,destinations=list(
      list(planned_key="draft:1"),list(planned_label="Shared"))),
    list(kind="task",title="Review first branch",planned_key="draft:1"))))$ids)
  first <- item(ids[1])
  d <- draft("split_group",group_id=parent,occurred_at=at,
    outputs=list(list(label="Branch A",quantity=1L),list(label="Branch B",quantity=1L)))
  route <- list(id=first$id,revision=first$revision,action="copy",targets=1:2)
  split <- commit(d,list(routes=list(route)))
  copy <- item(query(db,"SELECT item_id FROM plan_history WHERE source_id=?",first$id)$item_id)
  stopifnot(item(first$id)$group_id==split$children[[1]]$group_id,
    copy$group_id==split$children[[2]]$group_id,
    item(ids[2])$planned_id==first$destinations[[1]]$planned_id,
    copy$destinations[[1]]$planned_id!=first$destinations[[1]]$planned_id,
    identical(copy$destinations[[2]],first$destinations[[2]]))
  edit <- copy[c("id","revision",plan_fields)]
  edit$destinations[[1]]$planned_label <- "Branch B only"
  plan_write(db,list(op="save",mode="edit",rows=list(edit)))
  stopifnot(item(copy$id)$destinations[[1]]$label=="Branch B only",
    identical(item(first$id)$destinations,first$destinations),
    grepl("Destination 1 · Branch A",item(ids[2])$group_label,fixed=TRUE))

  # Treat offers a companion reading only for the exact group and performed day.
  observed <- group("Scheduled observation")
  earlier <- add("observe",observed)
  today <- add("observe",observed)
  plan_change(db,today,1L,list(day="2026-01-08"),"Moved")
  d <- draft("treat",group_id=observed,occurred_at=at,treatment="Example",confluence_pct=55)
  manual <- plan_link_preview(db,d)
  controls <- as.character(plan_link_controls(manual,today="2026-01-08"))
  selected_reading <- function(id,...) {
    html <- as.character(plan_link_controls(plan_link_preview(db,d),today="2026-02-01",performed="2026-01-08",...))
    grepl(paste0('value="',id,'" selected'),html,fixed=TRUE)
  }
  chosen <- plan_link_key(item(earlier))
  stopifnot(selected_reading(today,group=observed),selected_reading("none",group="other"),
            selected_reading("none",group=observed,observation_key="none"),
            selected_reading(earlier,group=observed,observation_key=chosen))
  stopifnot(grepl("Today · 1",controls),grepl("Today · Scheduled observation",controls),
            regexpr(paste0('value="',today),controls)<regexpr(paste0('value="',earlier),controls),
            !grepl("Today",as.character(plan_link_controls(manual,today="2026-02-01"))),
            is.null(plan_link_inputs(manual,list())),
            identical(plan_link_inputs(manual,list(plan_observation_link=today))$observation$id,today))
  reject(plan_link_preview(db,d,today))

  # A second tab postpones the manual choice during Back to edit. Neither
  # the revised item nor the remaining same-day suggestion should be selected.
  plan_change(db,earlier,item(earlier)$revision,list(day="2026-01-09"),"Moved")
  stopifnot(selected_reading("none",group=observed,observation_key=chosen),
            selected_reading(earlier,group=observed,observation_key=plan_link_key(item(earlier))))

  # Record now fixes the observation even if an earlier selection is supplied.
  row <- plan_record_group(db,item(today))
  direct <- function() quick_session(db,list(row),list(item(today)))
  reading <- list(id=observed,performed_day="2026-01-08",performed_mode="day",
                  confluence_pct=55,observe_link=earlier)
  record <- function(f) save_quick_entries(db,f,list(reading),"UTC",ctx)[[1]]
  opened <- direct()
  count <- nrecords()
  plan_change(db,today,item(today)$revision,list(notes="Updated"),"Edited")
  reject(record(opened))
  stopifnot(nrecords()==count,item(today)$status=="pending")
  saved <- record(direct())
  stopifnot(item(today)$event_id==saved$event_id,item(earlier)$status=="pending")
  reject(plan_record_group(db,item(today)),"pending")

  # Look up the linked event, even after a correction or another observation.
  view <- function(id,revision=item(id)$revision)
    plan_performed_record(db,list(id=id,revision=revision),"UTC")$html
  reject(view(earlier),"no linked record")
  done <- add("task",observed)
  plan_write(db,list(op="task",id=done,revision=1L,checked=TRUE))
  reject(view(done),"no linked record")
  reject(view(today,opened$scheduled[[observed]]$revision),"changed")
  save("correct",group_id=observed,event_id=saved$event_id,field="confluence_pct",replacement_pct=62)
  save("observe",group_id=observed,occurred_at="2026-01-09",confluence_pct=81)
  actual <- view(today)
  stopifnot(grepl("62% confluence",actual),grepl("Performed 2026-01-08",actual),
            !grepl("81%|55%|data-correct-id|<button",actual))

  # A Freeze item can link to a combined event owned by another pooled source.
  parent <- function(label) save("register_group",label=label,quantity=2L,passage=1L,
    cell_line_id=line,vessel_id=vessel)$entity_id
  pool <- parent("Pool primary")
  secondary <- parent("Pool secondary")
  freeze <- add("freeze",secondary)
  combined <- save("passage",group_id=pool,occurred_at=at,harvested=1L,
    additional_pooled_sources=list(list(group_id=secondary,harvested=1L)),
    freeze=list(label="Joint <stock>",vials=2L),
    outputs=list(list(label="Combined child",quantity=1L,vessel_id=vessel,mode="ratio",dose=2)))
  link(freeze,combined$event_id)
  actual <- view(freeze)
  stopifnot(grepl("Freeze &amp; Passage",actual,fixed=TRUE),
            grepl("Pool primary + Pool secondary",actual,fixed=TRUE),
            grepl("Combined child",actual),grepl("Joint &lt;stock&gt;",actual,fixed=TRUE))

  # Removing unused stock reopens the secondary source's plan. The vial
  # balance still belongs to the primary source that owns the passage.
  f <- edit_form(combined)
  edits <- list(branch=f$target$detail$operation,dest_ids=1L)
  edits$branch$freeze <- NULL
  review <- review_edit(db,f,edits)
  reopened <- Filter(function(i) i$metric=="Linked Freeze item",review$impact)
  vials <- Filter(function(i) i$metric=="Vials remaining",review$impact)
  stopifnot(length(reopened)==1L,identical(reopened[[1]]$group_id,secondary),
            identical(reopened[[1]]$label,"Pool secondary"),identical(reopened[[1]]$plan_item_id,freeze),
            reopened[[1]]$previous=="Completed",reopened[[1]]$replacement=="Pending",
            length(vials)==1L,identical(vials[[1]]$group_id,pool),
            grepl(substr(freeze,1,8),as.character(review_edit_ui(review,"UTC")),fixed=TRUE))
  mcp <- list(channel="mcp",client="Plan link test")
  clear <- list(kind="correct",group_id=pool,event_id=combined$event_id,field="freeze",clear_value=TRUE)
  preview <- dispatch_tool(db,"preview_operation",object(operation=clear),mcp)
  stopifnot(identical(preview$changes$impact,review$impact),item(freeze)$status=="completed",
            identical(read_detail(db,combined$event_id)$stock_id,combined$stock_id))
  saved <- dispatch_tool(db,"commit_operation",object(draft_id=preview$draft_id,request_id=new_id(db)),mcp)
  groups <- query(db,"SELECT group_id FROM correction_groups WHERE event_id=?",saved$event_id)$group_id
  reopened <- item(freeze)
  stopifnot(setequal(groups,c(pool,secondary)),identical(read_detail(db,saved$event_id)$changes$impact,review$impact),
            reopened$status=="pending",reopened$needs_review==1L,
            identical(reopened$group_id,secondary),is.null(reopened$event_id),
            is.null(read_detail(db,combined$event_id)$stock_id))
  # End and history edits route pending items through the same dependency guard.
  root <- group("End route")
  branch <- list(planned_key="draft:branch",planned_label="Future branch")
  chain <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="passage",group_id=root,destinations=list(branch)),c(list(kind="feed"),branch))))$ids
  d <- draft("end",group_id=root,occurred_at=at,quantity=5L)
  schedule <- plan_link_preview(db,d)
  stopifnot(chain[[1]] %in% schedule$protected,
            grepl("remove or reassign",as.character(plan_link_controls(schedule))))
  cancel <- list(routes=list(list(id=chain[[1]],revision=1L,action="cancel")))
  reject(commit(d,cancel),"Remove or reassign")
  stopifnot(item(chain[[1]])$status=="pending",require_group(db,root)$quantity==5L)
  plan_write(db,list(op="cancel",id=chain[[2]],revision=1L))
  commit(d,cancel)
  stopifnot(item(chain[[1]])$status=="canceled")

  # Reopening a linked start restores its own reservation before removing the culture.
  for (kind in c("register_group","thaw")) {
    name <- paste("Void",kind)
    id <- plan_write(db,list(op="save",mode="new",rows=list(
      list(kind=kind,destinations=list(list(planned_label=name))))))$ids[[1]]
    op <- list(kind=kind,label=name,cell_line_id=line,vessel_id=vessel,quantity=1L)
    if (kind=="thaw") op <- c(op,list(vials=1L,occurred_at=at))
    d <- dispatch_tool(db,"preview_operation",list(operation=op),c(ctx,list(plan_item=id)))
    record <- commit(d,plan_link_inputs(plan_link_preview(db,d,id),list(plan_link=id)))
    review <- preview_void(db,record$event_id)
    stopifnot(item(id)$status=="completed",require_group(db,record$entity_id)$label==name)
    commit_void(db,review)
    stopifnot(item(id)$status=="pending",is.null(item(id)$event_id),
      label_keys(name) %in% planned_label_keys(db),!record$entity_id %in% stored_group_labels(db)$id)
  }

  # A named Thaw can use its own reservation only if the link is confirmed.
  thaw_ref <- list(planned_key="draft:thaw",planned_label="Thaw target")
  thaw_ids <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="thaw",destinations=list(thaw_ref)),c(list(kind="feed"),thaw_ref))))$ids
  thaw_item <- item(thaw_ids[[1]])
  request <- list(operation=list(kind="thaw",label="Thaw target",cell_line_id=line,
    vessel_id=vessel,vials=1L,quantity=1L,occurred_at=at))
  reject(dispatch_tool(db,"preview_operation",request,ctx),"reserved")
  reject(dispatch_tool(db,"preview_operation",request,c(ctx,list(plan_item=thaw_ids[[2]]))),"reserved")
  d <- dispatch_tool(db,"preview_operation",request,c(ctx,list(plan_item=thaw_item$id)))
  reject(commit(d),"reserved")
  preview <- plan_link_preview(db,d,thaw_item$id)
  inputs <- list(plan_link=thaw_item$id)
  inputs[[plan_assignment_key(thaw_item,thaw_item$destinations[[1]])]] <- "1"
  thawed <- commit(d,plan_link_inputs(preview,inputs))
  follow <- thaw_ids[[2]]
  stopifnot(item(thaw_item$id)$status=="completed",item(follow)$group_id==thawed$entity_id,
    plan_assignment_origins(db)[[follow]]==thaw_item$destinations[[1]]$planned_id)
  plan_change(db,follow,item(follow)$revision,list(notes="Updated"),"Edited")
  stopifnot(!is.null(plan_assignment_origins(db)[[follow]]))
  # Manually leaving and then returning to the same group is a new choice.
  plan_change(db,follow,item(follow)$revision,list(group_id=other),"Edited")
  plan_change(db,follow,item(follow)$revision,list(group_id=thawed$entity_id),"Edited")
  stopifnot(is.null(plan_assignment_origins(db)[[follow]]))

  # Correct a linked Thaw without moving its pending follow-up.
  thaw_ref$planned_label <- "T01"
  thaw_ids <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="thaw",destinations=list(thaw_ref)),c(list(kind="feed"),thaw_ref))))$ids
  start <- thaw_ids[[1]]
  request$operation$label <- "T10"
  d <- dispatch_tool(db,"preview_operation",request,c(ctx,list(plan_item=start)))
  record <- commit(d,plan_link_inputs(plan_link_preview(db,d,start),list(plan_link=start)))
  follow <- item(thaw_ids[[2]])
  correct_label <- function(name) draft("correct",group_id=record$entity_id,event_id=record$event_id,
    field="group_label",replacement_text=name)
  reject(correct_label("Thaw target"),"already uses")
  commit(correct_label("T01"))
  stopifnot(group_snapshot(db,record$entity_id)$label=="T01",!is.null(follow$planned_id),
    follow$status=="pending",identical(item(follow$id),follow))

  # A new plan reusing the same name has a different reservation.
  commit(correct_label("T10"))
  plan_write(db,list(op="cancel",id=follow$id,revision=follow$revision))
  new_start <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="thaw",destinations=list(thaw_ref)))))$ids[[1]]
  stopifnot(item(new_start)$destinations[[1]]$planned_id!=follow$planned_id)
  reject(correct_label("T01"),"reserved")
}
test_plan_links()
cat("PASS: plan preview links, late links, routing, copy, stale rollback, replay and review.\n")
