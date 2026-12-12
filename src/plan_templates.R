# Templates have an independent change counter. Saving or archiving one does
# not touch the source items, their schedule history or the inventory.
plan_template_version <- function(db)
  query(db,"SELECT coalesce(max(version),0) AS v FROM plan_templates")$v[[1]]

plan_templates <- function(db) {
  active <- records(query(db,"SELECT id,name,snapshot_json FROM plan_templates
    WHERE archived_at IS NULL ORDER BY name COLLATE NOCASE"))
  lapply(active,function(t) c(t[c("id","name")],decode(t$snapshot_json)))
}

plan_role_key <- function(n) {
  key <- ""
  while (n>0L) {
    key <- paste0(LETTERS[(n-1L)%%26L+1L],key)
    n <- (n-1L)%/%26L
  }
  key
}

# A linked passage still carries the proposed destinations, while its later
# items may now point to actual groups. Only accept a one-to-one assignment
# evidenced by the schedule audit AND the children of that specific event.
plan_template_aliases <- function(db,ids) {
  links <- query(db,"SELECT DISTINCT d.planned_id,r.child_id
    FROM plan_items i JOIN plan_destinations d ON d.item_id=i.id
    JOIN group_relations r ON r.event_id=i.event_id AND r.relation='passage'
    JOIN plan_history h ON h.action='Assigned group'
      AND json_extract(h.before_json,'$.planned_id')=d.planned_id
      AND json_extract(h.after_json,'$.group_id')=r.child_id
    WHERE i.id IN (SELECT value FROM json_each(?))",json(as.list(ids)))
  ambiguous <- function(x) duplicated(x) | duplicated(x,fromLast=TRUE)
  keep <- !ambiguous(links$planned_id) & !ambiguous(links$child_id)
  stats::setNames(links$planned_id[keep],links$child_id[keep])
}

# Called inside plan_write's transaction. The selection is authoritative,
# including when a user chose items from several plans with the same name.
plan_template_save <- function(db,a) {
  name <- plan_text(a$name,"Template name")
  if (is.null(name)) invalid("Template name","Enter a template name.")
  if (!is_object(a$versions) || !length(a$versions))
    invalid("Template","Select at least one item for the template.")
  if (tolower(name) %in% tolower(query(db,"SELECT name FROM plan_templates WHERE archived_at IS NULL")$name))
    invalid("Template name","A template with that name already exists. Choose another name.")
  ids <- vapply(names(a$versions),plan_id_value,"",USE.NAMES=FALSE)
  items <- plan_records(query(db,paste(plan_select,
    "WHERE i.id IN (SELECT value FROM json_each(?)) ORDER BY i.day IS NULL,i.day,i.time,i.rowid"),
    json(as.list(ids))))
  if (length(items)!=length(ids)) invalid("Template","Some items are unavailable. Select them again.")
  for (i in items) plan_validate_revision(i,a$versions[[i$id]])

  days <- unlist(lapply(items,`[[`,"day"))
  first <- if (length(days)) as.Date(min(days))
  aliases <- plan_template_aliases(db,ids)
  roles <- list()
  role <- function(i,destination=FALSE) {
    if (!is.null(i$planned_id)) token <- paste0("planned:",i$planned_id)
    else if (is.null(i$group_id)) return(NULL)
    else if (i$group_id %in% names(aliases)) token <- paste0("planned:",aliases[[i$group_id]])
    else token <- paste0("actual:",i$group_id)
    if (is.null(roles[[token]]))
      roles[[token]] <<- list(key=plan_role_key(length(roles)+1L),destination=FALSE)
    if (destination) roles[[token]]$destination <<- TRUE
    roles[[token]]$key
  }
  rows <- lapply(items,function(i) {
    source <- role(i)
    list(kind=i$kind,title=if (i$kind=="task") i$title,notes=i$notes,time=i$time,amounts=i$amounts,
      offset=if (!is.null(i$day)) as.integer(as.Date(i$day)-first),
      role=source,destinations=lapply(i$destinations,role,destination=TRUE))
  })
  id <- new_id(db)
  execute(db,"INSERT INTO plan_templates(id,name,snapshot_json,created_at,version) VALUES (?,?,?,?,?)",
    id,name,json(list(roles=unname(roles),rows=rows)),utc_now(),plan_template_version(db)+1L)
  list(id=id)
}

plan_template_archive <- function(db,a) {
  id <- plan_id_value(a$id)
  n <- execute(db,"UPDATE plan_templates SET archived_at=?,version=? WHERE id=? AND archived_at IS NULL",
               utc_now(),plan_template_version(db)+1L,id)
  if (n!=1L) invalid("Template","Template no longer available. Reopen Templates.")
  list(id=id)
}
