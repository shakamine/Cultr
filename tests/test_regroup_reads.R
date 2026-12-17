source("src/load.R")
source("src/ui.R")

test_regroup_reads <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  api <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="mcp",client="Regroup test"))
  save <- function(kind,...) {
    draft <- api("preview_operation",operation=list(kind=kind,...))
    api("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  ids <- function(rows) vapply(rows,`[[`,"","id")
  row <- function(rows,id) rows[[match(id,ids(rows))]]
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Dish",unit="dish")$entity_id
  id <- save("register_group",label="Initial",quantity=4L,cell_line_id=line,vessel_id=vessel,
             started_on="2026-03-01")$entity_id
  at <- "2026-03-02T15:45:00Z"
  rename <- function(label) save("split_group",group_id=id,occurred_at=at,
                                  retained_label=label,outputs=list())$event_id
  output <- function(label) list(list(label=label,quantity=1L))
  first <- rename("Intermediate")
  stopifnot(!length(compare_data(db,id,"UTC")$events),!length(lineage_data(db,id)$edges))
  regroup <- save("split_group",group_id=id,occurred_at=at,retained_label="Retained",outputs=output("Child"))
  child <- regroup$children[[1]]$group_id
  later <- rename("Current")
  split <- save("split_group",group_id=id,occurred_at=at,outputs=output("Second"))$event_id

  # A later rename must not change earlier transitions, even on the same minute.
  events <- api("get_culture_history",group_id=id)$events
  group <- row(api("list_cultures")$cultures,id)
  a <- row(events,first)
  b <- row(events,regroup$event_id)
  html <- as.character(history_event(a,group,"UTC"))
  stopifnot(a$kind=="split_group",a$owner_label=="Current",a$details$changes$source=="Initial",
    history_operation(a)=="Rename",grepl("Initial → Intermediate",html),grepl("15:45",html),
    grepl("data-correct-id",html),!grepl("history-select|0 destinations",html),
    history_operation(b)=="Regroup",grepl("Intermediate → Retained",history_headline(b,group,"UTC")),
    history_operation(row(events,split))=="Split",
    grepl("Initial → Intermediate",as.character(saved_notice_ui(saved_entries(db,first),"UTC"))))
  pick <- function(event) history_plan_context(db,id,event,"UTC")
  stopifnot(inherits(tryCatch(pick(first),cultr_error=identity),"cultr_error"),
    history_plan_rows(pick(regroup$event_id),"2026-03-03")[[1]]$amounts$quantity==1L)
  comparison <- compare_data(db,id,"UTC")
  family <- lineage_data(db,id,"family")
  stopifnot(identical(ids(comparison$events),c(regroup$event_id,split)),
    identical(unlist(row(comparison$groups,child)$event_ids),regroup$event_id),
    length(family$groups)==3L,length(family$edges)==2L,
    row(family$groups,child)$episode_id==row(family$groups,id)$episode_id)

  matches <- api("search_records",domain="events",search="intermediate")$records
  stopifnot(setequal(ids(matches),c(first,regroup$event_id)),
    row(matches,first)$replacement_label=="Intermediate",row(matches,regroup$event_id)$previous_label=="Intermediate")
  # Source-only export can omit the actual destinations. Its preview must
  # still distinguish a combined regroup from a standalone rename.
  snapshot <- export_snapshot(db,id)
  records <- decode(export_text(snapshot,"json"))$records
  summary <- export_summary(snapshot,display=TRUE)
  stopifnot(identical(row(records,first)$rename,list(previous="Initial",replacement="Intermediate")),
    row(records,first)$kind=="split_group",!length(row(records,regroup$event_id)$destinations),
    all(c("rename","regroup","split_group") %in% vapply(summary$breakdown,`[[`,"","kind")),
    grepl("Rename · Initial → Intermediate",export_markdown(snapshot)))
  inherited <- export_snapshot(db,child)$records
  stopifnot(first %in% ids(inherited),!later %in% ids(inherited),
    row(inherited,regroup$event_id)$destinations[[1]]$group_id==child,
    row(inherited,regroup$event_id)$rename$replacement=="Retained")

  # The later branch inherits the source's names, not a sibling's transfer.
  second <- read_detail(db,split)$children[[1]]$group_id
  inherited <- api("get_culture_history",group_id=second)$events
  transition <- row(inherited,regroup$event_id)
  stopifnot(history_operation(transition)=="Rename",isTRUE(transition$rename_only),
    history_headline(transition,group,"UTC")=="Intermediate → Retained",
    !history_plan_eligible(transition),!length(transition$details$children),
    !grepl("Child|data-correct-id|history-select",as.character(history_event(transition,group,"UTC"))))
  exported <- row(export_snapshot(db,second)$records,regroup$event_id)
  stopifnot(isTRUE(exported$rename_only),export_display_kind(exported)=="rename",
    exported$rename$replacement=="Retained",!length(exported$destinations))
  both <- export_snapshot(db,c(second,child))$records
  stopifnot(sum(ids(both)==regroup$event_id)==1L,
    export_display_kind(row(both,regroup$event_id))=="regroup",
    setequal(unlist(row(both,regroup$event_id)$applies_to),c(second,child)))

  withdrawn <- rename("Withdrawn")
  descendant <- save("split_group",group_id=id,occurred_at=at,outputs=output("Third"))$children[[1]]$group_id
  commit_void(db,preview_void(db,withdrawn))
  void <- api("search_records",domain="voids",search="withdrawn")$records[[1]]
  stopifnot(void$id==withdrawn,void$previous_label=="Current",void$replacement_label=="Withdrawn",
    withdrawn %in% ids(group_history(db,descendant)$events),
    !withdrawn %in% ids(export_snapshot(db,id)$records))
}

test_regroup_reads()
cat("PASS: rename and regroup history, saved notices, plans, comparison, lineage, export and search.\n")
