inventory_fields <- c("quantity","source_quantities","destination_quantities","vials","passage","sampled_quantity")

inventory_action <- function(kind,label,at) {
  sprintf("%s (%s)",time_action(kind,label),local_time(at,display_zone(),disambiguate=TRUE))
}

vessel_count <- function(n) sprintf("%d %s",n,ngettext(n,"vessel","vessels"))
vial_count <- function(n) sprintf("%d %s",n,ngettext(n,"vial","vials"))

inventory_limit <- function(kind,label,at,available,entered) {
  sprintf("%s has %s available. You entered %d.",
          inventory_action(kind,label,at),vessel_count(available),entered)
}

read_detail <- function(db,id) {
  row <- query(db,"SELECT detail_json FROM event_details WHERE event_id=?",id)
  if (nrow(row)) decode(row$detail_json)
}
write_detail <- function(db,id,d) {
  execute(db,"UPDATE event_details SET detail_json=? WHERE event_id=?",json(d),id)
}

# Only Split children share their parent's episode. Later Passages and
# Thaws have their own locations and initial treatments.
update_episode_condition <- function(db,group_id,field,value) {
  field <- match.arg(field,c("location","treatment"))
  metric <- if (field=="location") "Culture location" else "Initial treatment"
  episode <- query(db,"SELECT episode_id FROM culture_groups WHERE id=?",group_id)$episode_id
  related <- records(query(db,sprintf("SELECT id,label,%s AS previous FROM culture_groups
    WHERE episode_id=? AND id!=? AND %s IS NOT ? ORDER BY rowid",field,field),episode,group_id,value))
  execute(db,sprintf("UPDATE culture_groups SET %s=? WHERE episode_id=?",field),value,episode)
  lapply(related,function(row) list(group_id=row$id,label=row$label,metric=metric,
    previous=row$previous,replacement=value))
}

# Follow child IDs only. Split siblings share an episode and pooled parents
# share destinations, but neither relationship makes one a child of the other.
downstream_passages <- function(db,group_id,number) {
  branch <- query(db,"WITH RECURSIVE branch(id,steps) AS (
      SELECT ?,0 UNION
      SELECT r.child_id,b.steps + (r.relation='passage')
      FROM branch b JOIN group_relations r ON r.parent_id=b.id
    ) SELECT g.id,g.label,e.passage,b.steps FROM branch b
      JOIN culture_groups g ON g.id=b.id JOIN group_episodes e ON e.group_id=g.id
      ORDER BY b.steps,g.rowid",group_id)
  repeated <- anyDuplicated(branch$id)
  if (repeated) invalid("passage",sprintf('This change would give "%s" two different passage numbers. Check its parent groups.',branch$label[repeated]))
  branch$updated <- if (is.null(number)) NA_integer_ else branch$steps+number
  excess <- which(branch$updated>1000000)
  if (length(excess))
    invalid("passage",sprintf('The passage number for "%s" would exceed 1,000,000. Enter %d or less.',
                              branch$label[excess[1]],1000000-max(branch$steps)))
  branch
}

has_external_pool_source <- function(db,impact) {
  ids <- json(lapply(impact,function(row) row$group_id))
  nrow(query(db,"WITH branch AS (SELECT value AS id FROM json_each(?))
    SELECT 1 FROM suspension_sources s WHERE s.group_id IN branch AND EXISTS (
      SELECT 1 FROM suspension_sources other WHERE other.suspension_id=s.suspension_id
      AND other.group_id NOT IN branch) LIMIT 1",ids))>0L
}

correct_passages <- function(db,group_id,value,impact) {
  branch <- downstream_passages(db,group_id,value)
  # Include additional pooled sources. One affected suspension is refreshed
  # once, even when more than one of its sources descends from this group.
  suspensions <- records(query(db,"SELECT s.id,s.event_id,s.template_json,ss.group_id,
    (SELECT count(*) FROM suspension_sources a WHERE a.suspension_id=s.id) AS parents
    FROM suspensions s JOIN suspension_sources ss ON ss.suspension_id=s.id
    WHERE ss.group_id IN (SELECT value FROM json_each(?))",json(as.list(branch$id))))
  for (s in suspensions[!duplicated(vapply(suspensions,function(s) s$id,""))]) {
    if (is.null(value) && s$parents>1L)
      invalid("passage",sprintf('Keep a passage number for "%s". It was pooled with another group.',
                                branch$label[match(s$group_id,branch$id)]))
    template <- decode(s$template_json)
    template$destination_passage <- NULL
    template["passage"] <- list(if (!is.null(value)) branch$updated[match(s$group_id,branch$id)])
    execute(db,"UPDATE suspensions SET template_json=? WHERE id=?",json(template),s$id)
    # The shared result follows the source. Keep any reported input and child-only edits separate.
    execute(db,"UPDATE event_details SET detail_json=json_set(detail_json,'$.changes.destination_passage',?)
      WHERE event_id=?",passage_for_destination(template),s$event_id)
    execute(db,"UPDATE frozen_stocks SET revision=revision+1 WHERE freeze_event_id=?",s$event_id)
  }
  for (member in records(branch)) {
    number <- member$updated
    source <- if (!is.null(number)) {
      if (member$id==group_id) "Corrected on this group" else "Inherited from corrected ancestor"
    }
    impact(member,"Passage",member$passage,number)
    execute(db,"INSERT INTO group_passages(group_id,passage,passage_source) VALUES (?,?,?)
      ON CONFLICT(group_id) DO UPDATE SET passage=excluded.passage,passage_source=excluded.passage_source",
      member$id,number,source)
    execute(db,"UPDATE frozen_stocks SET revision=revision+1 WHERE freeze_event_id IN
      (SELECT id FROM events WHERE group_id=? AND kind='freeze')",member$id)
    for (thaw_id in query(db,"SELECT id FROM events WHERE group_id=? AND kind='thaw'",member$id)$id) {
      thaw <- read_detail(db,thaw_id)
      thaw$changes["passage"] <- list(number)
      thaw$changes["passage_source"] <- list(source)
      if (is.null(thaw$stock_id)) thaw$operation$passage <- number
      write_detail(db,thaw_id,thaw)
    }
  }
}

# Compare the saved allocation with the final result of all edits to this
# destination. A changed input need not change every calculated amount.
revise_allocation <- function(db,id,before,after,impact) {
  # Labels and culture conditions are recorded separately from these columns.
  columns <- c("quantity","mode","dose","fraction_per_unit","ml_per_unit","live_per_unit","live_per_cm2")
  before$live_per_ml <- if (identical(before$culture_mode,"suspension")) allocation_density(before)
  group <- list(id=id,label=after$label)
  compare <- function(key,metric) {
    if (json(before[[key]])!=json(after[[key]]))
      impact(group,metric,before[[key]],after[[key]])
  }
  compare("live_per_unit","Live cells per unit")
  compare("ml_per_unit","mL per unit")
  compare("live_per_cm2","Live cells per cm²")
  compare("live_per_ml","Live cells per mL")
  if (is.null(after$live_per_unit) && is.null(after$ml_per_unit))
    compare("fraction_per_unit","Fraction per unit")
  if (json(before[columns])!=json(after[columns])) update_allocation(db,id,after)
}

reconcile_passage_amounts <- function(db,detail,impact) {
  amounts <- passage_amounts(db,detail$operation,detail$changes$sources)
  for (i in seq_along(amounts$allocations)) {
    revise_allocation(db,detail$children[[i]]$group_id,detail$changes$allocations[[i]],
                      amounts$allocations[[i]],impact)
  }
  if (amounts$parents!=detail$changes$parents)
    execute(db,"UPDATE suspensions SET parents=? WHERE id=?",amounts$parents,detail$suspension_id)
  detail$changes[names(amounts)] <- amounts
  detail
}

# Membership changes follow insertion order even for backdated observations.
later_inventory_records <- function(db,gid,position) {
  records(query(db,paste0("SELECT e.id,e.group_id,",record_kind_sql," AS kind,",record_action_sql," AS display_kind,
      e.occurred_at,e.target_quantity,o.sampled_quantity,d.detail_json
    FROM events e LEFT JOIN observations o ON o.event_id=e.id LEFT JOIN event_details d ON d.event_id=e.id
    WHERE e.rowid>? AND e.kind!='correct' AND (e.group_id=? OR
    (e.kind='passage' AND EXISTS (SELECT 1 FROM group_relations r WHERE r.event_id=e.id AND r.parent_id=?)))
    ORDER BY e.rowid"),position,gid,gid))
}

inventory_record_label <- function(e) {
  label <- time_action(e$display_kind)
  paste(label,local_time(e$occurred_at,display_zone()),substr(e$id,1,8),sep=" · ")
}

# A saved Passage rename describes vessels left on the primary source.
# Every correction path must keep that group present at that point in time.
check_retained_quantity <- function(ch,index,remaining,field) {
  if (index==1L && !is.null(ch$rename) && remaining<1L)
    invalid(field,sprintf('This Passage must leave at least one vessel in "%s".',ch$rename$replacement))
}

adjust_group_inventory <- function(db,gid,delta,position,impact,allow_split_change=FALSE,record_later=NULL) {
  if (!delta) return()
  g <- group_snapshot(db,gid)
  impact(g,"Active vessels",g$quantity,g$quantity+delta)
  for (e in later_inventory_records(db,gid,position)) {
    record <- if (!is.null(e$detail_json)) decode(e$detail_json)
    ch <- record$changes
    action <- function() inventory_action(if (!is.null(record$operation$freeze)) "freeze_passage" else e$display_kind,
                                         g$label,e$occurred_at)
    conflict <- function(needed,available) {
      invalid("quantity",sprintf("%s needs %s. This change would leave %d. Check the quantity or edit that record first.",
                                 action(),vessel_count(needed),available))
    }
    primary <- e$group_id==gid
    qty <- if (primary) e$target_quantity+delta
    if (primary) {
      if (qty<1 || qty<(e$sampled_quantity %||% 0L)) {
        needed <- switch(e$kind,passage=ch$sources[[1]]$harvested,split_group=max(1L,e$target_quantity-ch$remaining),
                         ch$affected_units %||% e$sampled_quantity %||% 1L)
        conflict(needed,qty)
      }
      if (qty>1000000) invalid("quantity",sprintf("%s would have %d vessels. The limit is 1,000,000.",action(),qty))
      execute(db,"UPDATE events SET target_quantity=? WHERE id=?",qty,e$id)
    }
    remaining <- NULL
    if (primary && !is.null(ch$quantity_before)) ch$quantity_before <- qty
    if (e$kind=="split_group") {
      if (!allow_split_change && !ch$remaining)
        invalid("quantity",sprintf("%s moved all %d vessels. This change would give it %d. Edit the split destinations together.",
                                   action(),e$target_quantity,qty))
      remaining <- ch$remaining <- ch$remaining+delta
      if (remaining<0L) conflict(qty-remaining,qty)
      if (!remaining && (!allow_split_change || length(record$children)<2L || !is.null(ch$rename)))
        invalid("quantity",sprintf("%s would move %s and leave none in the source. Keep at least one vessel in the source.",
                                   action(),vessel_count(qty)))
    } else if (e$kind=="passage") {
      i <- which(vapply(ch$sources,function(s) s$group_id==gid,logical(1)))
      remaining <- ch$sources[[i]]$remaining <- ch$sources[[i]]$remaining+delta
      if (remaining<0) conflict(ch$sources[[i]]$harvested,ch$sources[[i]]$harvested+remaining)
      check_retained_quantity(ch,i,remaining,"quantity")
    } else if (!is.null(ch$affected_units)) {
      if (ch$affected_units>qty) conflict(ch$affected_units,qty)
      remaining <- ch$quantity_after <- ch$quantity_after+delta
      ch$status_after <- if (remaining) "active" else "ended"
    }
    # Void lists affected records separately. Edits show each changed balance
    # or, for an observation or other non-withdrawal, its group size at entry.
    if (is.null(record_later)) {
      metric <- if (is.null(remaining)) "Vessels at" else "Remaining after"
      new <- remaining %||% qty
      impact(g,paste(metric,inventory_record_label(e)),new-delta,new)
    } else record_later(e,g)
    if (!is.null(record)) {
      record$changes <- ch
      write_detail(db,e$id,record)
    }
  }
  qty <- g$quantity+delta
  if (qty<0) invalid("quantity",sprintf('Group "%s" has %s left. This change would remove %d.',g$label,vessel_count(g$quantity),-delta))
  if (qty>0 && g$status=="ended") {
    # A successor may have inherited the name and subsequently been renamed.
    labels <- stored_group_labels(db)
    same <- labels$id!=gid & labels$label==label_keys(g$label)
    if (prior_label_reserved(db,g$label,gid,labels))
      invalid("quantity",sprintf('Reopening "%s" would reuse a label reserved by another group.',g$label))
    if (any(same & !labels$previous & labels$status=="active"))
      invalid("quantity",sprintf('Reopening "%s" would duplicate the active group label.',g$label))
  }
  execute(db,"UPDATE culture_groups SET quantity=?,status=? WHERE id=?",qty,if (qty) "active" else "ended",gid)
}

replay_stock_draws <- function(db,stock,initial,impact,id=NULL,value=NULL,record_later=NULL) {
  remaining <- initial
  draw_limit <- NULL
  draws <- records(query(db,"SELECT t.event_id,t.used_vials,t.vials_before,e.occurred_at,g.id,g.label
    FROM thaw_draws t JOIN events e ON e.id=t.event_id JOIN culture_groups g ON g.id=t.child_id
    WHERE t.stock_id=? ORDER BY e.rowid",stock$id))
  for (draw in draws) {
    used <- if (identical(draw$event_id,id)) value else draw$used_vials
    # Reserve the other draws, even when the first shortfall occurs later.
    if (identical(draw$event_id,id)) draw_limit <- stock$remaining_vials+draw$used_vials
    if (used>remaining) {
      stock_name <- stock_description(stock)
      limit <- if (is.null(draw_limit)) {
        sprintf("Recorded thaws from %s require at least %s. You entered %d.",
                stock_name,vial_count(stock$initial_vials-stock$remaining_vials),initial)
      } else sprintf("For this thaw from %s, enter at most %s. You entered %d.",stock_name,vial_count(draw_limit),value)
      thaw <- inventory_action("thaw",draw$label,draw$occurred_at)
      invalid("vials",sprintf("%s %s needs %s, but only %d would be available.",limit,thaw,vial_count(used),remaining))
    }
    if (used!=draw$used_vials || remaining!=draw$vials_before) {
      thaw <- read_detail(db,draw$event_id)
      thaw$operation$vials <- thaw$changes$vials_used <- used
      thaw$changes$vials_before <- remaining
      thaw$changes$vials_after <- remaining-used
      write_detail(db,draw$event_id,thaw)
      execute(db,"UPDATE thaw_draws SET vials_before=?,used_vials=? WHERE event_id=?",remaining,used,draw$event_id)
      group <- draw[c("id","label")]
      if (!is.null(record_later)) record_later(list(id=draw$event_id,kind="thaw",occurred_at=draw$occurred_at),group)
      impact(group,"Vials after thaw",draw$vials_before-draw$used_vials,remaining-used)
    }
    remaining <- remaining-used
  }
  execute(db,"UPDATE frozen_stocks SET initial_vials=?,remaining_vials=?,revision=revision+1 WHERE id=?",initial,remaining,stock$id)
  source <- list(id=stock$source_group_id,label=stock$source_label)
  impact(source,"Vials remaining",stock$remaining_vials,remaining)
}

reconcile_inventory <- function(db,changes,group_id) {
  id <- changes$target_event_id
  kind <- changes$target_kind
  field <- changes$field
  value <- changes$replacement
  target <- query(db,"SELECT rowid AS pos,target_quantity AS qty FROM events WHERE id=?",id)
  d <- read_detail(db,id)
  impacts <- list()
  impact <- function(g,metric,old,new) {
    impacts[[length(impacts)+1L]] <<- list(group_id=g$id,label=g$label,metric=metric,previous=old,replacement=new)
  }
  adjust <- function(gid,delta) adjust_group_inventory(db,gid,delta,target$pos,impact)
  limit <- function(entered,available=target$qty,label=group_snapshot(db,group_id)$label) {
    action <- if (is.null(d$operation$freeze)) kind else "freeze_passage"
    invalid("quantity",inventory_limit(action,label,changes$target_at,available,entered))
  }

  if (field=="sampled_quantity") {
    if (!is.null(value) && value>target$qty) limit(value)
    execute(db,"UPDATE observations SET sampled_quantity=? WHERE event_id=?",value,id)
  }
  if (field=="quantity") {
    delta <- value-changes$previous
    if (kind %in% c("register_group","thaw")) {
      execute(db,"UPDATE events SET target_quantity=? WHERE id=?",value,id)
      if (kind=="thaw") {
        d$operation$quantity <- d$changes$occupied_units <- d$children[[1]]$quantity <- value
        write_detail(db,id,d)
      }
      adjust(group_id,delta)
    } else {
      if (value>target$qty) limit(value)
      d$operation$quantity <- d$changes$affected_units <- value
      if (kind!="harvest_supernatant") {
        d$changes$quantity_after <- target$qty-value
        d$changes$status_after <- if (target$qty>value) "active" else "ended"
        adjust(group_id,-delta)
      }
      if (kind %in% c("harvest_cells","harvest_supernatant"))
        execute(db,"UPDATE harvest_samples SET source_quantity=? WHERE event_id=?",value,id)
      write_detail(db,id,d)
    }
  }
  if (field %in% c("source_quantities","destination_quantities")) {
    if (length(value)!=length(changes$previous)) invalid("quantity","Provide one quantity per original row in order.")
    total <- sum(vapply(value,function(x) x$quantity,numeric(1)))
    if (kind=="split_group") {
      remaining <- target$qty-total
      action <- function() inventory_action(kind,group_snapshot(db,group_id)$label,changes$target_at)
      if (d$changes$remaining>0L) {
        if (remaining<1L)
          invalid("quantity",sprintf("%s must leave at least one vessel in the source. Move at most %d. You entered %d.",
                                     action(),target$qty-1L,total))
        adjust(group_id,remaining-d$changes$remaining)
        d$changes$remaining <- remaining
      } else if (remaining!=0L)
        invalid("quantity",sprintf("%s moved all %d vessels. Your destinations total %d. Make the totals match.",
                                   action(),target$qty,total))
    }
    for (i in seq_along(value)) {
      n <- value[[i]]$quantity
      delta <- n-changes$previous[[i]]$quantity
      if (field=="source_quantities") {
        s <- d$changes$sources[[i]]
        if (delta>s$remaining) limit(n,s$harvested+s$remaining,changes$labels[[i]])
        check_retained_quantity(d$changes,i,s$remaining-delta,"source_quantities")
        adjust(s$group_id,-delta)
        d$changes$sources[[i]]$remaining <- s$remaining-delta
        d$changes$sources[[i]]$harvested <- n
        if (i==1) d$operation$harvested <- n else d$operation$additional_pooled_sources[[i-1]]$harvested <- n
        execute(db,"UPDATE suspension_sources SET harvested=? WHERE suspension_id=? AND group_id=?",n,d$suspension_id,s$group_id)
      } else {
        adjust(d$children[[i]]$group_id,delta)
        d$operation$outputs[[i]]$quantity <- d$children[[i]]$quantity <- n
        if (kind=="split_group") d$changes$successors[[i]]$quantity <- n
      }
    }
    if (kind=="passage") d <- reconcile_passage_amounts(db,d,impact)
    write_detail(db,id,d)
  }
  if (field=="vials") {
    if (kind=="thaw" && is.null(d$stock_id)) {
      d$operation$vials <- d$changes$vials_used <- value
      write_detail(db,id,d)
    } else {
      stock <- records(query(db,paste(stock_select,"WHERE s.id=?"),d$stock_id))[[1]]
      initial <- stock$initial_vials
      if (kind=="freeze") {
        initial <- d$changes$vials_frozen <- d$operation$vials <- value
        write_detail(db,id,d)
      }
      replay_stock_draws(db,stock,initial,impact,id,value)
    }
  }
  if (field=="passage") correct_passages(db,group_id,value,impact)
  impacts
}
