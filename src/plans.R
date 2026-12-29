# Plans are a separate ledger. Only an explicit record link can complete an operation.
plan_kinds <- list(task="Task", observe="Observation", feed="Medium change",
  passage="Passage", split_group="Split",
  treat="Treat", freeze="Freeze", thaw="Thaw", harvest_cells="Harvest cells",
  harvest_supernatant="Collect supernatant", end="End", register_group="Register group")

plan_starts <- c("register_group","thaw")
plan_fields <- c("kind","title","notes","day","time","group_id","planned_id","destinations","amounts")
planned_display <- function(d) d$display_label %||% d$label

# The display hint is derived from the original plan item. It never becomes
# a reserved label, a join key or an actual destination's starting name.
planned_display_sql <- function(alias) {
  sql <- "CASE WHEN future.label!='' THEN future.label WHEN future.id IS NOT NULL THEN
    coalesce((SELECT CASE src.kind
      WHEN 'thaw' THEN 'Thaw' WHEN 'register_group' THEN 'Register group'
      ELSE 'Destination ' || dest.position || ' · ' ||
        coalesce(actual.label,nullif(proposed.label,''),'Unassigned') END ||
      ' · ' || coalesce(src.day,'Date open')
      FROM plan_destinations dest JOIN plan_items src ON src.id=dest.item_id
      LEFT JOIN culture_groups actual ON actual.id=src.group_id
      LEFT JOIN planned_groups proposed ON proposed.id=src.planned_id
      WHERE dest.planned_id=future.id
      ORDER BY src.status='canceled',src.day IS NULL,src.day,src.time,src.rowid LIMIT 1),
      'Unnamed destination · ' || substr(future.id,1,6)) END"
  gsub("future.",paste0(alias,"."),sql,fixed=TRUE)
}

# Hide retired observation counts from forms, copies and read tools alike.
plan_select_body <- paste0("i.id,i.plan_id,i.kind,i.title,i.notes,i.day,i.time,i.group_id,i.planned_id,
  i.status,i.needs_review,i.revision,i.event_id,i.completed_at,
  CASE WHEN i.kind!='observe' THEN i.amounts_json END AS amounts_json,
  p.name AS plan_name, coalesce(g.label,",planned_display_sql("f"),") AS group_label,
  g.status AS group_status,e.occurred_at AS performed_at,
  CASE WHEN i.kind IN ('passage','register_group','thaw') THEN (
    SELECT json_group_array(json_object('planned_id',planned_id,'label',label))
    FROM (SELECT d.planned_id,pg.label FROM plan_destinations d
      JOIN planned_groups pg ON pg.id=d.planned_id WHERE d.item_id=i.id ORDER BY d.position)
  ) END AS destination_json
  FROM plan_items i JOIN plans p ON p.id=i.plan_id
  LEFT JOIN culture_groups g ON g.id=i.group_id LEFT JOIN planned_groups f ON f.id=i.planned_id
  LEFT JOIN events e ON e.id=i.event_id")
plan_select <- paste("SELECT",plan_select_body)

plan_records <- function(df) lapply(records(df),function(i) {
  if (!is.null(i$destination_json)) {
    i$destinations <- decode(i$destination_json)
    for (j in seq_along(i$destinations)) {
      label <- i$destinations[[j]]$label
      i$destinations[[j]]$display_label <- if (nzchar(label)) label else if (i$kind %in% plan_starts)
        paste(plan_kinds[[i$kind]],i$day %||% "Date open",sep=" · ") else paste("Destination",j)
    }
  }
  i$destination_json <- NULL
  i["amounts"] <- list(if (!is.null(i$amounts_json)) decode(i$amounts_json))
  i$amounts_json <- NULL
  i
})

# Keep completed and canceled references available by ID for copies and
# follow-ups. Only pending sources and destinations still reserve their names.
pending_planned_ids <- "SELECT planned_id FROM plan_items WHERE status='pending' AND planned_id IS NOT NULL
  UNION ALL
  SELECT d.planned_id FROM plan_destinations d JOIN plan_items i ON i.id=d.item_id WHERE i.status='pending'"
plan_placeholders <- paste0("SELECT p.id,p.label,",planned_display_sql("p")," AS display_label,
  p.id IN (",pending_planned_ids,") AS pending FROM planned_groups p
  WHERE EXISTS (SELECT 1 FROM plan_items i WHERE i.planned_id=p.id)
    OR EXISTS (SELECT 1 FROM plan_destinations d WHERE d.planned_id=p.id)")

plan_version <- function(db) query(db,"SELECT coalesce(max(seq),0) AS n FROM plan_history")$n[[1]]

plan_text <- function(x,field,max=120L) {
  if (is.null(x)) return(NULL)
  x <- checked_text(x,field,max)
  if (nzchar(x)) x
}
plan_id_value <- function(x) {
  if (!scalar_text(x) || !grepl(id_field$pattern,x)) invalid("schedule","Choose a valid item or group.")
  x
}
plan_item <- function(db,id) {
  result <- plan_records(query(db,paste(plan_select,"WHERE i.id=?"),plan_id_value(id)))
  if (!length(result)) invalid("schedule","This item is no longer on the schedule. Reopen Plans to see the current items.")
  result[[1]]
}
plan_item_summary <- function(item) {
  if (is.null(item$kind)) return("This scheduled item")
  what <- if (item$kind=="task") paste0("Task “",item$title,"”") else plan_kinds[[item$kind]]
  paste(c(what,if (!is.null(item$group_label)) paste0("for “",item$group_label,"”"),
          if (!is.null(item$day)) paste("on",item$day),item$time),collapse=" ")
}
plan_validate_revision <- function(item,revision) {
  if (!is.numeric(revision) || length(revision)!=1L || !isTRUE(item$revision==revision))
    invalid("schedule",paste(plan_item_summary(item),"changed. Reopen it in Plans to review the latest version."))
  invisible(item)
}
plan_audit <- function(db,id,action,before,reason,source_id=NULL) {
  after <- plan_item(db,id)
  execute(db,"INSERT INTO plan_history
    (item_id,revision,action,reason,recorded_at,source_id,before_json,after_json)
    VALUES (?,?,?,?,?,?,?,?)",id,after$revision,action,reason,utc_now(),source_id,
    if (!is.null(before)) json(before),json(after))
  id
}
plan_set_destinations <- function(db,id,destinations,previous=NULL) {
  ids <- vapply(destinations,`[[`,"","planned_id")
  if (identical(ids,vapply(previous,`[[`,"","planned_id"))) return()
  if (length(previous)) execute(db,"DELETE FROM plan_destinations WHERE item_id=?",id)
  if (length(ids))
    execute(db,"INSERT INTO plan_destinations(item_id,position,planned_id) VALUES (?,?,?)",
            rep(id,length(ids)),seq_along(ids),ids)
}

# Caller owns the transaction, including any related actual record.
plan_insert <- function(db,values,action="Created",reason=NULL,source_id=NULL) {
  if (!values$kind %in% names(plan_kinds)) invalid("Item","Choose a supported operation or task.")
  id <- new_id(db)
  execute(db,"INSERT INTO plan_items
    (id,plan_id,kind,title,notes,day,time,group_id,planned_id,amounts_json) VALUES (?,?,?,?,?,?,?,?,?,?)",
    id,values$plan_id,values$kind,values$title,values$notes,values$day,values$time,
    values$group_id,values$planned_id,if (!is.null(values$amounts)) json(values$amounts))
  if (length(values$destinations)) plan_set_destinations(db,id,values$destinations)
  plan_audit(db,id,action,NULL,reason,source_id)
}
plan_output_ids <- function(i) vapply(i$destinations,`[[`,"","planned_id")
plan_group_ids <- function(i) c(i$planned_id,plan_output_ids(i))

plan_change <- function(db,id,revision,changes,action,reason=NULL,before=plan_item(db,id)) {
  plan_update(db,before,revision,changes)
  plan_audit(db,id,action,before,reason)
}

# A batch writes its history only after all group display names are final.
plan_update <- function(db,before,revision,changes,reservations=plan_reservations(db)) {
  id <- before$id
  plan_validate_revision(before,revision)
  if (identical(changes$status,"pending")) {
    for (planned in plan_group_ids(before)) reserve_saved_group(db,reservations,planned)
  }
  if ("destinations" %in% names(changes)) {
    plan_set_destinations(db,id,changes$destinations,before$destinations)
    changes$destinations <- NULL
  }
  columns <- names(changes)
  stopifnot(is_object(changes),all(columns %in% c(plan_fields,"plan_id","needs_review","event_id","status","completed_at")))
  if ("amounts" %in% columns) {
    columns[columns=="amounts"] <- "amounts_json"
    if (!is.null(changes$amounts)) changes$amounts <- json(changes$amounts)
  }
  assignments <- c(if (length(columns)) paste0(columns,"=?"),"revision=revision+1")
  sql <- paste0("UPDATE plan_items SET ",paste(assignments,collapse=",")," WHERE id=? AND revision=?")
  n <- do.call(execute,c(list(db,sql),unname(changes),list(id,revision)))
  if (n!=1L) invalid("schedule","The item has changed. Reopen Plans.")
}

# Copy an explicitly assigned follow-up with its original output only while
# the assignment is still in effect. A later manual move ends that association.
plan_assignment_origins <- function(db) {
  rows <- query(db,"SELECT h.item_id, json_extract(h.before_json,'$.planned_id') AS planned_id
    FROM plan_history h JOIN plan_items i ON i.id=h.item_id
    WHERE h.action='Assigned group' AND json_extract(h.after_json,'$.group_id')=i.group_id
      AND NOT EXISTS (SELECT 1 FROM plan_history later
        WHERE later.item_id=h.item_id AND later.revision>h.revision
          AND json_extract(later.after_json,'$.group_id') IS NOT i.group_id)")
  stats::setNames(as.list(rows$planned_id),rows$item_id)
}

plan_snapshot <- function(db,zone,at=Sys.time()) {
  today <- format(at,"%Y-%m-%d",tz=zone)
  clock <- format(at,"%H:%M",tz=zone)
  stored <- stored_group_labels(db)
  assigned <- plan_assignment_origins(db)
  # Keep the tie-breaker in the editor snapshot only, out of records and exports.
  sql <- paste("SELECT i.rowid AS entry_order,",plan_select_body,"ORDER BY i.day IS NULL,i.day,i.time,i.rowid")
  list(today=today,now=clock,zone=zone,kinds=plan_kinds,
    items=lapply(plan_records(query(db,sql)),function(i) {
      i$assigned_from <- assigned[[i$id]]
      i$title <- i$title %||% plan_kinds[[i$kind]]
      i$needs_review <- i$needs_review==1L
      i$overdue <- i$status=="pending" && !is.null(i$day) &&
        (i$day<today || (i$day==today && !is.null(i$time) && i$time<clock))
      i
    }),
    vessels=lapply(reference_vessels(db),`[`,c("id","name","unit")),
    groups=records(query(db,"SELECT g.id,g.label,g.status,g.quantity,g.vessel_id,g.culture_mode,v.unit
      FROM culture_groups g JOIN vessels v ON v.id=g.vessel_id ORDER BY g.status,g.label COLLATE NOCASE")),
    previous_label_keys=as.list(unique(stored$label[stored$previous])),
    planned=records(query(db,paste(plan_placeholders,"ORDER BY p.label COLLATE NOCASE"))))
}

plan_schedule <- function(day,time,zone) {
  day <- plan_text(day,"Date",10)
  time <- plan_text(time,"Time",5)
  if (!is.null(day)) calendar_date(day,"Date")
  if (!is.null(time)) {
    if (is.null(day)) invalid("Date","Choose a day for the time or clear both fields.")
    if (!grepl("^([01][0-9]|2[0-3]):[0-5][0-9]$",time)) invalid("Time","Use HH:MM.")
    stamp <- paste(day,time)
    instant <- as.POSIXct(stamp,format="%Y-%m-%d %H:%M",tz=zone)
    if (is.na(instant) || format(instant,"%Y-%m-%d %H:%M",tz=zone)!=stamp)
      invalid("Time","That time does not exist in the lab time zone.")
  }
  list(day=day,time=time)
}
plan_group <- function(db,id,previous=NULL) {
  row <- query(db,"SELECT label,status FROM culture_groups WHERE id=?",plan_id_value(id))
  if (!nrow(row)) invalid("Group","This group is no longer available. Choose an active group.")
  if (row$status!="active" && !identical(previous,id))
    invalid("Group",sprintf("“%s” has ended. Choose an active group.",row$label))
  id
}

new_planned_group <- function(db,label) {
  id <- new_id(db)
  execute(db,"INSERT INTO planned_groups VALUES (?,?)",id,label)
  id
}

plan_reservations <- function(db) {
  groups <- new.env(parent=emptyenv())
  groups$saved <- query(db,plan_placeholders)
  groups$reserved <- label_keys(groups$saved$label[groups$saved$pending==1L])
  groups$actual <- stored_group_labels(db)$label
  groups
}

# Copies, new follow-ups, Restore and Reopen can all bring a proposal back
# into use. A linked start or passage can own the name until Void removes it.
reserve_saved_group <- function(db,groups,id) {
  position <- match(plan_id_value(id),groups$saved$id)
  if (is.na(position)) invalid("Group","This planned group is no longer available. Select another group or create a new planned group.")
  label <- groups$saved$label[position]
  if (groups$saved$pending[position] || !nzchar(label)) return(position)
  key <- label_keys(label)
  if (key %in% groups$reserved)
    invalid("Group",sprintf("Another planned group now reserves “%s”. Choose a different group or free that label in Plans.",label))
  if (key %in% groups$actual) {
    outputs <- query(db,"SELECT g.label FROM plan_destinations d JOIN plan_items i ON i.id=d.item_id
      JOIN events e ON e.id=i.event_id LEFT JOIN group_relations r ON r.event_id=e.id
      JOIN culture_groups g ON g.id=CASE WHEN e.kind IN ('register_group','thaw') THEN e.group_id ELSE r.child_id END
      WHERE d.planned_id=?",id)
    if (!key %in% label_keys(outputs$label))
      invalid("Group",sprintf("A culture now uses “%s”. Choose a different group or free that label in Cultures.",label))
  }
  groups$reserved <- c(groups$reserved,key)
  groups$saved$pending[position] <- 1L
  position
}

# Capture all destination keys before saving any item. A follow-up can appear
# before the passage that defines the key, including when the name is blank.
plan_draft_groups <- function(db,rows,previous,copying) {
  created <- plan_reservations(db)
  for (i in seq_along(rows)) {
    destinations <- rows[[i]]$destinations %||% list()
    if (!is.list(destinations)) invalid("Destination","Choose planned destinations.")
    original <- previous[[i]]$destinations
    copied <- vapply(original,`[[`,"","planned_id")
    for (d in destinations) {
      if (!is_object(d)) invalid("Destination","Choose a planned destination.")
      key <- plan_text(d$planned_key,"Planned group")
      if (!is.null(key)) {
        name <- plan_text(d$planned_label,"Planned group") %||% ""
        if (!is.null(created$definitions[[key]]) && created$definitions[[key]]!=name)
          invalid("Destination","This destination has two labels. Use the same label wherever you select it.")
        created$definitions[[key]] <- name
      }
      # Every copied output gets a fresh ID, even when the original was named.
      # All copied references to the same original ID share its replacement.
      id <- d$planned_id
      if (copying && scalar_text(id) && id %in% copied && is.null(created$copies[[id]]))
        created$copies[[id]] <- new_planned_group(db,"")
    }
  }
  created
}

reserve_planned_name <- function(created,label) {
  if (!nzchar(label)) return()
  key <- label_keys(label)
  if (key %in% created$reserved || key %in% created$actual)
    invalid("Group",sprintf("A group already uses “%s”. Enter a different planned group label.",label))
  created$reserved <- c(created$reserved,key)
}

plan_placeholder <- function(db,row,created,destination=FALSE,previous=NULL) {
  label <- plan_text(row$planned_label,"Planned group")
  planned <- plan_text(row$planned_id,"Planned group")
  if (!is.null(planned)) {
    id <- created$copies[[planned]] %||% planned
    if (id==planned) position <- reserve_saved_group(db,created,planned)
    if (!is.null(label)) {
      original <- plan_output_ids(previous)
      if (!destination || (id==planned && (nzchar(created$saved$label[position]) || !planned %in% original)))
        invalid("Group","Only an unnamed destination on this item can be named here.")
      if (is.null(created$renamed[[id]])) reserve_planned_name(created,label)
      else if (created$renamed[[id]]!=label) invalid("Group","This destination has two labels. Use the same label wherever you select it.")
      created$renamed[[id]] <- label
    }
    return(id)
  }
  draft <- plan_text(row$planned_key,"Planned group")
  if (!is.null(draft)) label <- label %||% created$definitions[[draft]]
  if (is.null(label)) {
    if (destination) label <- ""
    else if (!is.null(draft)) invalid("Group","Select a destination or enter a group label.")
    else return(NULL)
  }
  # Each unnamed occurrence without a shared draft key is independent.
  key <- draft %||% new_id(db)
  if (is.null(created$groups[[key]])) {
    reserve_planned_name(created,label)
    created$groups[[key]] <- list(id=new_planned_group(db,label),label=label)
  }
  if (created$groups[[key]]$label!=label)
    invalid("Group","This planned group has two labels. Use the same label wherever you select it.")
  created$groups[[key]]$id
}

plan_row <- function(db,row,zone,created,previous=NULL) {
  if (!is_object(row) || !scalar_text(row$kind) || !row$kind %in% names(plan_kinds))
    invalid("Item","Choose an operation or a task.")
  title <- if (row$kind=="task") plan_text(row$title,"Task")
  if (row$kind=="task" && is.null(title)) invalid("Task","Enter a task description.")
  group <- plan_text(row$group_id,"Group")
  planned <- plan_placeholder(db,row,created)
  if (!is.null(group) && !is.null(planned)) invalid("Group","Choose either an active group or a planned group for this item.")
  if (!is.null(group)) plan_group(db,group,previous$group_id)
  dest <- row$destinations %||% list()
  if (!is.list(dest) || !is.null(names(dest))) invalid("Destination","Select destinations from the list of planned groups.")
  if (length(dest)>50L) invalid("Destination","A passage can have at most 50 destinations. Remove the extra destinations.")
  if (row$kind %in% plan_starts) {
    if (length(dest)>1L) invalid("Destination","Choose one new group.")
    if ((!is.null(group) || !is.null(planned)) && (length(dest) || !identical(group,previous$group_id) ||
        !identical(planned,previous$planned_id) || !identical(row$kind,previous$kind)))
      invalid("Group","Thaw and Register group start a new group. Leave the source unassigned.")
  } else if (length(dest) && row$kind!="passage") invalid("Destination","Choose Passage, Thaw or Register group for a destination.")
  destinations <- lapply(dest,function(d) {
    if (!is_object(d) || !is.null(d$group_id)) invalid("Destination","Select a planned group.")
    id <- plan_placeholder(db,d,created,destination=TRUE,previous=previous)
    list(planned_id=id)
  })
  ids <- vapply(destinations,`[[`,"","planned_id")
  if (!is.null(planned) && planned %in% ids)
    invalid("Destination",sprintf("Destination %d uses the source group. Choose a different planned group.",match(planned,ids)))
  duplicate <- anyDuplicated(ids)
  if (duplicate)
    invalid("Destination",sprintf("Destination %d uses the same group as destination %d. Choose a different planned group.",
                                  duplicate,match(ids[duplicate],ids)))
  amounts <- plan_amounts(db,row$kind,row$amounts,length(destinations))
  if (!length(destinations) && length(amounts$outputs)) {
    id <- plan_placeholder(db,object(),created,destination=TRUE)
    destinations <- list(list(planned_id=id))
  }
  c(list(kind=row$kind,title=title,notes=plan_text(row$notes,"Notes",2000),
         group_id=group,planned_id=planned,destinations=destinations,
         amounts=amounts),plan_schedule(row$day,row$time,zone))
}

# Generate once, before insertion, so even the first history entry has the
# saved name. Later changes to dates and group assignments do not rename it.
automatic_plan_name <- function(db,items) {
  dates <- vapply(items,function(i) i$day %||% NA_character_,"")
  times <- vapply(items,function(i) i$time %||% "","")
  sorted <- order(dates,times,na.last=TRUE)
  day <- dates[sorted[1]]
  prefix <- if (is.na(day)) "Date open" else format(as.Date(day),"%m/%d")
  targets <- unique(unlist(lapply(items[sorted],function(i) {
    if (i$kind %in% plan_starts && length(i$destinations)) i$destinations[[1]]$planned_id
    else i$group_id %||% i$planned_id
  })))
  labels <- query(db,"SELECT id,label FROM culture_groups UNION ALL SELECT id,label FROM planned_groups")
  label <- labels$label[match(targets,labels$id)]
  label <- label[!is.na(label) & nzchar(label)]
  base <- paste(prefix,if (length(label)) label[1] else "Plan")
  extra <- if (length(targets)>1L) paste0("(+",length(targets)-1L,")") else ""
  taken <- label_keys(query(db,"SELECT name FROM plans WHERE name IS NOT NULL")$name)
  n <- 1L
  repeat {
    suffix <- if (n==1L) extra else paste0(extra,"-",n)
    name <- paste0(substr(base,1L,120L-nchar(suffix)),suffix)
    if (!label_keys(name) %in% taken) return(name)
    n <- n+1L
  }
}

pending_plan <- function(db,id) {
  if (!nrow(query(db,"SELECT 1 FROM plan_items WHERE plan_id=? AND status='pending' LIMIT 1",plan_id_value(id))))
    invalid("Plan","This plan has no pending items. Choose another plan or start a new one.")
  id
}

new_plan <- function(db,name,items=NULL) {
  if (is.null(name) && length(items)) name <- automatic_plan_name(db,items)
  id <- new_id(db)
  execute(db,"INSERT INTO plans VALUES (?,?,?)",id,name,utc_now())
  id
}

# New Grid rows have no original item. Follow their planned output back to
# the copied start, even when the request lists the follow-up first.
copy_plan_source <- function(k,rows,previous,validated,sources) {
  seen <- integer()
  while (is.null(previous[[k]]) && !k %in% seen) {
    seen <- c(seen,k)
    ref <- validated[[k]]$planned_id
    if (is.null(ref)) break
    parents <- which(vapply(validated,function(i)
      ref %in% plan_output_ids(i),TRUE))
    if (length(parents)!=1L) break
    k <- parents[[1]]
  }
  source <- previous[[k]]$plan_id %||% rows[[k]]$plan_id
  # A single remaining copy is a default only for unassigned additions.
  if (is.null(source) && length(sources)==1L) return(sources[[1]])
  if (!scalar_text(source) || !source %in% sources)
    invalid("Plan","Choose a plan for the added item in Review or combine the copies.")
  source
}

# Compare the validated values, ignoring generated destination display labels.
# A newly named destination still needs a history entry on every related item.
same_plan_values <- function(old,fields,renamed) {
  if (any(plan_group_ids(old) %in% renamed)) return(FALSE)
  keys <- setdiff(plan_fields,c("destinations","amounts"))
  all(vapply(keys,function(k) identical(old[[k]],fields[[k]]),TRUE)) &&
    identical(plan_output_ids(old),plan_output_ids(fields)) && identical(json(old$amounts),json(fields$amounts))
}

plan_save <- function(db,a,zone,reason,partitions=NULL,draft_groups=NULL) {
  if (length(setdiff(names(a),c("op","mode","rows","combine","name","reason","append_to"))))
    invalid("Schedule","Unexpected schedule field.")
  rows <- a$rows
  if (!is.list(rows) || !length(rows) || !all(vapply(rows,is_object,TRUE)) ||
      !scalar_text(a$mode) || !a$mode %in% c("new","edit","duplicate"))
    invalid("Schedule","Choose at least one item.")
  name <- plan_text(a$name,"Plan name")
  edit <- a$mode=="edit"
  copying <- a$mode=="duplicate"
  if (!is.null(a$append_to)) {
    if (a$mode!="new" || !is.null(name)) invalid("Plan","Choose a new or existing plan.")
    pending_plan(db,a$append_to)
  }
  action <- if (copying) "Duplicated" else "Created"
  previous <- lapply(rows,function(row) {
    if ((!copying && !edit) || is.null(row$id)) return(NULL)
    old <- plan_item(db,row$id)
    plan_validate_revision(old,row$revision)
    if (edit && old$status!="pending")
      invalid("Schedule",sprintf("%s is %s. Select only pending items to edit.",plan_item_summary(old),old$status))
    old
  })
  old_ids <- unlist(lapply(previous,function(i)i$id))
  if (anyDuplicated(old_ids)) invalid("Schedule","The same item appears twice. Remove one copy from the selection.")
  sources <- unique(unlist(lapply(previous,function(i)i$plan_id)))
  if (copying && !length(sources)) invalid("Schedule","Choose at least one original item to duplicate.")
  if (edit && !length(sources)) invalid("Schedule","Reopen the item to edit it.")
  rename <- edit && length(sources)==1L && "name" %in% names(a)
  created <- if (is.null(draft_groups)) plan_draft_groups(db,rows,previous,copying) else draft_groups
  validated <- lapply(seq_along(rows),function(k) plan_row(db,rows[[k]],zone,created,if (edit) previous[[k]]))
  if (length(created$renamed)) {
    # Preserve the old display in the audit for every linked item. An item
    # edited in this request will get its revision with the rest of its changes.
    renamed <- json(as.list(names(created$renamed)))
    related <- plan_records(query(db,paste(plan_select,"WHERE i.planned_id IN (SELECT value FROM json_each(?))
      OR EXISTS (SELECT 1 FROM plan_destinations d WHERE d.item_id=i.id
      AND d.planned_id IN (SELECT value FROM json_each(?)))"),renamed,renamed))
    for (id in names(created$renamed))
      execute(db,"UPDATE planned_groups SET label=? WHERE id=?",created$renamed[[id]],id)
    for (before in related) if (!before$id %in% old_ids) {
      execute(db,"UPDATE plan_items SET revision=revision+1 WHERE id=?",before$id)
      plan_audit(db,before$id,"Named destination",before,reason)
    }
  }
  targets <- rep(list(NULL),length(rows))
  if (edit) {
    targets <- lapply(rows,function(row) row$plan_id %||% if (length(sources)==1L) sources[[1]])
  } else if (copying && !isTRUE(a$combine)) {
    origin <- vapply(seq_along(rows),copy_plan_source,"",rows,previous,validated,sources)
    for (source in unique(origin)) {
      original <- Filter(function(i) identical(i$plan_id,source),previous)[[1]]
      title <- if (length(sources)==1L && "name" %in% names(a)) name else original$plan_name
      targets[origin==source] <- list(new_plan(db,title,validated[origin==source]))
    }
  } else {
    targets <- lapply(rows,function(row) if (!copying) a$append_to %||% row$plan_id)
    fresh <- vapply(targets,is.null,TRUE)
    if (is.null(partitions)) {
      if (any(fresh)) targets[fresh] <- list(new_plan(db,name,validated[fresh]))
    } else {
      for (key in unique(partitions[fresh])) {
        selected <- which(fresh & partitions==key)
        titles <- unique(unlist(lapply(rows[selected],`[[`,"plan_name")))
        if (length(titles)>1L) invalid("Plan","Use one name per plan key.")
        targets[selected] <- list(new_plan(db,if (length(titles)) titles[[1]],validated[selected]))
      }
    }
  }
  ids <- character()
  for (k in seq_along(rows)) {
    row <- rows[[k]]
    old <- previous[[k]]
    fields <- validated[[k]]
    if (edit && !is.null(old)) {
      if (same_plan_values(old,fields,names(created$renamed))) {
        ids <- c(ids,old$id)
        next
      }
      if (!identical(old$group_id,fields$group_id) || !identical(old$planned_id,fields$planned_id))
        fields$needs_review <- 0L
      id <- plan_change(db,old$id,old$revision,fields,"Edited",reason,before=old)
    } else {
      target <- targets[[k]]
      if (edit && !isTRUE(target %in% sources)) invalid("Plan","Choose an existing plan.")
      if (!edit && !copying && !is.null(row$plan_id) && is.null(a$append_to) &&
          !nrow(query(db,"SELECT id FROM plans WHERE id=?",plan_id_value(target))))
        invalid("Plan","Choose an existing plan.")
      fields$plan_id <- target
      id <- plan_insert(db,fields,action,reason,old$id)
    }
    ids <- c(ids,id)
  }
  if (rename) rename_plan(db,sources[[1]],name,reason)
  result <- list(ids=as.list(ids))
  if (!is.null(partitions)) {
    result$plans <- stats::setNames(targets[!duplicated(partitions) & fresh],unique(partitions[fresh]))
  }
  result
}

# A rename affects even the siblings outside the current selection.
rename_plan <- function(db,id,name,reason) {
  siblings <- plan_records(query(db,paste(plan_select,"WHERE i.plan_id=?"),id))
  if (!length(siblings)) invalid("Plan","Choose an existing plan.")
  if (identical(name,siblings[[1]]$plan_name)) return(invisible(NULL))
  execute(db,"UPDATE plans SET name=? WHERE id=?",name,id)
  for (before in siblings) {
    execute(db,"UPDATE plan_items SET revision=revision+1 WHERE id=?",before$id)
    plan_audit(db,before$id,"Renamed plan",before,reason)
  }
}

# Recheck the complete set shown in Preview, including additions in another tab.
plan_assign_pending <- function(db,planned_id,group_id,versions,reason=NULL) {
  target <- plan_group(db,group_id)
  rows <- query(db,paste(plan_select,"WHERE i.planned_id=? AND i.status='pending'"),plan_id_value(planned_id))
  if (!nrow(rows)) invalid("schedule","The planned group's items changed. Preview again.")
  items <- plan_records(rows)
  check_plan_versions(items,versions)
  for (item in items) plan_change(db,item$id,item$revision,
    list(group_id=target,planned_id=NULL,needs_review=0L),"Assigned group",reason,before=item)
  length(items)
}

plan_mutate <- function(db,a,zone) {
  if (!is_object(a) || !scalar_text(a$op)) invalid("schedule","Invalid request.")
  reason <- plan_text(a$reason,"Reason",2000)
  if (a$op=="save") return(plan_save(db,a,zone,reason))
  if (a$op=="shift") return(plan_shift_apply(db,a,zone,reason))
  i <- plan_item(db,a$id)
  plan_validate_revision(i,a$revision)
  change <- function(fields,action) {
    plan_change(db,i$id,i$revision,fields,action,reason,before=i)
    list(id=i$id,revision=i$revision+1L)
  }
  if (a$op=="restore" && i$status=="canceled") return(change(list(status="pending"),"Restored"))
  if (a$op=="task" && i$kind=="task" && i$status=="completed" && identical(a$checked,FALSE))
    return(change(list(status="pending",completed_at=NULL),"Reopened task"))
  if (i$status!="pending")
    invalid("schedule",sprintf("%s is %s. Reopen it in Plans to see the available actions.",plan_item_summary(i),i$status))
  if (a$op=="task" && i$kind=="task" && isTRUE(a$checked))
    return(change(list(status="completed",completed_at=utc_now(),needs_review=0L),"Completed task"))
  if (a$op=="cancel") return(change(list(status="canceled"),"Canceled"))
  if (a$op=="keep" && i$needs_review==1L)
    return(change(list(needs_review=0L),"Kept original group"))
  if (a$op=="unschedule") return(change(list(day=NULL,time=NULL),"Moved"))
  if (a$op=="move") {
    when <- plan_schedule(a$day,i$time,zone)
    if (is.null(when$day)) invalid("schedule","Choose a destination date.")
    return(change(when,"Moved"))
  }
  if (a$op=="undo") {
    last <- query(db,"SELECT before_json FROM plan_history WHERE item_id=? AND revision=? AND action='Moved'",
                  i$id,i$revision)
    if (!nrow(last)) invalid("schedule","The last change was not a move. Edit the item to set its date.")
    return(change(decode(last$before_json)[c("day","time")],"Undid move"))
  }
  if (a$op=="link") {
    plan_link_saved(db,i,a$revision,a$event_id,reason)
    return(list(id=i$id))
  }
  if (a$op=="assign") {
    if (i$kind %in% plan_starts)
      invalid("Group","Thaw and Register group start a new group. Leave the source unassigned.")
    if (!is.null(i$planned_id))
      return(list(count=plan_assign_pending(db,i$planned_id,a$group_id,a$versions,reason)))
    target <- plan_group(db,a$group_id)
    if (identical(target,i$group_id) && i$needs_review==0L) return(list(count=0L))
    change(list(group_id=target,needs_review=0L),"Assigned group")
    return(list(count=1L))
  }
  invalid("schedule","This change is unavailable for the selected item.")
}

# Compare dependencies inside the write transaction. Unrelated earlier schedules
# and standalone planned groups without a defining operation remain usable.
plan_dependencies <- function(db,ids=character(),status=NULL) {
  # Project a proposed status for both ends of each link. Keep the saved rows
  # intact while discovering which other items must join the same change.
  query(db,"WITH schedule AS (
      SELECT rowid AS entry_order,id,kind,day,time,planned_id,
        CASE WHEN id IN (SELECT value FROM json_each(?)) THEN ? ELSE status END AS status
      FROM plan_items)
    SELECT i.id,i.kind,i.day,i.time,i.planned_id,p.label,
      s.id IS NULL AND EXISTS (SELECT 1 FROM plan_destinations d
        WHERE d.planned_id=i.planned_id) AS canceled_only,
      s.id AS producer,s.day AS start_day,s.time AS start_time
    FROM schedule i JOIN planned_groups p ON p.id=i.planned_id
    LEFT JOIN (SELECT d.planned_id,b.id,b.day,b.time,b.entry_order FROM plan_destinations d
      JOIN schedule b ON b.id=d.item_id WHERE b.status!='canceled') s ON s.planned_id=i.planned_id
    WHERE i.status='pending' AND i.planned_id IS NOT NULL
    ORDER BY s.day IS NULL,s.day,s.time,s.entry_order",json(as.list(ids)),status)
}

# A pending start can lose an output and gain its first follow-up in the
# same edit. Such outputs have no row in plan_dependencies before the edit.
plan_edit_outputs <- function(db) {
  query(db,"SELECT DISTINCT d.planned_id FROM plan_destinations d
    JOIN plan_items i ON i.id=d.item_id WHERE i.status='pending'")$planned_id
}

# Unknown days do not impose an order. Compare times only when both are known.
before_plan_start <- function(day,time,start_day,start_time) {
  !is.na(day) & !is.na(start_day) & (day<start_day |
    (day==start_day & !is.na(time) & !is.na(start_time) & time<start_time))
}

plan_dependency_issues <- function(before,after,original_outputs=character()) {
  if (!nrow(after)) return(after)
  # Keep every producer for cancellation checks. Only the first dated start
  # constrains each follow-up. SQLite sorts a date-only start before timed ones.
  early <- function(x) which(!duplicated(x$id) & before_plan_start(x$day,x$time,x$start_day,x$start_time))
  signatures <- function(x) paste(x$id,x$producer,x$day,x$time,x$start_day,x$start_time)
  newly_early <- setdiff(signatures(after)[early(after)],signatures(before)[early(before)])
  defined <- c(original_outputs,before$planned_id[!is.na(before$producer)])
  lost <- setdiff(defined,after$planned_id[!is.na(after$producer)])
  # A copy may point to a canceled output even if no pending item used it before.
  links <- function(x) paste(x$id,x$planned_id)
  after$new_orphan <- after$canceled_only==1L & !links(after) %in% links(before)
  problem <- which(after$new_orphan | after$planned_id %in% lost | signatures(after) %in% newly_early)
  after[problem,,drop=FALSE]
}

check_plan_dependencies <- function(before,after,original_outputs=character()) {
  issues <- plan_dependency_issues(before,after,original_outputs)
  if (nrow(issues)) invalid_plan_dependency(issues[1,])
}

invalid_plan_dependency <- function(x) {
  name <- if (nzchar(x$label)) x$label else "this destination"
  item <- paste(plan_kinds[[x$kind]],"for",name,if (is.na(x$day)) "(Date open)" else paste("on",x$day))
  if (x$new_orphan) invalid("Destination",paste(item,"has no active start. Restore or copy its start too, or choose another group."))
  if (is.na(x$producer)) invalid("Destination",paste("Remove or reassign",item,"first."))
  invalid("Date",paste(item,"cannot precede its planned start on",paste0(x$start_day,if (!is.na(x$start_time)) paste0(" ",x$start_time),".")))
}

plan_write <- function(db,a,zone=Sys.getenv("CULTR_TZ","America/New_York"))
  write_transaction(db,{
    if (identical(a$op,"batch")) plan_batch(db,a) else {
      before <- plan_dependencies(db)
      outputs <- if (identical(a$mode,"edit")) plan_edit_outputs(db)
      result <- plan_mutate(db,a,zone)
      check_plan_dependencies(before,plan_dependencies(db),outputs)
      result
    }
  })

plan_log <- function(db,id) {
  entries <- records(query(db,"SELECT action,recorded_at,reason,before_json,after_json,source_id
    FROM plan_history WHERE item_id=? ORDER BY seq DESC",plan_id_value(id)))
  lapply(entries,function(e) list(action=e$action,at=e$recorded_at,reason=e$reason,
    before=if (!is.null(e$before_json)) decode(e$before_json),after=decode(e$after_json),
    source_id=e$source_id))
}
