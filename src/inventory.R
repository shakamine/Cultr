inventory_fields <- c("quantity","source_quantities","destination_quantities","vials","passage","sampled_quantity")

read_detail <- function(db,id) {
  row <- query(db,"SELECT detail_json FROM event_details WHERE event_id=?",id)
  if (nrow(row)) decode(row$detail_json)
}
write_detail <- function(db,id,d) {
  execute(db,"UPDATE event_details SET detail_json=? WHERE event_id=?",json(d),id)
}

# A Split preserves the episode's initial treatment. Dated Treat records
# belong to their original groups and are independent of this metadata.
update_initial_treatment <- function(db,group_id,value) {
  episode <- query(db,"SELECT episode_id FROM culture_groups WHERE id=?",group_id)$episode_id
  related <- records(query(db,"SELECT id,label,treatment FROM culture_groups
    WHERE episode_id=? AND id!=? AND treatment IS NOT ? ORDER BY rowid",episode,group_id,value))
  execute(db,"UPDATE culture_groups SET treatment=? WHERE episode_id=?",value,episode)
  lapply(related,function(row) list(group_id=row$id,label=row$label,
    metric="Initial treatment",previous=row$treatment,replacement=value))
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
  if (anyDuplicated(branch$id)) invalid("passage","The same destination has conflicting passage paths.")
  branch$updated <- if (is.null(number)) NA_integer_ else branch$steps+number
  if (any(branch$updated>1000000,na.rm=TRUE)) invalid("passage","A later passage would exceed 1,000,000.")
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
  suspensions <- records(query(db,"SELECT s.id,s.template_json,ss.group_id,
    (SELECT count(*) FROM suspension_sources a WHERE a.suspension_id=s.id) AS parents
    FROM suspensions s JOIN suspension_sources ss ON ss.suspension_id=s.id
    WHERE ss.group_id IN (SELECT value FROM json_each(?))",json(as.list(branch$id))))
  for (s in suspensions[!duplicated(vapply(suspensions,function(s) s$id,""))]) {
    if (is.null(value) && s$parents>1L) invalid("passage","Pooled cultures require a known passage number.")
    template <- decode(s$template_json)
    template$destination_passage <- NULL
    template["passage"] <- list(if (!is.null(value)) branch$updated[match(s$group_id,branch$id)])
    execute(db,"UPDATE suspensions SET template_json=? WHERE id=?",json(template),s$id)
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
      (SELECT id FROM events WHERE group_id=?)",member$id)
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
  group <- list(id=id,label=after$label)
  compare <- function(key,metric) {
    if (json(before[[key]])!=json(after[[key]]))
      impact(group,metric,before[[key]],after[[key]])
  }
  compare("live_per_unit","Live cells per unit")
  compare("ml_per_unit","mL per unit")
  compare("live_per_cm2","Live cells per cm²")
  if (is.null(after$live_per_unit) && is.null(after$ml_per_unit))
    compare("fraction_per_unit","Fraction per unit")
  update_allocation(db,id,after)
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
  records(query(db,"SELECT e.id,e.group_id,e.kind,e.occurred_at,e.target_quantity,o.sampled_quantity,d.detail_json
    FROM events e LEFT JOIN observations o ON o.event_id=e.id LEFT JOIN event_details d ON d.event_id=e.id
    WHERE e.rowid>? AND e.kind!='correct' AND (e.group_id=? OR
    (e.kind='passage' AND EXISTS (SELECT 1 FROM group_relations r WHERE r.event_id=e.id AND r.parent_id=?)))
    ORDER BY e.rowid",position,gid,gid))
}

inventory_record_label <- function(e) {
  label <- if (e$kind=="feed") "Feed" else plan_kinds[[e$kind]] %||% tools::toTitleCase(e$kind)
  paste(label,local_time(e$occurred_at,display_zone()),substr(e$id,1,8),sep=" · ")
}

adjust_group_inventory <- function(db,gid,delta,position,impact,allow_split_change=FALSE,record_later=NULL) {
  if (!delta) return()
  g <- group_snapshot(db,gid)
  impact(g,"Active vessels",g$quantity,g$quantity+delta)
  for (e in later_inventory_records(db,gid,position)) {
    conflict <- function() invalid("quantity",paste("Insufficient vessels for",g$label,e$kind,e$occurred_at,substr(e$id,1,8)))
    primary <- e$group_id==gid
    qty <- if (primary) e$target_quantity+delta
    if (primary) {
      if (qty<1 || qty<(e$sampled_quantity %||% 0L)) conflict()
      if (qty>1000000) invalid("quantity","A later quantity would exceed 1,000,000.")
      execute(db,"UPDATE events SET target_quantity=? WHERE id=?",qty,e$id)
    }
    record <- if (!is.null(e$detail_json)) decode(e$detail_json)
    ch <- record$changes
    remaining <- NULL
    if (primary && !is.null(ch$quantity_before)) ch$quantity_before <- qty
    if (e$kind=="split_group") {
      if (!allow_split_change && !ch$remaining)
        invalid("quantity",paste("The full split of",g$label,"must equal its inventory. Edit the split destinations together."))
      remaining <- ch$remaining <- ch$remaining+delta
      if (remaining<0L || (!remaining && (!allow_split_change || length(record$children)<2L))) conflict()
    } else if (e$kind=="passage") {
      i <- which(vapply(ch$sources,function(s) s$group_id==gid,logical(1)))
      remaining <- ch$sources[[i]]$remaining <- ch$sources[[i]]$remaining+delta
      if (remaining<0) conflict()
    } else if (!is.null(ch$affected_units)) {
      if (ch$affected_units>qty) conflict()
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
  if (qty<0) invalid("quantity",paste("The correction would overdraw",g$label))
  if (qty>0) {
    clash <- query(db,"SELECT id FROM culture_groups WHERE id!=? AND label=? AND status='active'",gid,g$label)
    if (nrow(clash)) invalid("quantity",paste("Reopening",g$label,"would duplicate the active group",substr(clash$id,1,8)))
  }
  execute(db,"UPDATE culture_groups SET quantity=?,status=? WHERE id=?",qty,if (qty) "active" else "ended",gid)
}

replay_stock_draws <- function(db,stock,initial,impact,id=NULL,value=NULL,record_later=NULL) {
  remaining <- initial
  draws <- records(query(db,"SELECT t.*,e.occurred_at FROM thaw_draws t JOIN events e ON t.event_id=e.id WHERE stock_id=? ORDER BY e.rowid",stock$id))
  for (draw in draws) {
    used <- if (identical(draw$event_id,id)) value else draw$used_vials
    if (used>remaining) invalid("vials","The revised stock cannot cover all recorded thaws.")
    if (used!=draw$used_vials || remaining!=draw$vials_before) {
      thaw <- read_detail(db,draw$event_id)
      thaw$operation$vials <- thaw$changes$vials_used <- used
      thaw$changes$vials_before <- remaining
      thaw$changes$vials_after <- remaining-used
      write_detail(db,draw$event_id,thaw)
      execute(db,"UPDATE thaw_draws SET vials_before=?,used_vials=? WHERE event_id=?",remaining,used,draw$event_id)
      group <- group_snapshot(db,draw$child_id)
      if (!is.null(record_later)) record_later(list(id=draw$event_id,kind="thaw",occurred_at=draw$occurred_at),group)
      impact(group,"Vials after thaw",draw$vials_before-draw$used_vials,remaining-used)
    }
    remaining <- remaining-used
  }
  execute(db,"UPDATE frozen_stocks SET initial_vials=?,remaining_vials=?,revision=revision+1 WHERE id=?",initial,remaining,stock$id)
  impact(group_snapshot(db,stock$source_group_id),"Vials remaining",stock$remaining_vials,remaining)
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

  if (field=="sampled_quantity") {
    if (!is.null(value) && value>target$qty) invalid("quantity","Sample exceeds the group size at the time of observation.")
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
      if (value>target$qty) invalid("quantity","Not enough vessels at the time of this operation.")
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
      if (d$changes$remaining>0L) {
        if (remaining<1L) invalid("quantity","A partial split must leave at least one vessel in the source.")
        adjust(group_id,remaining-d$changes$remaining)
        d$changes$remaining <- remaining
      } else if (remaining!=0L) invalid("quantity","Full split destinations must add up to the original group size.")
    }
    for (i in seq_along(value)) {
      n <- value[[i]]$quantity
      delta <- n-changes$previous[[i]]$quantity
      if (field=="source_quantities") {
        s <- d$changes$sources[[i]]
        if (delta>s$remaining) invalid("quantity",paste("Insufficient vessels in",changes$labels[[i]]))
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
  # apply_lifecycle already increments the edited group's revision once.
  others <- setdiff(vapply(impacts,function(i) i$group_id,""),group_id)
  for (other in others) execute(db,"UPDATE culture_groups SET revision=revision+1 WHERE id=?",other)
  impacts
}
