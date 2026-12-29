source("src/load.R")

test_mcp_plans <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Plan tests")
  call <- function(name,...) dispatch_tool(db,name,decode(json(list(...))),ctx)
  pre <- function(...) call("preview_plan_changes",changes=list(...))
  commit <- function(d,key=new_id(db)) call("commit_operation",draft_id=d$draft_id,request_id=key)
  save <- function(...) commit(call("preview_operation",operation=list(...)))
  item <- function(id) plan_item(db,id)
  state <- function() lapply(c("plans","plan_items","plan_history","planned_groups","plan_destinations",
                              "events","operation_results","change_state"),function(t) DBI::dbReadTable(db,t))
  reject <- function(expr,pattern=NULL) {
    old <- state()
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),identical(old,state()))
    if (!is.null(pattern) && !grepl(pattern,err$message)) stop(err$message)
  }
  line <- save(kind="register_cell_line",name="Demo")$entity_id
  vessel <- save(kind="register_vessel",name="Example",unit="dish")$entity_id
  register <- function(label) save(kind="register_group",label=label,quantity=3L,
    cell_line_id=line,vessel_id=vessel)$entity_id
  g <- register("G1")
  h <- register("G2")
  add <- function(kind,... ) list(action="create",kind=kind,...)
  monday <- "2027-01-04"
  tuesday <- "2027-01-05"
  old <- state()
  d <- pre(add("observe",planned_key="child",day=tuesday,plan_key="visits"),
    add("passage",group_id=g,day=monday,plan_key="starts",plan_name="Starts",
        destinations=list(list(planned_key="child",planned_label="G3"),list(planned_key="sibling")),
        amounts=list(harvested=1L,outputs=list(list(quantity=2L,mode="ratio",dose=4),object()))),
    add("passage",planned_key="child",day=tuesday,plan_key="starts",
        destinations=list(list(planned_key="grandchild"))),
    add("feed",planned_key="grandchild",plan_key="visits"))
  stopifnot(identical(old,state()),d$total==4L)
  v <- change_version(db)
  result <- commit(d,"create")
  new <- result$created
  child <- new$groups$child
  ids <- new$ids
  stopifnot(item(ids[[1]])$planned_id==child,item(ids[[2]])$destinations[[1]]$planned_id==child,
    item(ids[[4]])$planned_id==new$groups$grandchild,length(new$plans)==2L,
    item(ids[[3]])$plan_name=="Starts",is.null(item(ids[[2]])$amounts$outputs[[2]]),
    identical(json(commit(d,"create")),json(result)),change_version(db)==v,plan_version(db)==4L)
  reject(commit(d),"different request")
  reject(pre(add("thaw",destinations=list(list(planned_label="G3")))),"already uses")
  reject(pre(add("feed",planned_key="missing")))
  reject(pre(add("observe",group_id=g,planned_id=child)))
  reject(pre(add("feed",days=list(monday,monday))))
  reject(pre(add("passage",group_ids=list(g,h))))
  a <- pre(add("feed",plan_id=new$plans$visits,group_ids=list(g,h),days=list(monday,tuesday)))
  saved <- commit(a)$created$ids
  stopifnot(length(saved)==4L,item(saved[[4]])$plan_id==new$plans$visits)
  days <- as.list(as.character(as.Date(monday)+0:49))
  bulk <- add("observe",group_ids=list(g,h),days=days)
  stopifnot(pre(bulk)$total==100L)
  reject(pre(bulk,add("task",title="Extra")),"101")
  reject(pre(add("register_group",amounts=list(seed_live_per_ml=10))))
  for (kind in setdiff(names(plan_kinds),"task")) stopifnot(pre(add(kind))$total==1L)
  cat("PASS: MCP creation, branches, append, quantities, limits, replay and untouched previews.\n")

  change <- function(action,id,...) list(action=action,item_id=id,...)
  first <- ids[[2]]
  move <- change("postpone",first,offset_days=2L)
  err <- tryCatch(pre(move),cultr_error=identity)
  stopifnot(err$code=="CONFLICT",err$details$conflicts[[1]]$id==ids[[1]])
  old <- state()
  mixed <- pre(move,change("edit",ids[[1]],day="2027-01-07",suggested=TRUE),
    change("cancel",saved[[1]]),add("task",title="Review",notes="Keep",day=monday,time="09:00"))
  stopifnot(identical(old,state()),mixed$total==5L)
  task <- commit(mixed)$created$ids[[1]]
  stopifnot(item(first)$day=="2027-01-06",item(ids[[1]])$day=="2027-01-07",
            item(saved[[1]])$status=="canceled")
  reject(pre(change("cancel",first)),"reassign")
  reject(pre(change("cancel",task),change("edit",first,day="2027-01-11")),"precede")
  reject(pre(change("edit",task,clear=list("day"),day=tuesday)))
  commit(pre(change("edit",task,clear=list("day")),change("restore",saved[[1]])))
  stopifnot(is.null(item(task)$time),is.null(item(task)$day),item(task)$notes=="Keep",
            item(saved[[1]])$status=="pending")
  commit(pre(change("complete_task",task)))
  stopifnot(item(task)$status=="completed")
  commit(pre(change("reopen_task",task)))
  commit(pre(list(action="transfer",item_ids=list(task),target_plan_id=new$plans$visits)))
  stopifnot(item(task)$status=="pending",item(task)$plan_id==new$plans$visits)
  stale <- pre(change("edit",task,day=tuesday))
  commit(pre(list(action="rename",plan_id=new$plans$visits,plan_name="Follow-up")))
  reject(commit(stale),"changed")
  copies <- commit(pre(list(action="duplicate",item_ids=list(first,ids[[1]]),offset_days=7L,combine=TRUE)))$created$ids
  stopifnot(item(copies[[1]])$day=="2027-01-13",item(copies[[2]])$planned_id!=child,
            item(copies[[2]])$planned_id==item(copies[[1]])$destinations[[1]]$planned_id)
  commit(pre(change("cancel",copies[[1]]),change("edit",copies[[2]],group_id=h)))
  stopifnot(item(copies[[2]])$group_id==h,is.null(item(copies[[2]])$planned_id))
  cancel <- list(action="cancel",plan_id=new$plans$visits)
  stale <- pre(cancel)
  commit(pre(add("task",title="Added",plan_id=new$plans$visits)))
  reject(commit(stale),"changed")
  a <- commit(pre(cancel))
  stopifnot(commit(pre(list(action="restore",plan_id=new$plans$visits)))$total==a$total)
  old <- item(first)
  commit(pre(change("edit",first,destinations=lapply(rev(old$destinations),function(i)list(planned_id=i$planned_id)))))
  stopifnot(item(first)$amounts$outputs[[2]]$quantity==2L,is.null(item(first)$amounts$outputs[[1]]))
  cat("PASS: mixed actions, cross-plan dependencies, membership, cancel, restore, duplicate and tasks.\n")

  # A destination with no previous follow-ups can gain its first one during an edit.
  entry <- commit(pre(add("passage",day=monday,destinations=list(list(planned_key="D")))))$created
  dst <- entry$groups$D
  drop <- change("edit",entry$ids[[1]],clear=list("destinations"))
  replace <- change("edit",entry$ids[[1]],destinations=list(list(planned_key="other")))
  follow <- add("feed",planned_id=dst,day=tuesday)
  old <- state()
  err <- tryCatch(pre(drop,follow),cultr_error=identity)
  stopifnot(identical(old,state()),err$code=="CONFLICT",err$details$total==1L,
            err$details$conflicts[[1]]$planned_id==dst,err$details$conflicts[[1]]$kind=="feed")
  reject(pre(follow,replace),"reassign")
  standalone <- commit(pre(add("observe",planned_label="Separate",day=tuesday)))$created$ids[[1]]
  reject(pre(drop,change("edit",standalone,planned_id=dst)),"reassign")
  # A replacement start in another plan is sufficient. Recheck it at commit.
  other <- commit(pre(add("thaw",day=monday,destinations=list(list(planned_id=dst)))))$created$ids[[1]]
  valid <- pre(drop,follow)
  commit(pre(change("cancel",other)))
  reject(commit(valid))
  saved <- commit(pre(drop,follow,change("restore",other),change("edit",standalone,notes="Standalone")))
  stopifnot(!length(item(entry$ids[[1]])$destinations),item(saved$created$ids[[1]])$planned_id==dst,
            item(standalone)$group_label=="Separate",item(standalone)$notes=="Standalone")
  cat("PASS: first follow-up and removal of its start are checked against the final schedule.\n")

  branches <- commit(pre(add("passage",day=monday,destinations=list(list(planned_key="A"),list(planned_key="B"))),
    add("feed",planned_key="A",day=tuesday),add("feed",planned_key="B",day=tuesday)))$created
  start <- branches$ids[[1]]
  feed <- branches$ids[[2]]
  branch_a <- list(planned_id=branches$groups$A)
  branch_b <- list(planned_id=branches$groups$B)
  old_label <- item(feed)$group_label
  cancel_feed <- change("cancel",feed)
  review <- function(d,action) {
    row <- Filter(function(r) r$action==action,d$changes)
    stopifnot(length(row)==1L)
    row[[1]]
  }
  for (dest in list(list(branch_b,branch_a),list(branch_b))) {
    d <- pre(cancel_feed,change("edit",start,destinations=dest))
    shown <- review(d,"Canceled")
    stopifnot(shown$before$group_label==old_label,shown$after$group_label!=old_label,
              shown$context$planned_id==branches$groups$A,shown$items[[1]]$id==feed)
  }
  branch_a$planned_label <- "Proposed A"
  name <- change("edit",start,destinations=list(branch_a,branch_b),suggested=TRUE)
  indirect <- review(pre(name),"Named destination")
  stopifnot(indirect$suggested,indirect$before$group_label==old_label,indirect$after$group_label=="Proposed A")
  d <- pre(name,cancel_feed)
  shown <- review(d,"Canceled")
  stopifnot(d$total==2L,!shown$suggested,shown$before$group_label==old_label,
            shown$after$status=="canceled",shown$after$group_label=="Proposed A",item(feed)$status=="pending")
  commit(d)
  stopifnot(item(feed)$status=="canceled",item(branches$ids[[3]])$status=="pending")
  cat("PASS: review preserves original branch labels, explicit cancellations and suggested names.\n")

  parent <- register("Branch")
  planned <- commit(pre(
    add("passage",group_id=parent,destinations=list(list(planned_key="A",planned_label="Proposed"),
                                                   list(planned_key="B",planned_label="Second"))),
    add("observe",planned_key="A"),add("feed",planned_key="B"),
    add("task",title="Check",group_id=parent),add("feed",group_id=parent)))$created
  p <- unlist(planned$ids)
  branch <- list(kind="passage",group_id=parent,occurred_at=monday,harvested=1L,outputs=list(
    list(label="Second",vessel_id=vessel,quantity=1L,mode="ratio",dose=10),
    list(label="Actual",vessel_id=vessel,quantity=1L,mode="ratio",dose=10)))
  schedule <- list(item_id=p[1],assignments=list(list(planned_id=planned$groups$A,destination="Actual")),
    routes=list(list(item_id=p[4],action="copy",destinations=list("Actual","Second"))))
  preview <- function(s) call("preview_operation",operation=branch,schedule=s)
  bad <- schedule
  bad$assignments[[1]]$destination <- "Proposed"
  reject(preview(bad),"destination")
  bad <- schedule
  bad$routes[[1]]$item_id <- p[1]
  reject(preview(bad),"affected")
  old <- state()
  d <- preview(schedule)
  stopifnot(identical(old,state()),length(d$schedule)==4L)
  commit(pre(change("edit",p[2],notes="New")))
  reject(commit(d),"changed")
  d <- preview(schedule)
  extra <- commit(pre(add("observe",group_id=parent)))$created$ids[[1]]
  reject(commit(d),"changed")
  done <- commit(preview(schedule))
  actual <- done$children[[2]]$group_id
  stopifnot(item(p[1])$event_id==done$event_id,item(p[2])$group_id==actual,
    item(p[3])$planned_id==planned$groups$B,item(p[4])$group_id==actual,item(p[5])$needs_review==1L,
    item(extra)$needs_review==1L)
  commit(pre(change("keep",p[5]),change("assign",p[3],group_id=actual),change("assign",extra,group_id=parent)))
  stopifnot(item(p[5])$needs_review==0L,item(p[3])$group_id==actual,item(extra)$needs_review==0L)
  recorded <- save(kind="observe",group_id=parent,occurred_at=tuesday,confluence_pct=50)
  reason <- "Reconcile the remaining visits"
  commit(call("preview_plan_changes",reason=reason,changes=list(
    change("link",extra,event_id=recorded$event_id),change("cancel",p[5]))))
  stopifnot(identical(plan_log(db,extra)[[1]]$reason,reason),identical(plan_log(db,p[5])[[1]]$reason,reason))
  reject(pre(change("link",p[2],event_id=recorded$event_id)),"already")
  both <- commit(pre(add("treat",group_id=parent),add("observe",group_id=parent)))$created$ids
  treatment <- list(kind="treat",group_id=parent,occurred_at=tuesday,treatment="Sample",confluence_pct=55)
  done <- commit(call("preview_operation",operation=treatment,schedule=list(
    item_id=both[[1]],observation_item_id=both[[2]])))
  stopifnot(item(both[[1]])$event_id==done$event_id,item(both[[2]])$event_id==done$observation_event_id)
  cat("PASS: explicit links, companion, follow-ups, route choices, changed membership and Needs review.\n")

  # A follow-up may appear before its unnamed start in the client's list.
  forward <- pre(add("feed",planned_key="Later"),
    add("thaw",destinations=list(list(planned_key="Later"))))
  stopifnot(commit(forward)$total==2L)
  standalone <- commit(pre(add("observe",planned_key="One"),
    add("feed",planned_key="One",planned_label="Future")))$created
  stopifnot(pre(change("assign",standalone$ids[[1]],group_id=g))$total==2L)

  # Resolve planned group membership once the rest of the proposal is in place.
  target <- register("Assigned")
  visits <- commit(pre(add("feed",day=monday,planned_key="D",planned_label="Future D"),
    add("observe",planned_key="D",day=tuesday,plan_key="later"),
    add("feed",planned_key="D"),add("observe",planned_key="D"),add("observe",group_id=h)))$created
  v <- unlist(visits$ids)
  pending <- visits$groups$D
  commit(pre(change("cancel",v[2])))
  assign <- change("assign",v[1],group_id=target)
  reject(pre(assign,change("assign",v[3],group_id=g)),"same schedule item")
  reject(pre(assign,change("cancel",v[1])),"same schedule item")
  batch <- list(add("observe",planned_id=pending),change("restore",v[2]),
    change("duplicate",v[1],offset_days=2L),change("cancel",v[3]),
    change("edit",v[4],group_id=g),change("edit",v[5],planned_id=pending))
  old <- state()
  first <- do.call(pre,c(list(assign),batch))
  last <- do.call(pre,c(batch,list(assign)))
  stopifnot(identical(old,state()),first$total==7L,identical(first$changes,last$changes),
            identical(first$warnings,last$warnings))
  created <- commit(first)$created$ids
  for (id in c(v[c(1,2,5)],unlist(created))) {
    row <- item(id)
    stopifnot(row$status=="pending",is.null(row$planned_id),identical(row$group_id,target))
  }
  stopifnot(length(created)==2L,item(v[3])$status=="canceled",item(v[3])$planned_id==pending,
            item(v[4])$group_id==g)
  # A separate write between preview and confirmation still requires a fresh draft.
  pending <- standalone$groups$One
  assign <- change("assign",standalone$ids[[1]],group_id=g)
  extra_visit <- add("observe",planned_id=pending)
  stale <- pre(assign,extra_visit)
  extra_id <- commit(pre(extra_visit))$created$ids[[1]]
  reject(commit(stale),"changed")
  stale <- pre(extra_visit,assign)
  commit(pre(change("edit",extra_id,notes="Revised")))
  reject(commit(stale),"changed")
  # Count each new visit once, even though it is also assigned.
  dates <- as.list(as.character(as.Date(monday)+0:97))
  visits <- add("feed",planned_id=pending,days=dates)
  reject(pre(assign,visits),"101")
  visits$days <- dates[-1]
  stopifnot(pre(visits,assign)$total==100L)
  cat("PASS: final pending assignments, action order, distinct limit and stale previews.\n")

  for (n in c(5L,20L,50L)) {
    group <- commit(pre(add("task",title="Check",days=days[seq_len(n)])))$created
    proposal <- pre(list(action="cancel",item_ids=group$ids[-n]),
                    change("edit",group$ids[[n]],notes="Exception",suggested=TRUE))
    stopifnot(proposal$total==n,length(proposal$changes)==2L,proposal$changes[[1]]$count==n-1L,
      proposal$changes[[2]]$suggested,proposal$changes[[2]]$after$notes=="Exception",
      identical(vapply(proposal$changes[[1]]$items,`[[`,"","id"),unlist(group$ids[-n])))
    save(kind="observe",group_id=h,occurred_at=monday,confluence_pct=55)
    prior <- plan_version(db)
    commit(proposal)
    stopifnot(plan_version(db)==prior+n,item(group$ids[[1]])$status=="canceled",
              item(group$ids[[n]])$notes=="Exception")
  }
  added <- commit(pre(add("task",title="Original")))$created$ids[[1]]
  duplicate <- pre(change("duplicate",added))
  plan_write(db,list(op="save",mode="edit",rows=list(list(id=added,revision=1L,kind="task",title="Changed"))))
  plan_write(db,list(op="save",mode="edit",rows=list(list(id=added,revision=2L,kind="task",title="Original"))))
  reject(commit(duplicate),"changed")
  clear <- pre(change("edit",ids[[1]],clear=list("day")))
  stopifnot("day" %in% names(clear$changes[[1]]$after),is.null(clear$changes[[1]]$after$day))
  stopifnot(length(pre(add("feed",group_id=h,day=monday))$warnings)>0L)
  start <- commit(pre(add("thaw",destinations=list(list(planned_key="Many")))))$created
  commit(pre(add("feed",days=days,planned_id=start$groups$Many),
             add("observe",days=days,planned_id=start$groups$Many)))
  reject(pre(change("cancel",start$ids[[1]])),"101")
  expiring <- pre(add("feed"))
  execute(db,"UPDATE operation_drafts SET expires_at='2000-01-01' WHERE id=?",expiring$draft_id)
  reject(commit(expiring),"expired")
  first <- commit(pre(add("task",title="First",day=monday)))$created
  appended <- commit(pre(change("postpone",first$ids[[1]],offset_days=2L),
    add("task",title="Second",plan_id=first$plans$default,day=tuesday)))$created
  stopifnot(item(first$ids[[1]])$day=="2027-01-06",item(appended$ids[[1]])$day==tuesday)
  commit(pre(add("observe",group_id=g,day=tuesday)))
  stopifnot(length(pre(add("end",group_id=g,day=monday,amounts=list(quantity=3L)))$warnings)>0L)
  separate <- commit(pre(change("transfer",appended$ids[[1]],plan_name="Separate")))
  stopifnot(separate$created$references[["plans:1"]]==item(appended$ids[[1]])$plan_id)
  protected <- commit(pre(add("passage",group_id=parent,destinations=list(list(planned_key="Protected"))),
    add("observe",planned_key="Protected")))$created
  block <- list(routes=list(list(item_id=protected$ids[[1]],action="cancel")))
  reject(call("preview_operation",operation=list(kind="end",group_id=parent,quantity=2L,
    occurred_at="2027-01-06"),schedule=block),"reassign")
  cat("PASS: compact reviews, unrelated writes, source revisions, related limit, warnings and expiry.\n")

  spec <- catalog$preview_plan_changes$inputSchema$properties$changes$items$properties$amounts$properties
  stopifnot(grepl("volume=100",spec$volume_unit$description,fixed=TRUE),
            grepl("in mL",volume_display$description,fixed=TRUE))
  for (kind in c("harvest_cells","harvest_supernatant")) {
    volume <- list(volume=100L,volume_unit="uL")
    collection <- commit(pre(add(kind,amounts=volume)))$created$ids[[1]]
    stopifnot(identical(item(collection)$amounts,volume))
    reject(pre(change("edit",collection,amounts=list(volume_unit="mL"))),"collected volume")
    commit(pre(change("edit",collection,amounts=list(volume_unit="uL",quantity=1L))))
    stopifnot(item(collection)$amounts[["volume"]]==100L)
    commit(pre(change("edit",collection,amounts=list(volume_unit="mL",volume=0.1))))
    updated <- item(collection)$amounts
    stopifnot(updated$volume_unit=="mL",updated[["volume"]]==0.1,updated$quantity==1L)
  }
  outputs <- list(list(quantity=2L,mode="ratio",dose=2,treatment="Example",ongoing=TRUE),
                  list(quantity=3L,mode="ratio",dose=3))
  paired <- commit(pre(add("passage",destinations=list(list(planned_label="One A"),list(planned_label="One B")),
    amounts=list(harvested=1L,outputs=outputs))))$created$ids[[1]]
  original <- item(paired)
  patch <- list(outputs=list(list(quantity=4L),object()))
  edited <- pre(change("edit",paired,amounts=patch))
  outputs[[1]]$quantity <- 4L
  stopifnot(identical(item(paired),original),json(edited$changes[[1]]$after$amounts$outputs)==json(outputs))
  commit(edited)
  stopifnot(json(item(paired)$amounts$outputs)==json(outputs),item(paired)$amounts$harvested==1L)
  reverse <- lapply(rev(original$destinations),function(d) list(planned_id=d$planned_id))
  commit(pre(change("edit",paired,destinations=reverse,amounts=list(outputs=list(list(dose=6),object())))))
  outputs[[2]]$dose <- 6
  stopifnot(json(item(paired)$amounts$outputs)==json(rev(outputs)))
  reject(pre(change("edit",paired,amounts=list(outputs=list(list(quantity=1L))))),"differ in length")
  # Remap first. A new method cannot inherit the previous method's value.
  ordered <- rev(reverse)
  methods <- list(list(mode="live_cells"),list(mode="ratio",quantity=1L))
  switched <- pre(change("edit",paired,destinations=ordered,amounts=list(outputs=methods)))
  proposed <- switched$changes[[1]]$after$amounts$outputs
  stopifnot(is.null(proposed[[1]]$dose),proposed[[1]]$mode=="live_cells",
            proposed[[1]]$treatment=="Example",proposed[[1]]$ongoing,proposed[[2]]$dose==6)
  commit(switched)
  stopifnot(identical(item(paired)$amounts$outputs,proposed))
  fresh <- list(list(mode="live_cells_cm2",dose=4000L),object())
  commit(pre(change("edit",paired,amounts=list(outputs=fresh))))
  stopifnot(item(paired)$amounts$outputs[[1]]$dose==4000L)
  cat("PASS: planned collection units and partial edits across reordered destinations.\n")

  for (kind in c("register_group","freeze")) {
    original <- if (kind=="register_group") list(quantity=2L,seed_live_per_unit=10L) else
      list(vials=2L,cells_per_vial=10L)
    replacement <- if (kind=="register_group") list(quantity=2L,seed_live_per_cm2=20L) else
      list(vials=2L,wells_per_vial=1L,confluence_pct=75L)
    id <- commit(pre(add(kind,amounts=original,notes="Keep")))$created$ids[[1]]
    reject(pre(change("edit",id,amounts=replacement)))
    draft <- pre(change("edit",id,clear=list("amounts"),amounts=replacement))
    diff <- draft$changes[[1]]
    stopifnot(identical(diff$before$amounts,original),identical(diff$after$amounts,replacement),
              identical(item(id)$amounts,original))
    commit(draft)
    stopifnot(identical(item(id)$amounts,replacement),item(id)$notes=="Keep")
    commit(pre(change("edit",id,clear=list("amounts"),amounts=original)))
    stopifnot(identical(item(id)$amounts,original))
    reject(pre(change("edit",id,clear=list("notes","amounts"),notes="Other",amounts=replacement)),"single change")
  }
  cat("PASS: complete quantity replacements switch entry methods in a single draft.\n")

  for (kind in plan_starts) {
    creation <- commit(pre(add(kind,destinations=list(list(planned_key="dst"))),
      add("feed",planned_key="dst")))$created
    start <- creation$ids[[1]]
    follow <- creation$ids[[2]]
    reject(pre(change("assign",start,group_id=h)),"unassigned")
    reject(pre(change("edit",start,group_id=h,clear=list("destinations"))),"unassigned")
    op <- list(kind=kind,cell_line_id=line,vessel_id=vessel,quantity=1L,label=paste("Actual",kind))
    if (kind=="thaw") op <- c(op,list(occurred_at=monday,vials=1L))
    made <- commit(call("preview_operation",operation=op,schedule=list(item_id=start,
      assignments=list(list(planned_id=creation$groups$dst,destination=op$label)))))
    alone <- commit(pre(change("duplicate",follow)))$created$ids[[1]]
    copy <- commit(pre(list(action="duplicate",plan_id=creation$plans$default)))$created$ids
    output <- item(copy[[1]])$destinations[[1]]$planned_id
    stopifnot(is.null(item(copy[[1]])$group_id),is.null(item(copy[[2]])$group_id),
              output!=creation$groups$dst,item(copy[[2]])$planned_id==output,
              item(follow)$group_id==made$entity_id,item(alone)$group_id==made$entity_id)
    commit(pre(change("edit",follow,group_id=g)))
    manual <- commit(pre(list(action="duplicate",plan_id=creation$plans$default)))$created$ids
    stopifnot(item(manual[[2]])$group_id==g)
  }
  copy <- commit(pre(list(action="duplicate",item_ids=as.list(p[c(2,1)]))))$created$ids
  stopifnot(is.null(item(copy[[1]])$group_id),
    item(copy[[1]])$planned_id==item(copy[[2]])$destinations[[1]]$planned_id)
  cat("PASS: duplicate completed starts, partial Passage, explicit assignments and manual overrides.\n")

  warning_group <- register("Timeline")
  visit <- add("feed",group_id=warning_group,day=tuesday,time="10:00")
  commit(pre(visit))
  finish <- function(n,at) add("end",group_id=warning_group,day=tuesday,time=at,amounts=list(quantity=n))
  use <- function(n) add("passage",group_id=warning_group,day=monday,amounts=list(harvested=n))
  stopifnot(length(pre(use(3L))$warnings)==1L,!length(pre(use(2L))$warnings),
    !length(pre(add("end",group_id=warning_group,day=monday))$warnings),
    length(pre(finish(3L,"09:00"))$warnings)==1L,!length(pre(finish(2L,"09:00"))$warnings),
    !length(pre(finish(3L,"11:00"))$warnings),
    !length(pre(add("end",group_id=warning_group,day=tuesday,amounts=list(quantity=3L)))$warnings))
  commit(pre(use(3L)))
  stopifnot(length(pre(add("observe",group_id=warning_group,day=tuesday))$warnings)==1L)
  shared <- register("Two starts")
  start_at <- function(day) add("passage",group_id=shared,day=day,destinations=list(list(planned_key="New")))
  starts <- commit(pre(start_at(monday),start_at("2027-01-06"),add("feed",day=tuesday,planned_key="New")))$created
  perform <- list(kind="passage",group_id=shared,occurred_at=monday,harvested=1L,
    outputs=list(list(label="New group",vessel_id=vessel,quantity=1L,mode="ratio",dose=2)))
  route <- list(item_id=starts$ids[[2]],routes=list(list(item_id=starts$ids[[1]],action="cancel")))
  reject(call("preview_operation",operation=perform,schedule=route),"precede")
  route$assignments <- list(list(planned_id=starts$groups$New,destination="New group"))
  result <- commit(call("preview_operation",operation=perform,schedule=route))
  stopifnot(item(starts$ids[[1]])$status=="canceled",item(starts$ids[[2]])$status=="completed",
    item(starts$ids[[3]])$group_id==result$children[[1]]$group_id)
  pair <- commit(pre(add("thaw",destinations=list(list(planned_key="Limit"))),
    add("observe",planned_key="Limit")))$created
  many <- add("task",title="Example",days=as.list(as.character(as.Date(monday)+0:98)))
  reject(pre(many,change("cancel",pair$ids[[1]])),"101")
  many$days <- many$days[-1]
  reject(pre(many,change("cancel",pair$ids[[1]])),"reassign")
  cat("PASS: source warnings, assignment before cancellation and distinct affected counts.\n")

  originals <- commit(pre(add("task",title="A"),add("task",title="B")))$created$ids
  a <- item(originals[[1]])
  b <- item(originals[[2]])
  open <- pre(change("edit",b$id,title="New title"))
  reject(pre(list(action="rename",plan_id=a$plan_id,plan_name=a$plan_name)),"No schedule changes")
  reject(pre(change("edit",b$id)),"No schedule changes")
  reject(pre(change("edit",a$id,title=a$title)),"No schedule changes")
  changed <- pre(change("edit",a$id,notes="Only this"),change("edit",b$id,title="B"))
  stopifnot(changed$total==1L,commit(changed)$total==1L,item(b$id)$revision==b$revision)
  commit(open)
  stopifnot(item(b$id)$title=="New title")
  same <- change("assign",p[3],group_id=actual)
  reject(pre(same),"No schedule changes")
  open <- pre(change("edit",p[3],notes="Still valid"))
  unchanged <- item(p[3])
  mixed <- pre(same,change("cancel",a$id))
  stopifnot(mixed$total==1L,commit(mixed)$total==1L,identical(item(p[3]),unchanged))
  commit(open)
  stopifnot(item(p[3])$notes=="Still valid")
  cat("PASS: unchanged rows keep their revisions and other previews stay valid.\n")
}

test_mcp_plans()
