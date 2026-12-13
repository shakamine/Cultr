# Plans are a separate ledger. Only an explicit record link can complete an operation.
plan_kinds <- list(task="Task", observe="Observation", feed="Medium change",
  passage="Passage", seed_more="Additional seeding", split_group="Split / Identify",
  treat="Treat", freeze="Freeze", thaw="Thaw", harvest_cells="Harvest cells",
  harvest_supernatant="Collect supernatant", end="End or dispose", register_group="Register group")

plan_fields <- c("kind","title","notes","day","time","group_id","planned_id","destinations","amounts")
plan_select <- "SELECT i.*, p.name AS plan_name, coalesce(g.label,f.label) AS group_label,
  g.status AS group_status,e.occurred_at AS performed_at,
  CASE WHEN i.kind='passage' THEN (
    SELECT json_group_array(json_object('planned_id',planned_id,'label',label))
    FROM (SELECT d.planned_id,pg.label FROM plan_destinations d
      JOIN planned_groups pg ON pg.id=d.planned_id WHERE d.item_id=i.id ORDER BY d.position)
  ) END AS destination_json
  FROM plan_items i JOIN plans p ON p.id=i.plan_id
  LEFT JOIN culture_groups g ON g.id=i.group_id LEFT JOIN planned_groups f ON f.id=i.planned_id
  LEFT JOIN events e ON e.id=i.event_id"

plan_records <- function(df) lapply(records(df),function(i) {
  if (!is.null(i$destination_json)) i$destinations <- decode(i$destination_json)
  i$destination_json <- NULL
  i["amounts"] <- list(if (!is.null(i$amounts_json)) decode(i$amounts_json))
  i$amounts_json <- NULL
  i
})

# A name ceases to be reserved when its last schedule reference is removed.
plan_placeholders <- "SELECT p.id,p.label FROM planned_groups p
  WHERE EXISTS (SELECT 1 FROM plan_items i WHERE i.planned_id=p.id)
    OR EXISTS (SELECT 1 FROM plan_destinations d WHERE d.planned_id=p.id)"

plan_version <- function(db) query(db,"SELECT coalesce(max(seq),0) AS n FROM plan_history")$n[[1]]

plan_text <- function(x,field,max=120L) {
  if (is.null(x)) return(NULL)
  if (!scalar_text(x)) invalid(field,"Expected text.")
  x <- trimws(x)
  if (!nzchar(x)) return(NULL)
  if (nchar(x)>max || grepl("[[:cntrl:]]",gsub("[\n\t]","",x)))
    invalid(field,paste("Use at most",max,"characters."))
  x
}
plan_id_value <- function(x) {
  if (!scalar_text(x) || !grepl(id_field$pattern,x)) invalid("schedule","Choose a valid item or group.")
  x
}
plan_item <- function(db,id) {
  result <- plan_records(query(db,paste(plan_select,"WHERE i.id=?"),plan_id_value(id)))
  if (!length(result)) invalid("schedule","Item no longer available. Reopen Plans.")
  result[[1]]
}
plan_validate_revision <- function(item,revision) {
  if (!is.numeric(revision) || length(revision)!=1L || !isTRUE(item$revision==revision))
    invalid("schedule","Item changed. Reopen it to review the latest version.")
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
plan_set_destinations <- function(db,id,destinations) {
  execute(db,"DELETE FROM plan_destinations WHERE item_id=?",id)
  for (j in seq_along(destinations)) {
    execute(db,"INSERT INTO plan_destinations(item_id,position,planned_id) VALUES (?,?,?)",
            id,j,destinations[[j]]$planned_id)
  }
}

# Caller owns the transaction, including any related actual record.
plan_insert <- function(db,values,action="Created",reason=NULL,source_id=NULL) {
  id <- new_id(db)
  execute(db,"INSERT INTO plan_items
    (id,plan_id,kind,title,notes,day,time,group_id,planned_id,amounts_json) VALUES (?,?,?,?,?,?,?,?,?,?)",
    id,values$plan_id,values$kind,values$title,values$notes,values$day,values$time,
    values$group_id,values$planned_id,if (!is.null(values$amounts)) json(values$amounts))
  if (length(values$destinations)) plan_set_destinations(db,id,values$destinations)
  plan_audit(db,id,action,NULL,reason,source_id)
}
plan_change <- function(db,id,revision,changes,action,reason=NULL) {
  before <- plan_item(db,id)
  plan_validate_revision(before,revision)
  if ("destinations" %in% names(changes)) {
    if (length(before$destinations) || length(changes$destinations))
      plan_set_destinations(db,id,changes$destinations)
    changes$destinations <- NULL
  }
  columns <- names(changes)
  stopifnot(is_object(changes),all(columns %in% c(plan_fields,"needs_review","event_id","status","completed_at")))
  if ("amounts" %in% columns) {
    columns[columns=="amounts"] <- "amounts_json"
    if (!is.null(changes$amounts)) changes$amounts <- json(changes$amounts)
  }
  assignments <- c(if (length(columns)) paste0(columns,"=?"),"revision=revision+1")
  sql <- paste0("UPDATE plan_items SET ",paste(assignments,collapse=",")," WHERE id=? AND revision=?")
  n <- do.call(execute,c(list(db,sql),unname(changes),list(id,revision)))
  if (n!=1L) invalid("schedule","The item has changed. Reopen Plans.")
  plan_audit(db,id,action,before,reason)
}

plan_snapshot <- function(db,zone,at=Sys.time()) {
  today <- format(at,"%Y-%m-%d",tz=zone)
  clock <- format(at,"%H:%M",tz=zone)
  list(today=today,now=clock,zone=zone,kinds=plan_kinds,version=plan_version(db),
    templates=plan_templates(db),can_postpone=TRUE,
    items=lapply(plan_records(query(db,paste(plan_select,"ORDER BY i.day IS NULL,i.day,i.time,i.rowid"))),function(i) {
      i$title <- i$title %||% plan_kinds[[i$kind]]
      i$needs_review <- i$needs_review==1L
      i$overdue <- i$status=="pending" && !is.null(i$day) &&
        (i$day<today || (i$day==today && !is.null(i$time) && i$time<clock))
      i
    }),
    vessels=records(query(db,"SELECT id,name,unit FROM vessels WHERE unit!='well' ORDER BY name COLLATE NOCASE")),
    groups=records(query(db,"SELECT g.id,g.label,g.status,g.vessel_id,v.unit
      FROM culture_groups g JOIN vessels v ON v.id=g.vessel_id ORDER BY g.status,g.label COLLATE NOCASE")),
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
  row <- query(db,"SELECT status FROM culture_groups WHERE id=?",plan_id_value(id))
  if (!nrow(row) || (row$status!="active" && !identical(previous,id)))
    invalid("Group","Select an active group or leave the item unassigned.")
  id
}
plan_placeholder <- function(db,row,created) {
  label <- plan_text(row$planned_label,"Planned group")
  planned <- plan_text(row$planned_id,"Planned group")
  if (!is.null(planned) && !is.null(label)) invalid("Group","Select a planned group or enter a new label.")
  if (!is.null(planned) && !nrow(query(db,"SELECT id FROM planned_groups WHERE id=?",plan_id_value(planned))))
    invalid("Group","Unknown planned group.")
  if (!is.null(label)) {
    # Reuse an explicit draft reference. Distinct keys cannot reserve the same name.
    key <- paste0("ref:",plan_text(row$planned_key,"Planned group") %||% label)
    if (!exists(key,created,inherits=FALSE)) {
      if (tolower(label) %in% created$reserved)
        invalid("Group","This group label is in use. Choose the existing group or enter another name.")
      created$reserved <- c(created$reserved,tolower(label))
      created[[key]] <- list(id=new_id(db),label=label)
      execute(db,"INSERT INTO planned_groups VALUES (?,?)",created[[key]]$id,label)
    }
    if (created[[key]]$label!=label) invalid("Group","Check the planned group names.")
    planned <- created[[key]]$id
  }
  planned
}

plan_row <- function(db,row,zone,created,previous=NULL) {
  if (!is_object(row) || !scalar_text(row$kind) || !row$kind %in% names(plan_kinds))
    invalid("Item","Choose an operation or a task.")
  title <- if (row$kind=="task") plan_text(row$title,"Task")
  if (row$kind=="task" && is.null(title)) invalid("Task","Enter a task description.")
  group <- plan_text(row$group_id,"Group")
  planned <- plan_placeholder(db,row,created)
  if (!is.null(group) && !is.null(planned)) invalid("Group","Use one target per item.")
  if (!is.null(group)) plan_group(db,group,previous$group_id)
  dest <- row$destinations %||% list()
  if (!is.list(dest) || !is.null(names(dest)) || length(dest)>50L ||
      (length(dest) && row$kind!="passage")) invalid("Destination","Only a passage can specify up to 50 destinations.")
  destinations <- lapply(dest,function(d) {
    if (!is_object(d) || !is.null(d$group_id)) invalid("Destination","Select a planned group.")
    id <- plan_placeholder(db,d,created)
    if (is.null(id)) invalid("Destination","Choose a planned destination or remove it.")
    list(planned_id=id)
  })
  if (anyDuplicated(c(planned,vapply(destinations,`[[`,"","planned_id"))))
    invalid("Destination","Choose distinct source and destination groups.")
  c(list(kind=row$kind,title=title,notes=plan_text(row$notes,"Notes",2000),
         group_id=group,planned_id=planned,destinations=destinations,
         amounts=plan_amounts(db,row$kind,row$amounts,length(destinations))),plan_schedule(row$day,row$time,zone))
}

new_plan <- function(db,name) {
  id <- new_id(db)
  execute(db,"INSERT INTO plans VALUES (?,?,?)",id,name,utc_now())
  id
}

plan_save <- function(db,a,zone,reason) {
  rows <- a$rows
  if (!is.list(rows) || !length(rows) || !all(vapply(rows,is_object,TRUE)) ||
      !scalar_text(a$mode) || !a$mode %in% c("new","edit","duplicate"))
    invalid("Schedule","Choose at least one item.")
  name <- plan_text(a$name,"Plan name")
  edit <- a$mode=="edit"
  copying <- a$mode=="duplicate"
  action <- if (copying) "Duplicated" else "Created"
  if (!is.null(a$template_id)) {
    template <- query(db,"SELECT name FROM plan_templates WHERE id=? AND archived_at IS NULL",
                      plan_id_value(a$template_id))
    if (!nrow(template)) invalid("Template","Template was archived. Reopen Templates.")
    if (a$mode!="new" || any(vapply(rows,function(r)!is.null(r$plan_id),TRUE)))
      invalid("Template","Create a new schedule for this template.")
    action <- paste("Created from template",template$name)
  }
  previous <- lapply(rows,function(row) {
    if (!copying && (!edit || is.null(row$id))) return(NULL)
    old <- plan_item(db,row$id)
    plan_validate_revision(old,row$revision)
    if (edit && old$status!="pending") invalid("Schedule","Only pending items can be edited.")
    old
  })
  old_ids <- unlist(lapply(previous,function(i)i$id))
  if (anyDuplicated(old_ids)) invalid("Schedule","An item was selected twice.")
  sources <- unique(unlist(lapply(previous,function(i)i$plan_id)))
  if (edit && !length(sources)) invalid("Schedule","Reopen the item to edit it.")
  rename <- edit && length(sources)==1L && "name" %in% names(a) &&
    !identical(name,Filter(Negate(is.null),previous)[[1]]$plan_name)
  created <- new.env(parent=emptyenv())
  created$reserved <- tolower(trimws(c(query(db,"SELECT label FROM culture_groups")$label,
                                      query(db,plan_placeholders)$label)))
  copies <- list()
  fresh <- NULL
  ids <- character()
  for (k in seq_along(rows)) {
    row <- rows[[k]]
    old <- previous[[k]]
    fields <- plan_row(db,row,zone,created,if (edit) old)
    if (edit && !is.null(old)) {
      if (!identical(old$group_id,fields$group_id) || !identical(old$planned_id,fields$planned_id))
        fields$needs_review <- 0L
      id <- plan_change(db,old$id,old$revision,fields,"Edited",reason)
    } else {
      target <- NULL
      if (copying && !isTRUE(a$combine)) {
        source <- old$plan_id
        if (is.null(copies[[source]]))
          copies[[source]] <- new_plan(db,if (length(sources)==1L && "name" %in% names(a)) name else old$plan_name)
        target <- copies[[source]]
      } else if (!copying && (!is.null(row$plan_id) || edit)) {
        target <- row$plan_id %||% if (length(sources)==1L) sources[[1]]
        if (!nrow(query(db,"SELECT id FROM plans WHERE id=?",plan_id_value(target))) ||
            (edit && !target %in% sources)) invalid("Plan","Choose an existing plan.")
      } else {
        if (is.null(fresh)) fresh <- new_plan(db,name)
        target <- fresh
      }
      fields$plan_id <- target
      id <- plan_insert(db,fields,action,reason,old$id)
    }
    ids <- c(ids,id)
  }
  if (rename) {
    # A rename affects even the siblings outside the current selection.
    siblings <- plan_records(query(db,paste(plan_select,"WHERE i.plan_id=?"),sources[[1]]))
    execute(db,"UPDATE plans SET name=? WHERE id=?",name,sources[[1]])
    for (before in siblings) {
      execute(db,"UPDATE plan_items SET revision=revision+1 WHERE id=?",before$id)
      plan_audit(db,before$id,"Renamed plan",before,reason)
    }
  }
  list(ids=as.list(ids))
}

# Recheck the complete set shown in Preview, including additions in another tab.
plan_assign_pending <- function(db,planned_id,group_id,versions,reason=NULL) {
  target <- plan_group(db,group_id)
  items <- records(query(db,"SELECT id,revision FROM plan_items WHERE planned_id=? AND status='pending'",
                         plan_id_value(planned_id)))
  ids <- vapply(items,`[[`,"","id")
  if (!length(ids) || !is_object(versions) || !setequal(ids,names(versions)))
    invalid("schedule","The planned group's items changed. Preview again.")
  for (item in items) plan_validate_revision(item,versions[[item$id]])
  for (item in items) plan_change(db,item$id,item$revision,
    list(group_id=target,planned_id=NULL,needs_review=0L),"Assigned group",reason)
  length(items)
}

plan_mutate <- function(db,a,zone) {
  if (!is_object(a) || !scalar_text(a$op)) invalid("schedule","Invalid request.")
  reason <- plan_text(a$reason,"Reason",2000)
  if (a$op=="save") return(plan_save(db,a,zone,reason))
  if (a$op=="shift") return(plan_shift_apply(db,a,zone,reason))
  if (a$op=="template_save") return(plan_template_save(db,a))
  if (a$op=="template_archive") return(plan_template_archive(db,a))
  i <- plan_item(db,a$id)
  plan_validate_revision(i,a$revision)
  change <- function(fields,action) {
    plan_change(db,i$id,i$revision,fields,action,reason)
    list(id=i$id,revision=i$revision+1L)
  }
  if (a$op=="restore" && i$status=="canceled")
    return(change(list(status="pending"),"Restored"))
  if (a$op=="task" && i$kind=="task" && i$status=="completed" && identical(a$checked,FALSE))
    return(change(list(status="pending",completed_at=NULL),"Reopened task"))
  if (i$status!="pending") invalid("schedule","This item is no longer pending.")
  if (a$op=="task" && i$kind=="task" && isTRUE(a$checked))
    return(change(list(status="completed",completed_at=utc_now(),needs_review=0L),"Completed task"))
  if (a$op=="cancel") return(change(list(status="canceled"),"Canceled"))
  if (a$op=="keep" && i$needs_review==1L)
    return(change(list(needs_review=0L),"Kept original group"))
  if (a$op=="move") {
    when <- plan_schedule(a$day,i$time,zone)
    if (is.null(when$day)) invalid("schedule","Choose a destination date.")
    return(change(when,"Moved"))
  }
  if (a$op=="undo") {
    last <- query(db,"SELECT before_json FROM plan_history WHERE item_id=? AND revision=? AND action='Moved'",
                  i$id,i$revision)
    if (!nrow(last)) invalid("schedule","This move can no longer be undone.")
    return(change(decode(last$before_json)[c("day","time")],"Undid move"))
  }
  if (a$op=="link") {
    plan_link_saved(db,i$id,i$revision,a$event_id)
    return(list(id=i$id))
  }
  if (a$op=="assign") {
    if (!is.null(i$planned_id))
      return(list(count=plan_assign_pending(db,i$planned_id,a$group_id,a$versions,reason)))
    plan_change(db,i$id,i$revision,list(group_id=plan_group(db,a$group_id),needs_review=0L),
                "Assigned group",reason)
    return(list(count=1L))
  }
  invalid("schedule","This change is unavailable for the selected item.")
}

plan_write <- function(db,a,zone=Sys.getenv("CULTR_TZ","America/New_York"))
  write_transaction(db,plan_mutate(db,a,zone))

plan_log <- function(db,id) {
  entries <- records(query(db,"SELECT action,recorded_at,reason,before_json,after_json,source_id
    FROM plan_history WHERE item_id=? ORDER BY seq DESC",plan_id_value(id)))
  lapply(entries,function(e) list(action=e$action,at=e$recorded_at,reason=e$reason,
    before=if (!is.null(e$before_json)) decode(e$before_json),after=decode(e$after_json),
    source_id=e$source_id))
}
