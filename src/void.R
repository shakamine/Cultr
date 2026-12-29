# A registration can have years of history. Keep the first dependency and
# its ID readable in the editor's tooltip, even on a small screen.
void_blockers <- function(blockers) {
  paste0(blockers[[1]],if (length(blockers)>1L) sprintf(" and %d more",length(blockers)-1L),".")
}

stock_removal_reason <- function(db,event) {
  draws <- query(db,"SELECT t.event_id,t.used_vials,e.occurred_at,g.label FROM thaw_draws t
    JOIN frozen_stocks s ON s.id=t.stock_id JOIN events e ON e.id=t.event_id
    JOIN culture_groups g ON g.id=t.child_id WHERE s.freeze_event_id=? ORDER BY t.rowid",event)
  if (!nrow(draws)) return(NULL)
  blockers <- sprintf("%s (%s)",inventory_action("thaw",draws$label,draws$occurred_at),substr(draws$event_id,1,8))
  sprintf("Keep this stock. It supplied %s to %s",vial_count(sum(draws$used_vials)),void_blockers(blockers))
}

# Only direct dependencies block withdrawing a destination. Inherited history
# belongs to an earlier group, even when it appears in this group's History.
# An edit retaining the child also retains its Archive audit on this record.
check_destination_removal <- function(db,group_id,event_id,void=FALSE,retained=FALSE) {
  group <- group_snapshot(db,group_id)
  created <- query(db,"SELECT 1 FROM events e WHERE e.id=? AND (
    (e.group_id=? AND e.kind IN ('register_group','thaw')) OR
    EXISTS (SELECT 1 FROM group_relations r WHERE r.event_id=e.id AND r.child_id=?))",
    event_id,group_id,group_id)
  if (!nrow(created)) invalid("record","The destination no longer belongs to this record.")
  dependent <- records(query(db,paste0("SELECT e.id,",record_action_sql," AS kind,e.occurred_at FROM events e WHERE e.id!=?
    AND (e.group_id=? OR EXISTS (SELECT 1 FROM group_relations r WHERE r.event_id=e.id AND r.parent_id=?))
    AND NOT EXISTS (SELECT 1 FROM event_corrections c LEFT JOIN event_details d ON d.event_id=e.id
      WHERE c.correction_event_id=e.id AND c.target_event_id=?
        AND (? OR (? AND e.group_id=? AND c.field='group_label'
          AND json_extract(d.detail_json,'$.changes.archived')=1))) ORDER BY e.rowid"),
    event_id,group_id,group_id,event_id,void,retained,group_id))
  items <- plan_records(query(db,paste(plan_select,"WHERE i.group_id=? AND i.status!='canceled'
    AND NOT (? AND i.event_id IS NOT NULL AND i.event_id=?) ORDER BY i.rowid"),group_id,void,event_id))
  zone <- display_zone()
  blockers <- c(vapply(dependent,function(e) paste(time_action(e$kind) %||% e$kind,
    local_time(e$occurred_at,zone),paste0("(",substr(e$id,1,8),")")),""),
    vapply(items,function(i) {
      # The full plan label can include dozens of destination names.
      label <- if (void) paste(i$title %||% plan_kinds[[i$kind]],i$day %||% "Date open") else plan_link_label(i)
      paste(i$status,"plan item",label,substr(i$id,1,8))
    },""))
  if (length(blockers)) {
    reason <- if (void) void_blockers(blockers) else paste(blockers,collapse=", ")
    invalid("record",paste(group$label,"is needed by",reason))
  }
  group
}

# The caller holds the write transaction and records the removed values in
# its own audit entry. Always check again inside that transaction.
remove_destination <- function(db,group_id,event_id) {
  group <- check_destination_removal(db,group_id,event_id)
  execute(db,"DELETE FROM allocations WHERE child_id=? AND event_id=?",group_id,event_id)
  execute(db,"DELETE FROM group_relations WHERE child_id=? AND event_id=?",group_id,event_id)
  withdraw_group(db,group)
}

# Return the original assignments for both Void and destination edit previews.
withdraw_group <- function(db,group) {
  # Keep canceled items and the original assignment in plan history. A later
  # restore starts unassigned, even if the label is used by a different group.
  canceled <- plan_records(query(db,paste(plan_select,"WHERE i.group_id=? AND i.status='canceled' ORDER BY i.rowid"),group$id))
  for (i in canceled) plan_change(db,i$id,i$revision,list(group_id=NULL,needs_review=1L),"Destination removed",before=i)
  execute(db,"DELETE FROM draft_versions WHERE group_id=?",group$id)
  execute(db,"DELETE FROM correction_groups WHERE group_id=?",group$id)
  execute(db,"DELETE FROM group_passages WHERE group_id=?",group$id)
  execute(db,"DELETE FROM culture_groups WHERE id=?",group$id)
  execute(db,"DELETE FROM episodes WHERE id=? AND NOT EXISTS
    (SELECT 1 FROM culture_groups WHERE episode_id=episodes.id)",group$episode_id)
  canceled
}

read_history_record <- function(db,id) {
  owner <- query(db,"SELECT e.group_id,v.name AS vessel,v.unit FROM events e
    JOIN culture_groups g ON g.id=e.group_id JOIN vessels v ON v.id=g.vessel_id
    WHERE e.id=? AND e.kind!='correct'",id)
  if (!nrow(owner)) invalid("record","Record unavailable. Refresh History.")
  events <- history_events(db,list(group_id=owner$group_id),inline=TRUE,ids=id)
  record <- history_source_labels(db,events)[[1]]
  record$vessel <- owner$vessel
  record$quantity_unit <- owner$unit
  # The group and episode are withdrawn with the registration. Keep their
  # effective values and reference names as they stood when it was voided.
  if (record$kind=="register_group") {
    registration <- records(query(db,"SELECT g.episode_id,g.vessel_id,g.location,g.treatment AS initial_treatment,
      p.cell_line_id,l.name AS cell_line,l.clone,p.started_at,p.started_on,p.start_precision,p.passage,p.passage_source
      FROM culture_groups g JOIN group_episodes p ON p.group_id=g.id
      JOIN cell_lines l ON l.id=p.cell_line_id WHERE g.id=?",record$group_id))
    record <- c(record,registration[[1]])
  }
  record
}

decode_voided_record <- function(v) {
  record <- decode(v$record_json)
  record$edits <- decode(v$changes_json)
  record$voided <- c(list(recorded_at=v$voided_at,editor=v$editor,reason=v$reason),record$voided)
  record
}

# A registration or external thaw has no source to show its archive under.
# The same can happen when a later cancellation withdraws the original group.
orphaned_voids <- function(db) {
  rows <- records(query(db,"SELECT * FROM voided_records v WHERE NOT EXISTS (
    SELECT 1 FROM json_each(v.affected_json) a JOIN culture_groups g ON g.id=a.value)
    ORDER BY sort_at,position"))
  lapply(rows,decode_voided_record)
}

void_context <- function(db,id) {
  record <- read_history_record(db,id)
  kind <- record$kind
  if (!kind %in% c("register_group","observe","feed","treat","end_treatment","note",branch_kinds,
                   "thaw","freeze",harvest_kinds,"end"))
    invalid("record","This record cannot be voided.")
  if (kind=="treat" && isTRUE(record$details$operation$ongoing))
    check_treatment_removal(db,id,"record")
  rename <- record$details$changes$rename
  if (!is.null(rename)) {
    if (nrow(query(db,paste0("SELECT 1 FROM (",archive_history_sql,") WHERE group_id=? AND position>? LIMIT 1"),
                   record$group_id,record$event_order)))
      invalid("record","Archive already released this group's earlier labels.")
    if (nrow(query(db,paste0("SELECT 1 FROM (",previous_labels_sql,") WHERE group_id=? AND position>? LIMIT 1"),
                   record$group_id,record$event_order)))
      invalid("record","Void the later rename first.")
  }
  relations <- query(db,"SELECT parent_id,child_id FROM group_relations WHERE event_id=?",id)
  affected <- unique(c(record$group_id,relations$parent_id))
  removed <- if (kind %in% c("register_group","thaw")) record$group_id else unique(relations$child_id)
  groups <- lapply(removed,function(gid) check_destination_removal(db,gid,id,void=TRUE))
  linked <- plan_records(query(db,paste(plan_select,"WHERE i.event_id=?"),id))
  linked <- if (length(linked)) linked[[1]]
  if (kind=="freeze" || !is.null(record$details$operation$freeze)) {
    reason <- stock_removal_reason(db,id)
    if (!is.null(reason)) invalid("record",reason)
  }
  list(record=record,affected=affected,groups=groups,removed_groups=removed,linked=linked,
       unassigned=isTRUE(linked$group_id %in% removed),version=change_version(db))
}

# A passage edit may have been attached to a later event by an MCP client.
# Keep its history with the group unless we are withdrawing its creation.
retain_passage_edits <- function(db,id) {
  edits <- records(query(db,"SELECT e.id,e.group_id FROM event_corrections c
    JOIN events e ON e.id=c.correction_event_id WHERE c.target_event_id=? AND c.field='passage'",id))
  for (edit in edits) {
    birth <- group_creation_event(db,edit$group_id)
    if (birth$id==id) next
    execute(db,"UPDATE event_corrections SET target_event_id=? WHERE correction_event_id=?",birth$id,edit$id)
    detail <- read_detail(db,edit$id)
    detail$operation$event_id <- detail$changes$target_event_id <- birth$id
    detail$changes$target_kind <- birth$kind
    detail$changes$target_at <- birth$occurred_at
    write_detail(db,edit$id,detail)
  }
}

# Archive the remaining corrections with their target, leaving separately
# saved companion records alone.
withdraw_event <- function(db,id) {
  retain_passage_edits(db,id)
  changes <- record_changes(db,id)
  ids <- query(db,"SELECT correction_event_id AS id FROM event_corrections WHERE target_event_id=?",id)$id
  events <- json(as.list(c(ids,id)))
  execute(db,"DELETE FROM event_corrections WHERE target_event_id=?",id)
  execute(db,"DELETE FROM correction_groups WHERE event_id IN (SELECT value FROM json_each(?))",events)
  execute(db,"DELETE FROM event_details WHERE event_id IN (SELECT value FROM json_each(?))",events)
  execute(db,"DELETE FROM observations WHERE event_id=?",id)
  execute(db,"DELETE FROM harvest_samples WHERE event_id=?",id)
  execute(db,"DELETE FROM group_relations WHERE event_id=?",id)
  execute(db,"DELETE FROM events WHERE id IN (SELECT value FROM json_each(?))",events)
  changes
}

reopen_void_plan <- function(db,linked,unassigned) {
  if (is.null(linked)) return()
  fields <- list(status="pending",event_id=NULL,completed_at=NULL)
  if (unassigned) fields <- c(fields,list(group_id=NULL,needs_review=1L))
  plan_change(db,linked$id,linked$revision,fields,"Reopened after record voided",before=linked)
}

# Both preview and commit execute the same writes. Preview is enclosed in a
# rollback-only savepoint, including the changes to plans and stock balances.
apply_void <- function(db,context) {
  record <- context$record
  id <- record$id
  kind <- record$kind
  gid <- record$group_id
  detail <- record$details
  impacts <- later <- canceled <- list()
  impact <- function(g,metric,old,new) {
    impacts[[length(impacts)+1L]] <<- list(group_id=g$id,label=g$label,metric=metric,previous=old,replacement=new)
  }
  record_later <- function(e,g) {
    later[[e$id]] <<- list(id=e$id,kind=e$kind,occurred_at=e$occurred_at,label=g$label)
    if (e$kind=="split_group") later[[e$id]]$display_kind <<- e$display_kind
  }
  restore <- function(group_id,n) {
    if (!isTRUE(n>0)) invalid("record","The original inventory change is unavailable.")
    adjust_group_inventory(db,group_id,n,record$event_order,impact,allow_split_change=TRUE,record_later=record_later)
  }
  reopen_void_plan(db,context$linked,context$unassigned)
  if (kind=="observe") before <- episode_observations(db,gid)
  if (kind=="feed") before <- group_snapshot(db,gid)$current_medium
  if (kind %in% c("treat","end_treatment")) before <- branch_treatments(db,gid)
  if (kind=="freeze" || !is.null(detail$operation$freeze)) {
    stock <- records(query(db,"SELECT * FROM frozen_stocks WHERE freeze_event_id=?",id))[[1]]
    impact(group_snapshot(db,gid),"Vials remaining",stock$remaining_vials,0L)
    execute(db,"DELETE FROM frozen_stocks WHERE id=?",stock$id)
  }
  if (kind=="thaw" && !is.null(detail$stock_id)) {
    stock <- records(query(db,paste(stock_select,"WHERE s.id=?"),detail$stock_id))[[1]]
    execute(db,"DELETE FROM thaw_draws WHERE event_id=?",id)
    replay_stock_draws(db,stock,stock$initial_vials,impact,record_later=record_later)
  }
  if (kind=="passage") {
    execute(db,"DELETE FROM allocations WHERE event_id=?",id)
    execute(db,"DELETE FROM suspension_sources WHERE suspension_id=?",detail$suspension_id)
    execute(db,"DELETE FROM suspensions WHERE event_id=?",id)
  }
  changes <- withdraw_event(db,id)
  # Release reused labels before restoring quantities on the source groups.
  for (group in context$groups) {
    impact(group,"Group removed",group$quantity,0L)
    canceled <- c(canceled,withdraw_group(db,group))
  }
  # Reopening must check the restored name. A later Passage may still
  # have an active successor under the name we are undoing.
  rename <- detail$changes$rename
  if (!is.null(rename)) {
    group <- group_snapshot(db,gid)
    impact(group,"Group label",group$label,rename$previous)
    execute(db,"UPDATE culture_groups SET label=? WHERE id=?",rename$previous,gid)
  }
  if (kind=="passage")
    for (s in detail$changes$sources) restore(s$group_id,s$harvested)
  if (kind=="split_group" && !is_rename_only(detail)) restore(gid,record$target_quantity-detail$changes$remaining)
  if (kind %in% c("freeze","harvest_cells","end")) restore(gid,detail$changes$affected_units)
  moved <- refresh_day_order(db,record$event_order,record$occurred_at,"record")
  if (kind=="feed" || "feed" %in% moved) for (child in split_medium_changes(db,gid)) {
    execute(db,"UPDATE culture_groups SET medium=? WHERE id=?",child$replacement,child$id)
    impact(child,"Initial medium",child$previous,child$replacement)
    record_later(list(id=child$event_id,kind=child$kind,occurred_at=child$occurred_at),child)
  }
  if (kind=="observe") {
    after <- episode_observations(db,gid)
    reading <- function(r) if (!is.null(r$event_id)) {
      value <- if (is.null(r$effective_pct)) paste(format(r$effective_live_cells_ml,digits=3,scientific=TRUE),"live cells/mL")
               else paste0(r$effective_pct,"%")
      paste(value,"·",r$occurred_at)
    }
    for (i in seq_along(before)) {
      if (!identical(before[[i]]$event_id,after[[i]]$event_id))
        impact(before[[i]],"Last observation",reading(before[[i]]),reading(after[[i]]))
    }
  } else if (kind=="feed") {
    group <- group_snapshot(db,gid)
    if (!identical(before,group$current_medium)) impact(group,"Medium",before,group$current_medium)
  } else if (kind %in% c("treat","end_treatment")) {
    ids <- if (kind=="treat") id else unlist(detail$operation$treatment_ids,use.names=FALSE)
    impacts <- c(impacts,treatment_impacts(db,before,ids))
  }
  affected <- union(context$affected,vapply(impacts,`[[`,"","group_id"))
  changed <- setdiff(affected,context$removed_groups)
  if (length(changed)) execute(db,"UPDATE culture_groups SET revision=revision+1 WHERE id=?",changed)
  c(context[c("record","linked","unassigned","version")],
    if (length(canceled)) list(canceled_items=canceled),
    list(affected=as.list(affected),removed_groups=as.list(context$removed_groups),
         impact=impacts,later=unname(later),changes=changes))
}

# An observation cannot change membership. The same episode rows appear in
# the same order on both sides of the rollback-only preview and the commit.
episode_observations <- function(db,gid) {
  records(query(db,paste("SELECT g.id,g.label,last.id AS event_id,last.occurred_at,o.effective_pct,o.effective_live_cells_ml
    FROM culture_groups g",last_observation_joins,"
    WHERE g.episode_id=(SELECT episode_id FROM culture_groups WHERE id=?) ORDER BY g.rowid"),gid))
}

preview_void <- function(db,id) with_preview(db,apply_void(db,void_context(db,id)))

plan_void <- function(db,op) {
  # A record can be visible on several branches. Only its owner can void it.
  owner <- query(db,"SELECT g.revision FROM events e JOIN culture_groups g ON g.id=e.group_id
    WHERE e.id=? AND e.group_id=? AND e.kind!='correct'",op$event_id,op$group_id)
  if (!nrow(owner))
    invalid("event_id","Select an original record and use its own group_id from History.")
  preview <- preview_void(db,op$event_id)
  warnings <- list("Voiding a record cannot be undone. The record and its edits remain in change history.")
  if (!is.null(preview$linked))
    warnings <- c(warnings,list(if (preview$unassigned) "The linked plan item will reopen as pending and unassigned."
                                else "The linked plan item will reopen as pending."))
  list(operation=op,expected_revision=owner$revision,changes=preview,warnings=warnings)
}

# Both callers hold the write transaction and advance change_state once.
save_void <- function(db,preview,editor,reason,ctx) {
  id <- preview$record$id
  context <- void_context(db,id)
  if (context$version!=preview$version || !identical(context$linked,preview$linked))
    cultr_error("CONFLICT","The record or linked plan changed. Preview again.","record")
  actual <- apply_void(db,context)
  if (!identical(preview,actual))
    cultr_error("CONFLICT","The effects of this cancellation changed. Preview again.","record")
  record <- context$record
  record$voided <- list(channel=ctx$channel)
  record$voided$client <- ctx$client
  # Store direct owners only. Split descendants inherit this row through
  # their membership path and would otherwise show the cancellation twice.
  execute(db,"INSERT INTO voided_records
    (id,group_id,record_json,changes_json,voided_at,editor,reason,position,sort_at,affected_json)
    VALUES (?,?,?,?,?,?,?,?,?,?)",id,record$group_id,json(record),json(actual$changes),utc_now(),editor,reason,
    record$event_order,record$sort_at,json(as.list(context$affected)))
  list(id=id,group_id=record$group_id,kind=record$kind,removed_groups=context$removed_groups)
}

apply_planned_void <- function(db,plan,ctx) {
  op <- plan$operation
  saved <- save_void(db,plan$changes,op$performed_by,op$reason,ctx)
  result <- list(kind="void",entity_id=saved$group_id,event_id=saved$id,voided_kind=saved$kind,
                 removed_groups=plan$changes$removed_groups)
  result$reopened_plan_item_id <- plan$changes$linked$id
  result
}

commit_void <- function(db,preview,editor=NULL,reason=NULL) {
  editor <- plan_text(editor,"Edited by")
  reason <- plan_text(reason,"Reason",2000L)
  write_transaction(db,{
    result <- save_void(db,preview,editor,reason,list(channel="shiny"))
    execute(db,"UPDATE change_state SET version=version+1 WHERE singleton=1")
    result
  })
}
