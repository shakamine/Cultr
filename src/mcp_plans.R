# The public schedule contract uses the same kinds and quantities as Plans.
plan_change_fields <- local({
  fields <- do.call(c,unname(plan_amount_fields))
  fields <- fields[!duplicated(names(fields))]
  fields$outputs <- array_field(schema_object(plan_output_fields))
  fields$outputs$description <- "One object per destination in the proposed order. On edit, {} keeps its values. Changing mode clears dose unless supplied."
  target <- list(planned_id=id_field,planned_key=string_field(),planned_label=string_field())
  c(list(kind=string_field(values=names(plan_kinds)),title=string_field(),notes=string_field(2000L),
    day=date_field,time=string_field(5L,"Lab time HH:MM"),group_id=id_field),
    target,list(destinations=array_field(schema_object(target)),amounts=schema_object(fields)))
})

plan_selection <- c("item_id","item_ids")
plan_actions <- list(
  create=c(names(plan_change_fields),"plan_id","plan_key","plan_name","days","group_ids"),
  edit=c(plan_selection,names(plan_change_fields),"clear","offset_days"),
  duplicate=c(plan_selection,"plan_id","offset_days","plan_name","combine"),
  postpone=c("item_id","offset_days"),
  cancel=c(plan_selection,"plan_id"),restore=c(plan_selection,"plan_id"),
  transfer=c(plan_selection,"target_plan_id","plan_name"),rename=c("plan_id","plan_name"),
  complete_task=plan_selection,reopen_task=plan_selection,
  link=c("item_id","event_id"),assign=c("item_id","group_id"),keep="item_id")
catalog$preview_plan_changes <- define_tool("preview_plan_changes",paste(
  "Preview up to 100 schedule items together. Use search_records domain plans for saved IDs.",
  "Create in a new plan (shared plan_key, optional plan_name) or append by plan_id.",
  "Reference a new destination by planned_key, a saved proposal by planned_id, or a culture by group_id.",
  "days and group_ids expand as all combinations. Edit by item_id or item_ids.",
  "Edits keep omitted fields with these exceptions. Changing kind clears the old title and amounts.",
  "Clearing day also clears time. Choosing a group replaces the previous assignment.",
  "Output amounts follow their destination IDs. Removing destinations clears their output amounts.",
  'To replace all quantities, include clear=["amounts"] and the complete new amounts object.',
  "postpone shifts pending work from item_id by positive offset_days. Whole-plan cancel, restore and duplicate",
  "select pending, canceled and noncanceled items respectively. link uses item_id and an unclaimed event_id.",
  "assign takes a pending item_id and group_id. It runs last and includes all final pending uses of its planned group.",
  "keep clears Needs review.",
  "Mark extra suggestions. Obtain approval before commit_operation."),
  list(changes=array_field(schema_object(c(list(action=string_field(values=names(plan_actions)),
    suggested=list(type="boolean"),plan_id=id_field,plan_key=string_field(),plan_name=string_field(),
    item_id=id_field,item_ids=array_field(id_field,max=100L),target_plan_id=id_field,event_id=id_field,
    clear=array_field(string_field(values=c("group","time","day","notes","amounts","destinations"))),
    offset_days=int_field(-3652058L,3652058L),combine=list(type="boolean"),
    group_ids=array_field(id_field,max=100L),days=array_field(date_field,max=100L)),
    plan_change_fields),"action"),max=100L),reason=string_field(2000L)),"changes")

check_plan_count <- function(n) {
  if (n>100L) invalid("changes",sprintf("This proposal affects %d items including expansions and related changes. The limit is 100.",n))
}

check_plan_target <- function(row) {
  supplied <- names(row)
  if (sum(c("group_id","group_ids","planned_id","planned_key") %in% supplied)>1L ||
      ("planned_label" %in% supplied && any(c("group_id","group_ids") %in% supplied)))
    invalid("Group","Choose one culture or planned group.")
}

expand_plan_creation <- function(x) {
  if (is.null(x$kind)) invalid("kind","Choose an operation or task.")
  if (!is.null(x$plan_id) && (!is.null(x$plan_key) || !is.null(x$plan_name)))
    invalid("Plan","Choose an existing plan or a new plan key and name.")
  days <- x$days
  groups <- x$group_ids
  x$days <- x$group_ids <- NULL
  if (!is.null(days) && !is.null(x$day)) invalid("day","Use day or days.")
  if (anyDuplicated(days) || anyDuplicated(groups))
    invalid("changes","Remove repeated dates or groups from the selection.")
  if (x$kind %in% c(plan_starts,"passage") && (!is.null(days) || !is.null(groups)))
    invalid("changes","Specify each start or passage separately.")
  days <- days %||% list(x$day)
  groups <- groups %||% list(x$group_id)
  if (length(days)>1L && !is.null(x$planned_label) && is.null(x$planned_key))
    invalid("planned_key","Use a planned key for a new group shared by multiple days.")
  check_plan_count(length(days)*length(groups))
  unlist(lapply(days,function(day) lapply(groups,function(group) {
    x$day <- day
    x$group_id <- group
    x
  })),recursive=FALSE)
}

# Compare effects by insertion order for new IDs. Real IDs are returned only
# after commit. Each run allocates its own IDs inside the transaction.
plan_new_ids <- function(db) {
  vapply(c("plans","plan_items","planned_groups"),function(table)
    query(db,paste("SELECT coalesce(max(rowid),0) AS n FROM",table))$n[[1]],0)
}

plan_id_aliases <- function(db,marks) {
  aliases <- list()
  for (table in names(marks)) {
    ids <- query(db,paste("SELECT id FROM",table,"WHERE rowid>? ORDER BY rowid"),marks[[table]])$id
    if (length(ids)) aliases[ids] <- as.list(paste0(table,":",seq_along(ids)))
  }
  aliases
}

stable_plan_item <- function(i,aliases) {
  if (is.null(i)) return(NULL)
  if (!is.null(i$planned_id) && !is.null(aliases[[i$planned_id]]) &&
      identical(i$group_label,paste("Unnamed destination ·",substr(i$planned_id,1,6))))
    i$group_label <- "Unnamed destination"
  for (key in c("id","plan_id","planned_id")) {
    id <- i[[key]]
    if (!is.null(id) && !is.null(aliases[[id]])) i[[key]] <- aliases[[id]]
  }
  for (k in seq_along(i$destinations)) {
    id <- i$destinations[[k]]$planned_id
    if (!is.null(aliases[[id]])) i$destinations[[k]]$planned_id <- aliases[[id]]
  }
  i$completed_at <- NULL
  i
}

# Read one selection in request order. Mutations that load their own rows
# only need the expected revisions from this transaction.
mcp_plan_items <- function(db,ids,revisions_only=FALSE) {
  select <- if (revisions_only) "SELECT i.id,i.revision FROM plan_items i" else plan_select
  rows <- query(db,paste(select,"JOIN json_each(?) pick ON i.id=pick.value ORDER BY pick.key"),
                json(as.list(unname(ids))))
  if (nrow(rows)!=length(ids)) invalid("item_id","An item is no longer on the schedule. Check the selection.")
  if (revisions_only) records(rows) else plan_records(rows)
}

plan_effects <- function(db,history,initial,aliases,suggested,proposed_names) {
  # A later row may have supplied the start and display name of this group.
  final <- mcp_plan_items(db,history$item_id)
  Map(function(entry,item) {
    before <- initial[[item$id]]
    if (is.null(before) && !is.null(entry$before_json)) before <- decode(entry$before_json)
    proposed <- if (entry$action=="Named destination") any(plan_group_ids(item) %in% proposed_names) else
      item$id %in% suggested
    list(action=entry$action,source_id=entry$source_id,source_revision=entry$source_revision,
         before=stable_plan_item(before,aliases),after=stable_plan_item(item,aliases),suggested=proposed)
  },records(history),final)
}

plan_assignment_ids <- function(db,item) {
  if (is.null(item$planned_id)) return(item$id)
  query(db,"SELECT id FROM plan_items WHERE planned_id=? AND status='pending' ORDER BY rowid",item$planned_id)$id
}

# Resolve selectors against the original schedule, before inserting or moving anything.
plan_selection_ids <- function(db,x) {
  if (x$action=="create") return(character())
  if (sum(c("item_id","item_ids","plan_id") %in% names(x))!=1L)
    invalid("changes","Choose a single ID or a list of items.")
  if (x$action=="assign") {
    if (is.null(x$group_id)) invalid("group_id","Choose a group for the assignment.")
    item <- plan_item(db,x$item_id)
    if (item$status!="pending") invalid("item_id","Choose a pending item.")
    return(plan_assignment_ids(db,item))
  }
  if (!is.null(x$plan_id)) {
    condition <- switch(x$action,cancel="status='pending'",restore="status='canceled'",
                        duplicate="status!='canceled'",rename="1")
    ids <- query(db,paste("SELECT id FROM plan_items WHERE plan_id=? AND",condition,"ORDER BY rowid"),x$plan_id)$id
  } else ids <- unlist(x$item_ids %||% x[["item_id"]],use.names=FALSE)
  if (!length(ids)) invalid("Plan","No matching schedule items.")
  if (anyDuplicated(ids)) invalid("item_ids","Choose each item once.")
  ids
}

# Send a complete row to the ordinary editor. Preserve the association between
# amounts and destinations when a user reorders or removes a branch.
mcp_plan_row <- function(i,x) {
  row <- i[intersect(names(i),c("id","revision",plan_fields))]
  row$destinations <- lapply(i$destinations,function(d) list(planned_id=d$planned_id))
  if (!is.null(x$offset_days) && !is.null(row$day)) {
    d <- as.Date(row$day)+x$offset_days
    if (d<as.Date("0001-01-01") || d>as.Date("9999-12-31")) invalid("day","Date outside the supported range.")
    row$day <- format(d,"%Y-%m-%d")
  }
  if (x$action!="edit") return(row)
  if (!is.null(x$title) && (x$kind %||% i$kind)!="task") invalid("title","Only a task has a title.")
  if (!is.null(x$offset_days) && is.null(row$day)) invalid("day","Choose a day for a Date open item.")
  clear <- unlist(x$clear)
  if (length(intersect(setdiff(clear,"amounts"),names(x))) ||
      (!is.null(x$offset_days) && (!is.null(x$day) || "day" %in% clear)))
    invalid("clear","Choose a single change per field.")
  new_target <- any(c("group_id","planned_id","planned_key","planned_label") %in% names(x))
  if ("group" %in% clear && new_target) invalid("Group","Choose a group or clear the assignment.")
  if (new_target || "group" %in% clear) row$group_id <- row$planned_id <- NULL
  if ("day" %in% clear) row$time <- NULL
  if ("destinations" %in% clear) row$amounts$outputs <- NULL
  row[clear] <- NULL
  if (!is.null(x$kind) && x$kind!=i$kind) {
    row$amounts <- NULL
    row$title <- NULL
  }
  if (!is.null(x$destinations) && !is.null(row$amounts$outputs)) {
    old <- plan_output_ids(i)
    row$amounts$outputs <- lapply(x$destinations,function(d) {
      k <- match(d$planned_id %||% "",old)
      if (!is.na(k)) row$amounts$outputs[[k]]
    })
  }
  fields <- intersect(names(x),names(plan_change_fields))
  if ("amounts" %in% fields) {
    amounts <- row$amounts %||% object()
    # Discard the old value before merging a new unit. Validation requires
    # a volume with its unit, but a seeding method may have a blank dose.
    if (!is.null(x$amounts$volume_unit) && !identical(x$amounts$volume_unit,amounts$volume_unit))
      amounts[["volume"]] <- NULL
    # Remap by destination first, then patch only the fields supplied for it.
    if (!is.null(amounts$outputs) && !is.null(x$amounts$outputs) &&
        length(amounts$outputs)==length(x$amounts$outputs)) {
      x$amounts$outputs <- Map(function(old,patch) {
        if (!length(patch)) return(old)
        out <- old %||% object()
        if (!is.null(patch$mode) && !identical(patch$mode,out$mode)) out$dose <- NULL
        out[names(patch)] <- patch
        out
      },amounts$outputs,x$amounts$outputs)
    }
    amounts[names(x$amounts)] <- x$amounts
    x$amounts <- amounts
  }
  row[fields] <- x[fields]
  row
}

# A completed start owns an actual group. Its copy starts a new one. Restore
# explicit assignments to a copied destination before plan_save remaps its ID.
mcp_copy_rows <- function(db,items,x) {
  outputs <- unlist(lapply(items,plan_output_ids))
  origins <- if (length(outputs)) plan_assignment_origins(db)
  lapply(items,function(i) {
    row <- mcp_plan_row(i,x)
    if (i$kind %in% plan_starts) {
      row$group_id <- row$planned_id <- NULL
    } else {
      ref <- i$planned_id %||% origins[[i$id]]
      if (!is.null(ref) && ref %in% outputs) {
        if (sum(outputs==ref)>1L)
          invalid("changes","Several copied starts match this follow-up. Select one start with its follow-ups.")
        row$group_id <- NULL
        row$planned_id <- ref
      } else if (identical(i$group_status,"ended")) row$group_id <- NULL
    }
    row
  })
}

plan_action_apply <- function(db,x,ids,zone,reason) {
  if (x$action=="rename") {
    if (is.null(x$plan_name)) invalid("plan_name","Enter a plan name.")
    rename_plan(db,x$plan_id,x$plan_name,reason)
    return(ids)
  }
  items <- mcp_plan_items(db,ids,revisions_only=x$action!="duplicate")
  if (x$action=="duplicate") {
    rows <- mcp_copy_rows(db,items,x)
    if (!is.null(x$plan_name) && !isTRUE(x$combine) && length(unique(vapply(items,`[[`,"","plan_id")))>1L)
      invalid("plan_name","Combine copies to name a single plan.")
    result <- plan_save(db,list(mode="duplicate",rows=rows,name=x$plan_name,combine=x$combine),zone,reason)
    return(unlist(result$ids))
  }
  if (x$action %in% c("transfer","assign"))
    versions <- stats::setNames(lapply(items,`[[`,"revision"),ids)
  if (x$action=="transfer") {
    if (!is.null(x$target_plan_id) && !is.null(x$plan_name)) invalid("Plan","Choose a new or existing plan.")
    plan_batch(db,list(action="transfer",versions=versions,target=x$target_plan_id,name=x$plan_name,reason=reason))
  } else if (x$action=="assign") {
    plan_mutate(db,list(op="assign",id=x$item_id,revision=versions[[x$item_id]],versions=versions,
                        group_id=x$group_id,reason=reason),zone)
  } else {
    op <- switch(x$action,complete_task="task",reopen_task="task",x$action)
    for (i in items) {
      plan_mutate(db,list(op=op,id=i$id,revision=i$revision,reason=reason,event_id=x$event_id,
                          checked=x$action=="complete_task"),zone)
    }
  }
  ids
}

mcp_check_dependencies <- function(db,issues,aliases,affected) {
  check_plan_count(length(union(affected,issues$id)))
  if (!nrow(issues)) return()
  message <- tryCatch(invalid_plan_dependency(issues[1,]),cultr_error=function(e)e$message)
  details <- lapply(records(head(issues,100)),function(r) {
    item <- stable_plan_item(plan_item(db,r$id),aliases)
    for (key in c("planned_id","producer"))
      if (!is.null(r[[key]]) && !is.null(aliases[[r[[key]]]])) r[[key]] <- aliases[[r[[key]]]]
    c(item[c("id","plan_id","plan_name","kind","group_label","day","time")],
      r[c("planned_id","producer","start_day","start_time")])
  })
  cultr_error("CONFLICT",message,"changes",list(total=nrow(issues),conflicts=details))
}

run_plan_changes <- function(db,a) {
  zone <- display_zone()
  start <- plan_version(db)
  marks <- plan_new_ids(db)
  for (x in a$changes) {
    extra <- setdiff(names(x),c("action","suggested",plan_actions[[x$action]]))
    if (length(extra)) invalid("changes",paste("Unexpected field for",x$action,extra[[1]]))
    if (x$action=="create" && !is.null(x$title) && !identical(x$kind,"task"))
      invalid("title","Only a task has a title.")
    check_plan_target(x)
    for (d in x$destinations) check_plan_target(d)
  }
  actions <- vapply(a$changes,`[[`,"","action")
  before <- plan_dependencies(db)
  outputs <- if ("edit" %in% actions) plan_edit_outputs(db)
  shifts <- lapply(a$changes,function(x) {
    if (x$action!="postpone") return(NULL)
    if (is.null(x$item_id)) invalid("item_id","Choose the item to postpone.")
    plan_shift_scope(db,list(id=x$item_id,revision=plan_item(db,x$item_id)$revision,days=x$offset_days),zone)
  })
  selections <- Map(function(x,shift) shift$ids %||% plan_selection_ids(db,x),a$changes,shifts)
  # Only the representative item must stay fixed. Other members can be
  # edited or canceled before the group is assigned.
  assigning <- actions=="assign"
  anchors <- vapply(a$changes[assigning],`[[`,"","item_id")
  members <- unlist(selections[assigning])
  direct <- unlist(selections[!actions %in% c("duplicate","assign")])
  if (anyDuplicated(c(direct,anchors)) || anyDuplicated(members))
    invalid("changes","Two changes target the same schedule item. Combine them or adjust the selection.")
  chosen <- union(direct,members)
  rows <- unlist(lapply(a$changes[actions=="create"],expand_plan_creation),recursive=FALSE)
  check_plan_count(length(rows)+length(chosen)+sum(lengths(selections[actions=="duplicate"])))
  # An earlier move or edit can change the display label of an unnamed branch
  # before its follow-up is touched. Capture the operator's original selection.
  initial <- if (length(chosen)) stats::setNames(mcp_plan_items(db,chosen),chosen) else list()
  # Only items present when the draft was proposed can join a postponement.
  # Additions later in this batch already specify their final dates.
  for (shift in shifts) if (!is.null(shift)) shift_plan_items(db,shift,a$reason)
  editing <- selections[actions=="edit"]
  edits <- list()
  proposed_names <- character()
  if (length(editing)) {
    originals <- unname(initial[unlist(editing,use.names=FALSE)])
    requests <- a$changes[actions=="edit"]
    edits <- Map(mcp_plan_row,originals,rep(requests,lengths(editing)))
    for (x in requests) if (isTRUE(x$suggested)) {
      for (d in x$destinations) if (nzchar(trimws(d$planned_label %||% "")))
        proposed_names <- c(proposed_names,d$planned_id)
    }
  }
  combined <- c(rows,edits)
  if (length(combined)) groups <- plan_draft_groups(db,combined,vector("list",length(combined)),FALSE)
  for (row in combined) if (!is.null(row$planned_key) && !is.null(row$planned_label) &&
                           is.null(groups$definitions[[row$planned_key]]))
    groups$definitions[[row$planned_key]] <- row$planned_label
  created <- object()
  suggested <- character()
  if (length(rows)) {
    partitions <- vapply(rows,function(i) if (!is.null(i$plan_id)) NA_character_ else i$plan_key %||% "default","")
    created <- plan_save(db,list(mode="new",rows=rows),zone,a$reason,partitions,groups)
    suggested <- unlist(created$ids[vapply(rows,function(i)isTRUE(i$suggested),TRUE)])
  }
  if (length(edits)) plan_save(db,list(mode="edit",rows=edits),zone,a$reason,draft_groups=groups)
  keys <- unique(unlist(lapply(combined,function(row) c(row$planned_key,lapply(row$destinations,`[[`,"planned_key")))))
  if (length(keys)) created$groups <- lapply(groups$groups[keys],`[[`,"id")
  # Expand assignments after all other changes in this transaction. The
  # draft hash still checks the resulting membership and revisions at commit.
  for (k in c(which(!actions %in% c("create","assign")),which(assigning))) {
    x <- a$changes[[k]]
    ids <- if (assigning[k]) plan_assignment_ids(db,initial[[x$item_id]]) else selections[[k]]
    if (!x$action %in% c("edit","postpone")) ids <- plan_action_apply(db,x,ids,zone,a$reason)
    if (x$action=="duplicate") created$ids <- c(created$ids,as.list(ids))
    if (isTRUE(x$suggested)) suggested <- c(suggested,ids)
  }
  after <- plan_dependencies(db)
  aliases <- plan_id_aliases(db,marks)
  # A derived label update must not hide a direct action on the same item.
  history <- query(db,"SELECT h.item_id,h.before_json,h.action,h.source_id,s.revision AS source_revision
    FROM plan_history h LEFT JOIN plan_items s ON s.id=h.source_id WHERE h.seq>?
    ORDER BY h.action='Named destination',h.seq",start)
  if (!nrow(history)) invalid("changes","No schedule changes. Check the selected items and values.")
  history <- history[!duplicated(history$item_id),,drop=FALSE]
  mcp_check_dependencies(db,plan_dependency_issues(before,after,outputs),aliases,history$item_id)
  effects <- plan_effects(db,history,initial,aliases,suggested,proposed_names)
  warnings <- plan_review_warnings(db,history$item_id,effects,aliases,before,after)
  # Transfers, duplicates and anonymous destinations can create references
  # without client-supplied keys. Resolve those preview aliases in the receipt.
  extra <- setdiff(names(aliases),unlist(created,use.names=FALSE))
  if (length(extra)) created$references <- stats::setNames(as.list(extra),unlist(aliases[extra],use.names=FALSE))
  list(effects=effects,created=created,warnings=warnings)
}

# Keep all IDs in the proposal but show common fields and edits only once.
plan_review_groups <- function(effects) {
  effects <- effects[order(vapply(effects,`[[`,TRUE,"suggested"))]
  changes <- lapply(effects,function(e) {
    i <- e$after
    fields <- c("plan_id","plan_name",plan_fields,"group_label","status","needs_review","event_id","performed_at")
    changed <- Filter(function(k) !identical(e$before[[k]],i[[k]]),fields)
    if (is.null(e$before)) changed <- setdiff(changed,c("needs_review","status"))
    context <- setdiff(c("plan_id","plan_name","kind","title","planned_id","group_label","day","time"),changed)
    member <- Filter(Negate(is.null),c(list(id=i$id,source_id=e$source_id),i[context]))
    values <- function(item) stats::setNames(lapply(changed,function(k) item[[k]]),changed)
    common <- list(action=e$action,suggested=e$suggested,after=values(i))
    if (!is.null(e$before)) common$before <- values(e$before)
    list(common=common,item=member)
  })
  keys <- vapply(changes,function(x) json(x$common),"")
  lapply(unique(keys),function(key) {
    rows <- changes[keys==key]
    items <- lapply(rows,`[[`,"item")
    repeated <- Filter(function(k) all(vapply(items,function(i) identical(i[[k]],items[[1]][[k]]),TRUE)),
                       setdiff(names(items[[1]]),c("id","source_id")))
    result <- rows[[1]]$common
    if (length(repeated)) result$context <- items[[1]][repeated]
    result$count <- length(items)
    result$items <- lapply(items,function(i) i[setdiff(names(i),repeated)])
    result
  })
}

plan_review_warnings <- function(db,affected,effects,aliases,before,after) {
  canceled <- lapply(Filter(function(e) e$after$status=="canceled" &&
    identical(e$before$status,"pending"),effects),`[[`,"before")
  warnings <- as.list(plan_undo_warning(db,canceled,before,after))
  # Match Calendar's sourceWarning. Only an explicit quantity using every
  # vessel of an actual group can make later work on that source suspect.
  pairs <- query(db,"WITH pending AS (
      SELECT i.*,i.rowid AS position,CASE i.kind
        WHEN 'passage' THEN json_extract(i.amounts_json,'$.harvested') >= g.quantity
        WHEN 'end' THEN json_extract(i.amounts_json,'$.quantity') >= g.quantity
      END AS uses_all
      FROM plan_items i LEFT JOIN culture_groups g ON i.group_id=g.id WHERE i.status='pending')
    SELECT a.id,a.day,a.time,a.uses_all,b.day AS other_day,b.time AS other_time,b.uses_all AS other_all,
      a.kind=b.kind AND a.day=b.day AND a.time IS b.time AND a.title IS b.title AS duplicate
    FROM pending a JOIN pending b ON a.id!=b.id AND (a.group_id=b.group_id OR a.planned_id=b.planned_id)
    WHERE a.id IN (SELECT value FROM json_each(?)) AND a.day IS NOT NULL AND b.day IS NOT NULL
    ORDER BY a.position,b.position",json(as.list(affected)))
  later <- with(pairs,(uses_all==1L & before_plan_start(day,time,other_day,other_time)) |
                      (other_all==1L & before_plan_start(other_day,other_time,day,time)))
  warn <- function(match,message) lapply(unique(pairs$id[which(match)]),function(id)
    list(item_id=aliases[[id]] %||% id,message=message))
  c(warnings,warn(pairs$duplicate==1L,"Same group, action and time already planned."),
    warn(later,"This group has work scheduled after a Passage or End that uses all vessels."))
}

schedule_hash <- function(op,effects) digest::digest(json(list(op,effects)),algo="sha256",serialize=FALSE)

# Resolve explicit labels against this operation only. The record writer uses
# output positions after validation, so a renamed destination needs no ID yet.
mcp_record_schedule <- function(db,plan,s) {
  links <- plan_link_preview(db,plan,s$item_id)
  items <- list()
  include <- function(i,action,targets=NULL) {
    items[[length(items)+1L]] <<- list(item_id=i$id,plan_id=i$plan_id,item=plan_link_label(i),
                                      action=action,destinations=targets)
    i[c("id","revision")]
  }
  select <- function(rows,id,action) {
    if (is.null(id)) return(NULL)
    pos <- match(id,vapply(rows,`[[`,"","id"))
    if (is.na(pos)) invalid("schedule","The selected item does not match this record.")
    include(rows[[pos]],action)
  }
  indices <- function(labels) {
    positions <- match(unlist(labels),links$targets)
    if (anyNA(positions) || anyDuplicated(positions))
      invalid("schedule","Use distinct destination labels exactly as entered on the record.")
    positions
  }
  link <- select(links$candidates,s$item_id,"link")
  observation <- select(links$observations,s$observation_item_id,"link_observation")
  if (length(s$assignments)) {
    if (is.null(link)) invalid("assignments","Choose the scheduled start or passage to link.")
    allowed <- plan_output_ids(plan_item(db,link$id))
    for (a in s$assignments) {
      id <- a$planned_id
      rows <- links$followups[[id]]
      if (!id %in% allowed || !length(rows) || !is.null(link$assignments[[id]]))
        invalid("assignments","Choose each planned destination with pending follow-ups once.")
      versions <- stats::setNames(lapply(rows,`[[`,"revision"),vapply(rows,`[[`,"","id"))
      link$assignments[[id]] <- list(target=indices(a$destination),versions=versions)
      for (i in rows) include(i,"assign",list(a$destination))
    }
  }
  affected <- Filter(function(i) !i$id %in% c(link$id,observation$id),links$affected)
  selected <- vapply(s$routes,`[[`,"","item_id")
  if (anyDuplicated(selected) || !all(selected %in% vapply(affected,`[[`,"","id")))
    invalid("routes","Choose each affected pending item at most once. Exclude linked items.")
  copies <- 0L
  routes <- list()
  for (i in affected) {
    r <- if (i$id %in% selected) s$routes[[match(i$id,selected)]] else list(action="later")
    targets <- indices(r$destinations)
    n <- length(targets)
    if (!switch(r$action,move=n==1L,copy=n>=2L,n==0L))
      invalid("routes","Move to one destination or copy to at least two. Omit destinations for other actions.")
    copies <- copies+max(0L,n-1L)
    ref <- include(i,r$action,r$destinations)
    routes[[length(routes)+1L]] <- c(ref,list(action=r$action,targets=targets))
  }
  check_plan_count(length(items)+copies)
  canceled <- selected[vapply(s$routes,function(r) r$action=="cancel",TRUE)]
  if (length(canceled)) {
    # apply_plan_links assigns every pending follow-up of a selected planned
    # group before routing. Those items no longer depend on a scheduled start.
    remaining <- function(edges) edges[!edges$planned_id %in% names(link$assignments),,drop=FALSE]
    check_plan_dependencies(remaining(plan_dependencies(db)),remaining(plan_dependencies(db,canceled,"canceled")))
  }
  list(items=items,choices=list(link=link,observation=observation,routes=routes))
}

preview_plan_changes <- function(db,a) write_transaction(db,{
  clear_expired_drafts(db)
  op <- c(list(kind="plan_changes"),a)
  trial <- with_preview(db,run_plan_changes(db,op))
  draft <- store_draft(db,new_id(db),op,schedule_hash(op,trial[c("effects","warnings")]))
  c(draft,list(total=length(trial$effects),changes=plan_review_groups(trial$effects),warnings=trial$warnings))
})

commit_plan_changes <- function(db,d,op) {
  result <- run_plan_changes(db,op)
  if (schedule_hash(op,result[c("effects","warnings")])!=d$payload_hash)
    cultr_error("CONFLICT","The schedule changed after preview. Preview again.","draft_id")
  list(kind="plan_changes",total=length(result$effects),created=result$created)
}
