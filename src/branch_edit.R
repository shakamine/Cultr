# Use recorded conditions, not a later feed or an unrelated current selection.
branch_edit_template <- function(db,detail) {
  if (detail$operation$kind=="passage")
    return(decode(query(db,"SELECT template_json FROM suspensions WHERE id=?",detail$suspension_id)$template_json))
  source <- group_snapshot(db,detail$operation$group_id)
  first <- group_snapshot(db,detail$children[[1]]$group_id)
  source$current_medium <- first$medium
  source$location <- first$location
  source$treatment <- first$treatment
  source$culture_mode <- first$culture_mode
  source$volume_per_vessel_ml <- first$volume_per_vessel_ml
  source
}

branch_row_values <- function(ids,rows) {
  lapply(seq_along(rows),function(i) c(list(group_id=ids[i]),rows[[i]]))
}

branch_source_values <- function(sources,labels) {
  lapply(sources,function(s) list(group_id=s$group_id,label=labels[[s$group_id]],quantity=s$harvested))
}

# A frozen destination uses the passage's own event ID. Keep the stock ID
# stable across corrections, especially after vials have been drawn.
edit_frozen_destination <- function(db,event,stock_id,stock,source,impact,stock_mode) {
  if (!is.null(stock)) validate_stock(db,stock,event)
  if (is.null(stock_id)) {
    impact(source,"Vials remaining",0L,stock$vials)
    return(insert_stock(db,event,stock,stock_mode))
  }
  old <- records(query(db,paste(stock_select,"WHERE s.id=?"),stock_id))[[1]]
  if (is.null(stock)) {
    if (old$remaining_vials!=old$initial_vials)
      invalid("freeze",stock_removal_reason(db,event) %||% "Keep this stock. Some vials have already been thawed.")
    linked <- plan_records(query(db,paste(plan_select,"WHERE i.event_id=? AND i.kind='freeze'"),event))
    if (length(linked)) {
      item <- linked[[1]]
      plan_change(db,item$id,item$revision,list(status="pending",event_id=NULL,completed_at=NULL,needs_review=1L),
                  "Frozen destination removed",before=item)
      # The linked item can belong to any pooled source.
      impact(list(id=item$group_id,label=item$group_label),"Linked Freeze item","Completed","Pending",
             plan_item_id=item$id,plan_item_revision=item$revision)
    }
    impact(source,"Vials remaining",old$remaining_vials,0L)
    execute(db,"DELETE FROM frozen_stocks WHERE id=?",stock_id)
    return(NULL)
  }
  if (old$initial_vials!=stock$vials) replay_stock_draws(db,old,stock$vials,impact)
  execute(db,"UPDATE frozen_stocks SET label=?,storage_location=?,cells_per_vial=?,wells_per_vial=?,
    confluence_pct=?,revision=revision+1 WHERE id=?",stock$label,stock$storage_location,stock$cells_per_vial,
    stock$wells_per_vial,stock$confluence_pct,stock_id)
  stock_id
}

# Called by both review_edit's rolled-back savepoint and commit_edit's write
# transaction. No new event or second debit is made for a missed destination.
apply_branch_edit <- function(db,f,op,dest_ids) {
  event <- f$event_id
  detail <- read_detail(db,event)
  original <- detail$operation
  if (!f$kind %in% branch_kinds || !identical(original$kind,f$kind) ||
      !identical(original$group_id,f$group$id) || !identical(op$kind,f$kind) ||
      !identical(op$group_id,original$group_id))
    invalid("record","Reopen the original record.")
  op <- validate_fields(op,operation_schemas[[f$kind]])
  if (is_rename_only(detail) || !length(op$outputs))
    invalid("outputs","Keep at least one destination when editing a split.")
  op$retained_label <- original$retained_label
  op$occurred_at <- original$occurred_at
  op$destination_passage <- original$destination_passage
  target <- query(db,"SELECT rowid AS pos,target_quantity FROM events WHERE id=?",event)
  passage <- f$kind=="passage"
  before <- original$outputs
  if (passage) {
    # Converted records predate culture_mode. A note-only edit on one of
    # these records must not add a spurious destinations correction.
    normalized <- function(rows) lapply(seq_along(rows),function(i) with_input_row({
      d <- rows[[i]]
      d$culture_mode <- culture_settings(d)$culture_mode
      destination_fields(d)
    },destination=i))
    before <- normalized(before)
    op$outputs <- normalized(op$outputs)
  }
  old_ids <- vapply(detail$children,`[[`,"","group_id")
  ids <- unname(f$destination_ids[dest_ids])
  if (!identical(old_ids,unname(head(f$destination_ids,length(old_ids)))) ||
      length(ids)!=length(op$outputs) || anyNA(ids) || anyDuplicated(ids))
    invalid("outputs","The destination list changed. Reopen the record.")
  index <- match(ids,old_ids)
  if (passage) {
    inherited <- if (isTRUE(detail$changes$inherit_treatments))
      passage_treatments(db,detail$changes$sources,target$pos) else list()
    op$outputs <- resolve_passage_treatments(op$outputs,inherited,before[index])
  }
  previous <- branch_row_values(old_ids,before)
  replacement <- branch_row_values(ids,op$outputs)
  removals <- previous[!old_ids %in% ids]
  additions <- replacement[!ids %in% old_ids]
  fields <- impacts <- list()
  record <- function(field,old,new) {
    if (json(old)!=json(new))
      fields[[length(fields)+1L]] <<- list(field=field,previous=old,replacement=new)
  }
  impact <- function(g,metric,old,new,...) {
    impacts[[length(impacts)+1L]] <<- list(group_id=g$id,label=g$label,metric=metric,
                                          previous=old,replacement=new,...)
  }
  adjust <- function(id,delta)
    adjust_group_inventory(db,id,delta,target$pos,impact,allow_split_change=TRUE)
  edited <- which(vapply(seq_along(ids),function(i)
    !is.na(index[i]) && json(previous[[index[i]]])!=json(replacement[[i]]),TRUE))
  # Historical quantity corrections use positions in the complete snapshot.
  record("destinations",previous,replacement)
  labels <- vapply(op$outputs,`[[`,"","label")
  check_destination_labels(labels)
  # Keep a recorded handoff tied to the same destination through row edits.
  recipient <- detail$changes$rename$recipient_id
  if (!is.null(recipient)) {
    pos <- match(recipient,ids)
    if (is.na(pos) || is.na(index[pos]) || !identical(labels[pos],before[[index[pos]]]$label))
      invalid("outputs","Keep the destination that inherited the original label. Use Regroup for a new name.")
  }
  changed <- is.na(index)
  treatment_groups <- affected_starts <- character()
  added_end <- FALSE
  for (i in which(!is.na(index))) {
    old <- before[[index[i]]]
    out <- op$outputs[[i]]
    changed[i] <- !identical(old$label,out$label)
    # A renamed or reclassified group must not invalidate a later record
    # that depends on the previous identity or vessel type.
    if (changed[i] || !identical(old$vessel_id,out$vessel_id))
      check_destination_removal(db,ids[i],event,retained=TRUE)
    renamed <- isTRUE(old$ongoing) && isTRUE(out$ongoing) && !identical(old$treatment,out$treatment)
    if (renamed || isTRUE(old$ongoing)!=isTRUE(out$ongoing) ||
        !identical(old$end_treatment_ids,out$end_treatment_ids)) {
      if (isTRUE(old$ongoing) && !isTRUE(out$ongoing))
        with_input_row(check_treatment_removal(db,ids[i],"treatment"),destination=i)
      treatment_groups <- c(treatment_groups,ids[i])
      ends <- unlist(out$end_treatment_ids)
      previous_ends <- unlist(old$end_treatment_ids)
      added_end <- added_end || any(!ends %in% previous_ends)
      affected_starts <- c(affected_starts,ids[i],previous_ends,ends)
      if (renamed) impacts <- c(impacts,end_treatment_impacts(db,ids[i],old$treatment,out$treatment))
    }
  }
  # Edited siblings may be pooled later. Capture their combined descendants
  # before writing so each group has one complete before/after comparison.
  if (length(treatment_groups)) active_before <- branch_treatments(db,treatment_groups)
  # A Split template needs the first original child, which may be removed.
  if (length(additions)) template <- branch_edit_template(db,detail)
  canceled <- list()
  for (row in removals) canceled <- c(canceled,remove_destination(db,row$group_id,event))
  # Temporarily release names inside this transaction, so a name can move
  # between rows and a formerly exhausted parent can regain its own name.
  for (i in which(changed & !is.na(index)))
    execute(db,"UPDATE culture_groups SET label=? WHERE id=?",new_id(db),ids[i])

  ch <- detail$changes
  sources <- ch$sources
  if (passage) {
    entered <- c(list(list(group_id=op$group_id,harvested=op$harvested)),op$additional_pooled_sources)
    parents <- vapply(sources,`[[`,"","group_id")
    if (!identical(parents,vapply(entered,`[[`,"","group_id")))
      invalid("group_id","Keep the original source groups.")
    parent_labels <- source_group_labels(db,parents)
    for (i in seq_along(sources)) {
      s <- sources[[i]]
      delta <- entered[[i]]$harvested-s$harvested
      if (!delta) next
      label <- parent_labels[[s$group_id]]
      pooled <- if (i>1L) s$group_id
      if (delta>s$remaining)
        with_input_row(invalid("harvested",inventory_limit(if (is.null(op$freeze)) "passage" else "freeze_passage",
          label,op$occurred_at,s$harvested+s$remaining,entered[[i]]$harvested)),source=pooled)
      check_retained_quantity(ch,i,s$remaining-delta,"harvested")
      if (!s$remaining && delta<0 && label_keys(label) %in% label_keys(labels))
        with_input_row(invalid("label",sprintf('This change would reopen "%s". Choose a different destination label.',label)),
                       destination=match(label_keys(label),label_keys(labels)))
      with_input_row(adjust(s$group_id,-delta),source=pooled)
      sources[[i]]$harvested <- entered[[i]]$harvested
      sources[[i]]$remaining <- s$remaining-delta
      execute(db,"UPDATE suspension_sources SET harvested=? WHERE suspension_id=? AND group_id=?",
        entered[[i]]$harvested,detail$suspension_id,s$group_id)
    }
    record("source_quantities",branch_source_values(ch$sources,parent_labels),
           branch_source_values(sources,parent_labels))
    ch$sources <- sources
    if (any(changed)) {
      exhausted <- exhausted_source_ids(sources)
      stored <- stored_group_labels(db)
      stored$status[stored$id %in% exhausted] <- "active"
      check_label_availability(db,labels[changed],exhausted,parents,stored,positions=which(changed))
    }
    prior_allocations <- ch$allocations
    amounts <- passage_amounts(db,op,sources)
    record("measurement",measurement_input(original),amounts$measurement$input)
    if (json(original$freeze)!=json(op$freeze)) {
      record("freeze",original$freeze,op$freeze)
      ch$stock_culture_mode <- if (!is.null(op$freeze)) sources[[1]]$culture_mode %||% "adherent"
      detail$stock_id <- edit_frozen_destination(db,event,detail$stock_id,op$freeze,f$group,impact,
                                                 ch$stock_culture_mode)
    }
    ch[names(amounts)] <- amounts
    group_ids <- if (any(vapply(fields,function(ch) ch$field=="source_quantities",TRUE))) parents
  } else {
    if (any(changed)) check_label_availability(db,labels[changed],positions=which(changed))
    remaining <- split_remaining(target$target_quantity,op$outputs,f$group$label,op$occurred_at)
    if (!remaining && !is.null(ch$rename))
      invalid("outputs","Leave at least one vessel in the renamed group.")
    adjust(op$group_id,remaining-ch$remaining)
    record("remaining",ch$remaining,remaining)
    ch$remaining <- remaining
    ch$successors <- op$outputs
    group_ids <- op$group_id
  }
  if (!length(fields)) return(list())
  if (passage && ch$parents!=detail$changes$parents)
    execute(db,"UPDATE suspensions SET parents=? WHERE id=?",ch$parents,detail$suspension_id)
  op$performed_by <- original$performed_by
  op$note <- original$note
  detail$operation <- op
  detail$changes <- ch
  detail$children <- lapply(seq_along(ids),function(i) {
    if (is.na(index[i])) return(insert_branch_destination(db,event,detail,template,i,ids[i]))
    out <- op$outputs[[i]]
    old <- before[[index[i]]]
    if (changed[i]) execute(db,"UPDATE culture_groups SET label=? WHERE id=?",out$label,ids[i])
    with_input_row(adjust(ids[i],out$quantity-old$quantity),destination=i)
    if (passage) {
      if (i %in% edited)
        execute(db,"UPDATE culture_groups SET vessel_id=?,medium=?,culture_mode=?,volume_per_vessel_ml=? WHERE id=?",
          out$vessel_id,out$medium,out$culture_mode,out$volume_per_vessel_ml,ids[i])
      for (field in c("location","treatment")) if (!identical(old[[field]],out[[field]]))
        impacts <<- c(impacts,update_episode_condition(db,ids[i],field,out[[field]]))
      if (!identical(old$medium,out$medium)) for (child in split_medium_changes(db,ids[i])) {
        execute(db,"UPDATE culture_groups SET medium=? WHERE id=?",child$replacement,child$id)
        impact(child,"Initial medium",child$previous,child$replacement)
      }
      revise_allocation(db,ids[i],prior_allocations[[index[i]]],ch$allocations[[i]],impact)
    }
    list(group_id=ids[i],label=out$label,quantity=out$quantity)
  })
  write_detail(db,event,detail)
  if (length(treatment_groups)) {
    if (added_end) check_branch_ends(db,active_before)
    impacts <- c(impacts,treatment_impacts(db,active_before,unique(affected_starts)))
  }
  if (length(impacts)) fields[[1]]$impact <- impacts
  list(fields=fields,impact=impacts,removed=removals,added=additions,shortfall=ch$shortfall,
       canceled_items=if (length(canceled)) canceled,
       measurement=ch$measurement,allocations=ch$allocations,
       warnings=pool_mode_warning(sources),
       group_ids=unique(c(group_ids,ids[edited])))
}
