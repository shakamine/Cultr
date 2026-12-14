# Use recorded conditions, not a later feed or an unrelated current selection.
branch_edit_template <- function(db,detail) {
  if (detail$operation$kind=="passage")
    return(decode(query(db,"SELECT template_json FROM suspensions WHERE id=?",detail$suspension_id)$template_json))
  source <- group_snapshot(db,detail$operation$group_id)
  first <- group_snapshot(db,detail$children[[1]]$group_id)
  source$current_medium <- first$medium
  source$location <- first$location
  source$treatment <- first$treatment
  source
}

branch_row_values <- function(ids,rows) {
  lapply(seq_along(rows),function(i) c(list(group_id=ids[i]),rows[[i]]))
}

branch_source_values <- function(sources) {
  lapply(sources,function(s) list(group_id=s$group_id,label=s$label,quantity=s$harvested))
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
  op$occurred_at <- original$occurred_at
  op$destination_passage <- original$destination_passage
  if (!is.null(op$counted_at)) op$counted_at <- utc_instant(op$counted_at,"counted_at")
  target <- query(db,"SELECT rowid AS pos,target_quantity FROM events WHERE id=?",event)
  passage <- f$kind=="passage"
  template <- branch_edit_template(db,detail)
  before <- original$outputs
  old_ids <- vapply(detail$children,`[[`,"","group_id")
  ids <- unname(f$destination_ids[dest_ids])
  if (!identical(old_ids,unname(head(f$destination_ids,length(old_ids)))) ||
      length(ids)!=length(op$outputs) || anyNA(ids) || anyDuplicated(ids))
    invalid("outputs","The destination list changed. Reopen the record.")
  previous <- branch_row_values(old_ids,before)
  replacement <- branch_row_values(ids,op$outputs)
  removals <- previous[!old_ids %in% ids]
  additions <- replacement[!ids %in% old_ids]
  index <- match(ids,old_ids)
  fields <- impacts <- list()
  record <- function(field,old,new) {
    if (json(old)!=json(new))
      fields[[length(fields)+1L]] <<- list(field=field,previous=old,replacement=new)
  }
  impact <- function(g,metric,old,new) {
    impacts[[length(impacts)+1L]] <<- list(group_id=g$id,label=g$label,metric=metric,
                                          previous=old,replacement=new)
  }
  adjust <- function(id,delta) {
    later <- function(e,g) {
      quantity <- e$target_quantity
      if (e$group_id!=g$id) {
        sources <- decode(e$detail_json)$changes$sources
        source <- Filter(function(s) s$group_id==g$id,sources)[[1]]
        quantity <- source$harvested+source$remaining
      }
      label <- plan_kinds[[e$kind]] %||% tools::toTitleCase(e$kind)
      impact(g,paste(label,e$occurred_at,substr(e$id,1,8),sep=" · "),quantity,quantity+delta)
    }
    adjust_group_inventory(db,id,delta,target$pos,impact,allow_split_change=TRUE,record_later=later)
  }
  record("destinations",previous,replacement)
  labels <- vapply(op$outputs,`[[`,"","label")
  if (anyDuplicated(label_keys(labels))) invalid("label","Destination labels must be distinct.")
  changed <- is.na(index)
  for (i in which(!is.na(index))) {
    old <- before[[index[i]]]
    out <- op$outputs[[i]]
    changed[i] <- !identical(old$label,out$label)
    # A renamed or reclassified group must not invalidate a later record
    # that depends on the previous identity or vessel type.
    if (changed[i] || !identical(old$vessel_id,out$vessel_id))
      check_destination_removal(db,ids[i],event)
  }
  for (row in removals) remove_destination(db,row$group_id,event)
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
    for (i in seq_along(sources)) {
      s <- sources[[i]]
      delta <- entered[[i]]$harvested-s$harvested
      if (!delta) next
      if (delta>s$remaining) invalid("harvested",paste("Insufficient vessels in",s$label))
      if (!s$remaining && delta<0 && label_keys(s$label) %in% label_keys(labels))
        invalid("label",paste("Choose a different destination label before reopening",s$label))
      adjust(s$group_id,-delta)
      sources[[i]]$harvested <- entered[[i]]$harvested
      sources[[i]]$remaining <- s$remaining-delta
      execute(db,"UPDATE suspension_sources SET harvested=? WHERE suspension_id=? AND group_id=?",
        entered[[i]]$harvested,detail$suspension_id,s$group_id)
    }
    record("source_quantities",branch_source_values(ch$sources),branch_source_values(sources))
    ch$sources <- sources
    exhausted <- parents[vapply(sources,function(s) s$remaining==0L,TRUE)]
    stored <- stored_group_labels(db)
    stored$status[stored$id %in% exhausted] <- "active"
    check_labels(db,op$outputs[changed],exhausted,parents,stored)
    if (is.null(original$count_mode) && is.null(op$count_mode)) op$consumed_ml <- original$consumed_ml
    amounts <- passage_amounts(db,op,sources)
    record("measurement",measurement_input(original),amounts$measurement$input)
    ch[names(amounts)] <- amounts
    group_ids <- parents
  } else {
    check_labels(db,op$outputs[changed])
    remaining <- split_remaining(target$target_quantity,op$outputs)
    adjust(op$group_id,remaining-ch$remaining)
    record("remaining",ch$remaining,remaining)
    ch$remaining <- remaining
    ch$successors <- op$outputs
    group_ids <- op$group_id
  }
  if (!length(fields)) return(list())
  if (passage) execute(db,"UPDATE suspensions SET parents=? WHERE id=?",ch$parents,detail$suspension_id)
  op$performed_by <- original$performed_by
  op$note <- original$note
  detail$operation <- op
  detail$changes <- ch
  detail$children <- lapply(seq_along(ids),function(i) {
    if (is.na(index[i])) return(insert_branch_destination(db,event,detail,template,i,ids[i]))
    out <- op$outputs[[i]]
    old <- before[[index[i]]]
    execute(db,"UPDATE culture_groups SET label=? WHERE id=?",out$label,ids[i])
    adjust(ids[i],out$quantity-old$quantity)
    if (passage) {
      a <- ch$allocations[[i]]
      execute(db,"UPDATE culture_groups SET vessel_id=?,medium=?,location=? WHERE id=?",
        out$vessel_id,out$medium,out$location,ids[i])
      if (!identical(old$treatment,out$treatment))
        impacts <<- c(impacts,update_initial_treatment(db,ids[i],out$treatment))
      if (!identical(old$medium,out$medium)) for (child in split_medium_changes(db,ids[i])) {
        execute(db,"UPDATE culture_groups SET medium=? WHERE id=?",child$replacement,child$id)
        impact(child,"Initial medium",child$previous,child$replacement)
      }
      update_allocation(db,ids[i],a)
    }
    list(group_id=ids[i],label=out$label,quantity=out$quantity)
  })
  write_detail(db,event,detail)
  moved <- passage && day_only(op$occurred_at) && !identical(original$counted_at,op$counted_at) &&
    length(refresh_day_order(db,target$pos,op$occurred_at,"counted_at"))>0L
  if (length(impacts)) fields[[1]]$impact <- impacts
  list(fields=fields,impact=impacts,removed=removals,added=additions,required=moved,
       group_ids=unique(c(group_ids,intersect(ids,old_ids),vapply(impacts,`[[`,"","group_id"))))
}
