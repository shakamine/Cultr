source("src/load.R")
source("src/ui.R")

test_passage_retained_reads <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  api <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="mcp",client="Passage read test"))
  save <- function(kind,...) {
    draft <- api("preview_operation",operation=list(kind=kind,...))
    api("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Dish",unit="dish",area_cm2=10)$entity_id
  register <- function(label) save("register_group",label=label,quantity=3L,passage=2L,
    cell_line_id=line,vessel_id=vessel,started_on="2026-04-01")$entity_id
  output <- function(label) list(list(label=label,vessel_id=vessel,mode="ratio",dose=3,quantity=1L))
  find <- function(rows,id) rows[[match(id,vapply(rows,`[[`,"","id"))]]
  history <- function(group,id) find(api("get_culture_history",group_id=group)$events,id)
  notice <- function(id) as.character(saved_notice_ui(saved_entries(db,id),"UTC"))
  day <- "2026-04-02"
  source <- register("Main")
  observation <- save("observe",group_id=source,occurred_at=day,confluence_pct=30)
  result <- save("passage",group_id=source,occurred_at=day,harvested=1L,retained_label="Backup",
    count_mode="live",concentration=120,volume_ml=1,outputs=output("Main"))
  child <- result$children[[1]]$group_id
  id <- result$event_id
  save("correct",group_id=source,event_id=id,field="source_quantities",
       replacement_quantities=list(list(quantity=2L)))
  save("split_group",group_id=source,occurred_at=day,retained_label="Later",outputs=list())

  # The original source name and transition survive a later rename. Show the
  # corrected balance on both sides of the transfer, even with a reused name.
  transition <- "Source Main → Backup (1 remaining)"
  groups <- api("list_cultures")$cultures
  for (gid in c(source,child)) {
    e <- history(gid,id)
    html <- as.character(history_event(e,find(groups,gid),"UTC"))
    stopifnot(e$owner_label=="Later",e$details$changes$sources[[1]]$label=="Main",
      isTRUE(e$details$changes$rename$transferred),history_operation(e)=="Passage",
      grepl(transition,html,fixed=TRUE),grepl("history-select",html),!grepl("Split off|Regroup",html))
    if (gid==source) stopifnot(grepl("Seeded Main × 1",html))
  }
  stopifnot(grepl(transition,notice(id),fixed=TRUE))
  draft <- history_plan_rows(history_plan_context(db,child,id,"UTC"),day)[[1]]
  stopifnot(draft$kind=="passage",draft$group_id==source,draft$amounts$harvested==2L,
    draft$destinations[[1]]$label=="",!grepl("Backup|retained_label",json(draft)))
  comparison <- compare_data(db,child,"UTC")
  parent <- find(comparison$groups,source)
  seeded <- find(comparison$groups,child)
  stopifnot(identical(parent$event_ids,list(observation$event_id)),!length(seeded$event_ids),
    length(comparison$events)==1L,
    parent$density[[1]]$kind=="passage",seeded$density[[1]]$kind=="seeding")
  snapshot <- export_snapshot(db,child,"ancestors")
  entry <- find(snapshot$records,id)
  stopifnot(entry$kind=="passage",entry$sources[[1]]$remaining==1L,
    identical(entry$rename,list(previous="Main",replacement="Backup")),
    grepl(paste("Passage ·",transition),export_markdown(snapshot),fixed=TRUE),
    !grepl("Backup|Later",json(export_snapshot(db,child)$records)))

  # Pooling and freezing still produce one Passage with only the actual edges.
  a <- register("Primary")
  b <- register("Contributor")
  pool <- save("passage",group_id=a,occurred_at=day,harvested=1L,retained_label="Reserve",
    additional_pooled_sources=list(list(group_id=b,harvested=2L)),
    count_mode="total",concentration=100,volume_ml=2,viability_pct=80,
    outputs=output("Pooled"),freeze=list(label="Lot",vials=1L))
  pid <- pool$event_id
  pooled <- pool$children[[1]]$group_id
  family <- lineage_data(db,pooled,"family")
  members <- api("list_cultures")$cultures
  episode <- history_view(db,find(members,pooled))$group$episode
  stopifnot(setequal(names(episode$sources),c(a,b)),identical(episode$transfer,pid))
  for (gid in c(a,b)) {
    previous <- as.character(previous_episode(db,find(members,gid),episode,"UTC"))
    stopifnot(grepl(paste0('data-source-id="',gid,'"'),previous,fixed=TRUE),
      grepl("Passage",previous),!grepl("Lot|Pooled",previous))
  }
  for (gid in c(a,b,pooled)) {
    headline <- as.character(history_headline(history(gid,pid),group_snapshot(db,gid),"UTC"))
    stopifnot(grepl(as.character(source_live_total(160)),headline,fixed=TRUE))
  }
  e <- history(b,pid)
  stopifnot(history_type(e)=="passage",history_operation(e)=="Freeze & Passage",
    grepl("Source Primary → Reserve (2 remaining)",notice(pid),fixed=TRUE),
    length(family$groups)==3L,length(family$edges)==2L,length(family$stocks)==1L,
    all(vapply(family$edges,function(link) link$event_id==pid && link$relation=="passage",TRUE)),
    !grepl("Reserve",json(export_snapshot(db,b)$records)),
    grepl("Freeze & Passage · Source Primary → Reserve",export_markdown(export_snapshot(db,a)),fixed=TRUE))
  search <- function(domain,kind) api("search_records",domain=domain,kind=kind,search="reserve",
    fields=list("id","previous_label","replacement_label","remaining"))$records[[1]]
  hit <- search("events","freeze")
  stopifnot(hit$id==pid,hit$previous_label=="Primary",hit$replacement_label=="Reserve",hit$remaining==2L)
  commit_void(db,preview_void(db,pid))
  stopifnot(identical(hit,search("voids","passage")))

  # A split of the backup keeps its earlier name change without inheriting
  # the sibling's seeding, freeze, note or plans.
  retained <- register("Original")
  transfer <- save("passage",group_id=retained,occurred_at=day,harvested=1L,retained_label="Remaining",
    outputs=output("Sibling"),freeze=list(label="Other lot",vials=1L),note="Sibling note",
    count_mode="live",concentration=100)
  stopifnot(!grepl("Total source",as.character(history_headline(history(retained,transfer$event_id),
                                                               group_snapshot(db,retained),"UTC"))))
  side <- save("split_group",group_id=retained,occurred_at=day,
    outputs=list(list(label="Side",quantity=1L)))$children[[1]]$group_id
  fragment <- history(side,transfer$event_id)
  stopifnot(fragment$kind=="passage",history_operation(fragment)=="Rename",
    fragment$details$changes$remaining==2L,!history_plan_eligible(fragment),
    !grepl("Sibling|Other lot",json(fragment)))
  inherited <- export_snapshot(db,side)
  stopifnot(isTRUE(find(inherited$records,transfer$event_id)$rename_only),
    grepl("Rename · Original → Remaining",export_markdown(inherited),fixed=TRUE),
    !grepl("Sibling|Other lot",json(inherited$records)))
  commit_void(db,preview_void(db,transfer$event_id))
  removed <- find(group_history(db,side)$events,transfer$event_id)
  stopifnot(!is.null(removed$voided),isTRUE(removed$rename_only),!grepl("Sibling|Other lot",json(removed)))
}

test_passage_retained_reads()
cat("PASS: retained Passage labels, corrections, pooling, plans, Compare, Lineage, export and search.\n")
