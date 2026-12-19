# Each edit targets one original event. Keep dependent quantities, identity and lineage intact.
editable_fields <- function(kind, operation) {
  if (kind=="note") return(c("note","occurred_at"))
  c(if (kind=="observe") "confluence_pct", "note", "performed_by",
    if (kind %in% c("register_group","freeze","thaw","harvest_cells","harvest_supernatant","end")) "quantity",
    if (kind %in% c("freeze","thaw")) "vials",
    if (kind=="passage") "source_quantities",
    if (kind %in% branch_kinds && length(operation$outputs)) "destination_quantities",
    "passage",
    switch(kind,
      register_group=c("medium","location"),
      observe=c("value_basis","occurred_at","scope","sampled_quantity"),
      feed=c("medium","washed","occurred_at"),
      treat=c("treatment","ongoing","occurred_at"),
      end_treatment="occurred_at",
      passage=if (!is.null(operation$count_mode)) "instrument",
      freeze=c("stock_label","storage_location",names(freezing_fields),"vial_contents"),
      thaw=c("location","medium",if (is.null(operation$stock_id)) "external_source"),
      harvest_cells=, harvest_supernatant=c("sample_label","volume_ml")))
}

replacement_key <- function(field) {
  switch(field, note="replacement_note", confluence_pct=,viability_pct="replacement_pct",
    occurred_at=,culture_start="replacement_at", volume_ml=,volume_per_vessel_ml=,volume_per_vial_ml="replacement_volume_ml",
    vessel_id=,cell_line_id="replacement_id",seed_live_per_unit=,live_cells_ml=,cells_per_vial="replacement_value",
    measurement="replacement_measurement",destinations="destination_changes",freeze="replacement_freeze",
    ongoing="replacement_ongoing", washed="replacement_washed",
    quantity=,vials=,sampled_quantity="replacement_quantity", passage="replacement_passage",
    source_quantities=,destination_quantities="replacement_quantities",
    vial_contents=names(vial_fields), "replacement_text")
}

# For a split or passage destination the creation record belongs to its source.
group_creation_event <- function(db,id) {
  birth <- query(db,"SELECT id,kind,occurred_at FROM events
    WHERE (group_id=? AND kind IN ('register_group','thaw'))
      OR id IN (SELECT event_id FROM group_relations WHERE child_id=?)
    ORDER BY rowid LIMIT 1",id,id)
  if (!nrow(birth)) invalid("event_id","The original group record could not be found.")
  birth
}

edit_target <- function(db, id, group, child_passage=FALSE) {
  rows <- records(query(db, "SELECT e.id,e.kind,e.occurred_at,e.event_order,e.effective_note AS note,
    e.performed_by,e.medium,e.target_quantity,o.effective_pct AS confluence_pct,o.value_basis,
    o.effective_live_cells_ml AS live_cells_ml,o.effective_volume_ml AS volume_per_vessel_ml,
    o.sampled_quantity,o.scope,d.detail_json,s.storage_location
    FROM effective_events e LEFT JOIN effective_observations o ON o.event_id=e.id
    LEFT JOIN event_details d ON d.event_id=e.id
    LEFT JOIN frozen_stocks s ON s.freeze_event_id=e.id WHERE e.id=? AND
      (e.group_id=? OR (? AND EXISTS (SELECT 1 FROM group_relations r
        WHERE r.event_id=e.id AND r.child_id=?)))",id,group$id,child_passage,group$id))
  if (!length(rows)) invalid("event_id","Choose a record belonging to this group.")
  event <- rows[[1]]
  if (event$kind=="correct") invalid("event_id","Apply a further correction to the original event.")
  detail <- if (!is.null(event$detail_json)) decode(event$detail_json)
  if (event$kind=="passage") {
    sources <- detail$changes$sources
    labels <- source_group_labels(db,vapply(sources,`[[`,"","group_id"))
    detail$changes$sources <- label_passage_sources(sources,labels,detail$changes$rename)
  }
  event$detail_json <- NULL
  event$detail <- detail
  op <- detail$operation
  if (identical(op$kind,"end_treatment")) event$kind <- "end_treatment"
  if (event$kind=="treat") event$ongoing <- isTRUE(op$ongoing)
  if (event$kind=="feed") event$washed <- isTRUE(op$washed)
  event$fields <- editable_fields(event$kind, op)
  if (event$kind=="observe" && !is.null(event$live_cells_ml)) {
    event$fields <- c(names(suspension_reading),setdiff(event$fields,"confluence_pct"))
    event$viability_pct <- op$viability_pct
  }
  if (event$kind %in% c("register_group","thaw")) event$renamed <- group_has_rename(db,group$id)
  event$passage <- group$passage
  event$quantity <- if (event$kind=="register_group") event$target_quantity else op$quantity
  event$vials <- op$vials
  event$source_quantities <- lapply(detail$changes$sources,function(s) list(quantity=s$harvested))
  event$destination_quantities <- lapply(op$outputs,function(d) list(quantity=d$quantity))
  event$source_labels <- lapply(detail$changes$sources,function(s) s$label)
  event$destination_labels <- lapply(op$outputs,function(d) d$label)
  event$location <- group$location
  if (event$kind %in% c("register_group","thaw")) event$medium <- group$medium
  event$stock_label <- op$label
  event$sample_label <- op$label
  event$display_volume_unit <- op$display_volume_unit %||% "mL"
  event$vial_contents <- op[intersect(names(vial_fields),names(op))]
  if (!length(event$vial_contents)) event$vial_contents <- NULL
  for (key in c("volume_ml","treatment","instrument","external_source",names(freezing_fields))) event[[key]] <- op[[key]]
  event
}

check_edit_time <- function(db, group, event, at) {
  # Observations, feeds, treatments and notes may move within the same membership interval.
  bounds <- query(db, paste0("SELECT ",record_action_sql," AS kind,e.occurred_at,e.sort_at,e.rowid AS position,g.label
    FROM ordered_events e JOIN culture_groups g ON g.id=e.group_id
    WHERE e.kind IN ('split_group','passage','thaw','freeze','harvest_cells','end')
    AND ((e.group_id=? AND e.kind!='split_group') OR EXISTS (SELECT 1 FROM group_relations r WHERE r.event_id=e.id
      AND (r.child_id=? OR (r.parent_id=? AND r.relation!='thaw'))))
    ORDER BY e.rowid DESC"),group$id,group$id,group$id)
  check_not_before(group,event$kind,at,bounds[bounds$position<event$event_order,],"replacement_at")
  check_not_after(group,event$kind,at,bounds[bounds$position>event$event_order,],"replacement_at")
  if (event$kind=="end_treatment")
    check_not_before(group,event$kind,at,treatment_starts(db,event$detail$operation$treatment_ids),"replacement_at")
  if (isTRUE(event$ongoing))
    check_not_after(group,event$kind,at,treatment_ends(db,event$id),"replacement_at")
}

# Rebuild the initial medium at each split using only feeds recorded before
# that transfer.
split_medium_changes <- function(db,id) {
  records(query(db,"WITH RECURSIVE carry(gid,medium,event_id) AS (
    SELECT id,medium,NULL FROM culture_groups WHERE id=?
    UNION ALL
    SELECT r.child_id,coalesce((
      SELECT f.medium FROM ordered_events f WHERE f.group_id=r.parent_id AND f.kind='feed'
        AND f.medium IS NOT NULL AND f.rowid<e.rowid
      ORDER BY f.sort_at DESC,f.rowid DESC LIMIT 1),c.medium),e.id
    FROM carry c JOIN group_relations r ON r.parent_id=c.gid
    JOIN events e ON e.id=r.event_id WHERE r.relation='split'
  ) SELECT g.id,g.label,g.medium AS previous,c.medium AS replacement,e.id AS event_id,e.kind,e.occurred_at
    FROM carry c JOIN culture_groups g ON g.id=c.gid JOIN events e ON e.id=c.event_id
    WHERE g.medium IS NOT c.medium ORDER BY e.rowid,g.rowid",id))
}

replacement_fields <- function(op) {
  field <- op$field
  keys <- replacement_key(field)
  supplied <- setdiff(names(op),c("kind","group_id","event_id","field","reason","performed_by","clear_value"))
  clear <- isTRUE(op$clear_value)
  if (field=="volume_ml" && !clear) supplied <- setdiff(supplied,"replacement_volume_unit")
  if (length(setdiff(supplied,keys)) || clear == (length(supplied)>0))
    input_error("field",paste("Supply only",paste(keys,collapse=" or "),"for this field."),edit_labels[[field]])
  supplied
}

prepare_correction <- function(db, op, group, target=edit_target(db,op$event_id,group,child_passage=op$field=="passage")) {
  field <- op$field
  label <- edit_labels[[field]]
  if (!field %in% target$fields)
    input_error("field",sprintf("Cannot be edited on this %s record.",time_action(target$kind)),label)
  supplied <- replacement_fields(op)
  clear <- isTRUE(op$clear_value)
  keys <- replacement_key(field)
  before <- target[[field]]
  if (clear) {
    if (target$kind=="note") invalid("field","A standalone note requires text and a date.")
    optional <- c("note","performed_by","location","stock_label","storage_location","vial_contents","instrument","passage","sample_label",
                  "medium","volume_ml","volume_per_vessel_ml","viability_pct","external_source","sampled_quantity",names(freezing_fields))
    if (!field %in% optional) input_error("field","This field is required. Enter a value before saving.",label)
    after <- NULL
  } else if (field=="vial_contents") {
    validate_vial_contents(op)
    after <- op[supplied]
  } else {
    after <- op[[keys]]
    if (keys=="replacement_text") {
      source_key <- switch(field,stock_label=,sample_label="label",field)
      spec <- operation_schemas[[target$kind]]$properties[[source_key]]
      validate_string(after,"replacement_text",spec,label)
    }
  }
  if (field=="occurred_at") {
    after <- performed_date(after,"replacement_at")
    if (after==utc_minute(before)) input_error("field","The date and time are unchanged.",label)
    check_edit_time(db,group,target,after)
    op$replacement_at <- after
  }
  if (field=="ongoing" && !after) check_treatment_removal(db,target$id,field)
  if (field=="stock_label") check_stock_label(db,after,target$id,"replacement_text")
  if (field=="volume_ml" && !clear) op$replacement_volume_unit <- op$replacement_volume_unit %||% target$display_volume_unit
  if (json(before)==json(after) && !(field=="volume_ml" && !clear && op$replacement_volume_unit!=target$display_volume_unit))
    input_error("field","This value is unchanged.",label)
  # Validate the supplied record first. A passage correction then belongs to
  # the group's creation record even when the caller selected a later event.
  if (field=="passage") {
    target <- group_creation_event(db,group$id)
    op$event_id <- target$id
  }
  changes <- list(target_event_id=target$id, target_kind=target$kind, target_at=target$occurred_at,
                  field=field, previous=before, replacement=after, reason=op$reason)
  if (field=="volume_ml") {
    changes$previous_unit <- target$display_volume_unit
    changes$replacement_unit <- op$replacement_volume_unit
  }
  if (field=="source_quantities") changes$labels <- target$source_labels
  if (field=="destination_quantities") changes$labels <- target$destination_labels
  if (field=="passage") changes$anchor <- group$label
  list(operation=op,expected_revision=group$revision,changes=changes)
}

# Check each field's own impact after replay, while the preview still holds
# its proposed values. A combined Freeze & Passage edits the whole stock.
correction_warnings <- function(db,ch) {
  if (ch$field=="passage" && has_external_pool_source(db,ch$impact))
    return(list("A downstream pool also has sources outside this branch. Its destinations follow the corrected branch. Other sources keep their recorded passage."))
  if ((ch$field=="stock_label" && is.null(ch$replacement)) ||
      (ch$field=="freeze" && !is.null(ch$previous$label) && !is.null(ch$replacement) && is.null(ch$replacement$label)))
    return(list("Missing stock label"))
  if (identical(ch$target_kind,"passage") && ch$field %in% c("source_quantities","destination_quantities"))
    return(allocation_warnings(read_detail(db,ch$target_event_id)$changes))
  list()
}

# Standalone drafts must leave the stored values untouched. Shiny batches
# already have a transaction for the entire sequence of fields.
plan_correction <- function(db,op,group,draft_id=NULL) {
  target <- edit_target(db,op$event_id,group,child_passage=op$field=="passage")
  if (op$field %in% record_edit_fields[[target$kind]])
    return(plan_record_edit(db,op,group,target,draft_id))
  plan <- prepare_correction(db,op,group,target)
  with_preview(db,{
    if (op$field %in% c(inventory_fields,"medium","location","occurred_at","treatment","ongoing"))
      plan$changes$impact <- apply_correction(db,plan$changes,group$id)
    plan$warnings <- correction_warnings(db,plan$changes)
    plan
  })
}

# Preview only descendants that could inherit a changed start or stop.
branch_treatments <- function(db,gid) {
  groups <- records(query(db,paste0("WITH RECURSIVE branch(id) AS (
    SELECT ? UNION SELECT r.child_id FROM branch b JOIN group_relations r ON r.parent_id=b.id
    WHERE ",treatment_link_sql,"
  ) SELECT id,label FROM culture_groups WHERE id IN branch ORDER BY rowid"),gid))
  group_treatments(db,groups)
}

treatment_impacts <- function(db,gid,before,ids,include_owner=TRUE) {
  after <- group_treatments(db,before)
  selected <- function(g) Filter(function(t) t$id %in% ids,g$ongoing_treatments)
  describe <- function(rows) {
    if (length(rows)) paste(vapply(rows,function(t)
      paste(t$treatment,local_time(t$occurred_at,display_zone(),disambiguate=TRUE),sep=" · "),""),
      collapse=", ")
  }
  effects <- list()
  for (i in seq_along(before)) {
    g <- before[[i]]
    if (!include_owner && g$id==gid) next
    old <- selected(g)
    new <- selected(after[[i]])
    if (!identical(old,new)) effects[[length(effects)+1L]] <- list(group_id=g$id,label=g$label,
      metric="Ongoing treatments",previous=describe(old),replacement=describe(new))
  }
  effects
}

end_treatment_impacts <- function(db,id,previous,replacement) {
  lapply(records(treatment_ends(db,id)),function(end)
    list(group_id=end$group_id,label=end$label,
         metric=paste("End treatment",local_time(end$occurred_at,display_zone()),sep=" · "),
         previous=previous,replacement=replacement))
}

# Update the current values and their read models in the same transaction as the audit entry.
# Saved request payloads and all earlier correction entries remain immutable.
apply_correction <- function(db, changes, group_id, defer_medium=FALSE) {
  id <- changes$target_event_id
  field <- changes$field
  kind <- changes$target_kind
  value <- changes$replacement
  if (field %in% inventory_fields) return(reconcile_inventory(db,changes,group_id))
  if (field %in% c("note","confluence_pct","live_cells_ml","volume_per_vessel_ml")) return() # Supplied by the effective_* views.
  treatment <- kind=="treat" && field %in% c("treatment","ongoing","occurred_at")
  if (treatment) before <- branch_treatments(db,group_id)
  moved <- if (field=="occurred_at") revise_event_time(db,changes)
  if (field=="performed_by") execute(db,"UPDATE events SET performed_by=? WHERE id=?",value,id)
  if (field=="value_basis") execute(db,"UPDATE observations SET value_basis=? WHERE event_id=?",value,id)
  if (field=="scope") execute(db,"UPDATE observations SET scope=? WHERE event_id=?",value,id)
  if (field=="medium") {
    execute(db,"UPDATE events SET medium=? WHERE id=?",value,id)
    if (kind!="feed") execute(db,"UPDATE culture_groups SET medium=? WHERE id=?",value,group_id)
  }
  impact <- NULL
  if (field=="location") impact <- update_episode_condition(db,group_id,field,value)
  affects_medium <- field=="medium" || (field=="occurred_at" && kind=="feed") || "feed" %in% moved
  if (affects_medium && !defer_medium) {
    impact <- lapply(split_medium_changes(db,group_id),function(row)
      list(group_id=row$id,label=row$label,metric="Initial medium",
           previous=row$previous,replacement=row$replacement))
    for (child in impact)
      execute(db,"UPDATE culture_groups SET medium=? WHERE id=?",child$replacement,child$group_id)
  }
  if (field=="volume_ml") execute(db,"UPDATE harvest_samples SET volume_ml=? WHERE event_id=?",value,id)
  if (field=="sample_label") execute(db,"UPDATE harvest_samples SET label=? WHERE event_id=?",value,id)
  if (field=="stock_label") execute(db,"UPDATE frozen_stocks SET label=?,revision=revision+1 WHERE freeze_event_id=?",value,id)
  if (field=="storage_location") execute(db,"UPDATE frozen_stocks SET storage_location=?,revision=revision+1 WHERE freeze_event_id=?",value,id)
  if (field %in% names(freezing_fields)) execute(db,"UPDATE frozen_stocks SET revision=revision+1 WHERE freeze_event_id=?",id)
  if (field=="vial_contents")
    execute(db,"UPDATE frozen_stocks SET cells_per_vial=?,wells_per_vial=?,confluence_pct=?,revision=revision+1
      WHERE freeze_event_id=?",value$cells_per_vial,value$wells_per_vial,value$confluence_pct,id)

  if (field %in% c("washed","viability_pct"))
    execute(db,"INSERT OR IGNORE INTO event_details VALUES (?,?)",id,json(list(operation=list(kind=kind))))
  if (kind=="register_group" || (kind=="observe" && field!="viability_pct")) return(impact)
  detail <- read_detail(db,id)
  if (is.null(detail)) return(impact)
  if (field=="vial_contents") {
    for (key in names(vial_fields)) {
      detail$operation[[key]] <- value[[key]]
      detail$changes[[key]] <- value[[key]]
    }
  } else {
    key <- switch(field,stock_label=,sample_label="label",field)
    detail$operation[[key]] <- value
    if (field=="volume_ml") {
      detail$operation$display_volume_unit <- changes$replacement_unit
      detail$changes$display_volume_unit <- changes$replacement_unit
    }
    if (field %in% c("sample_label","external_source","volume_ml","stock_label","storage_location","treatment",names(freezing_fields))) {
      changed <- switch(field,sample_label="sample",external_source="source",field)
      detail$changes[[changed]] <- value
    }
    if (field=="instrument") detail$changes$measurement$input$instrument <- value
  }
  write_detail(db,id,detail)
  if (treatment) {
    impact <- c(impact,treatment_impacts(db,group_id,before,id,include_owner=FALSE))
    display <- function(x) if (field=="occurred_at") local_time(x,display_zone(),disambiguate=TRUE) else x
    impact <- c(impact,end_treatment_impacts(db,id,display(changes$previous),display(value)))
  }
  impact
}
