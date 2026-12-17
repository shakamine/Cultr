display_zone <- function() {
  zone <- Sys.getenv("CULTR_TZ", "America/New_York")
  if (!zone %in% OlsonNames()) stop("CULTR_TZ must be an IANA time zone.")
  zone
}

# Performed times use UTC minutes. Audit times retain second precision.
utc_minute <- function(x) sub(":[0-9]{2}Z$", ":00Z", x)
day_only <- function(x) !is.null(x) && nchar(x)==10L

# Use English weekdays on every server, including those with a non-English locale.
date_with_weekday <- function(day) {
  names <- c("Sun","Mon","Tue","Wed","Thu","Fri","Sat")
  paste(day,names[as.POSIXlt(as.Date(day))$wday+1L])
}

performed_date <- function(x,field) {
  if (day_only(x)) calendar_date(x,field) else utc_instant(x,field)
}

local_time <- function(x, zone, compact = FALSE, disambiguate = FALSE) {
  if (is.null(x)) return("Unknown")
  # Keep calendar dates and missing values unchanged when converting instants.
  timed <- !is.na(x) & nchar(x)>10L
  shown <- x
  if (any(timed)) {
    instants <- as.POSIXct(x[timed],format="%Y-%m-%dT%H:%M:%SZ",tz="UTC")
    labels <- format(instants,"%Y-%m-%d %H:%M",tz=zone)
    # Only a repeated local minute needs a suffix to distinguish the two instants.
    if (disambiguate) {
      for (i in which(format(instants-86400,"%z",tz=zone)!=format(instants+86400,"%z",tz=zone))) {
        minutes <- local_day_instants(substr(labels[i],1,10),zone)
        if (sum(format(minutes,"%H:%M",tz=zone)==substr(labels[i],12,16))>1L)
          labels[i] <- paste(labels[i],format(instants[i],"%Z",tz=zone))
      }
    }
    shown[timed] <- labels
  }
  if (!compact || !length(shown)) return(shown)
  labels <- paste0(month.abb[as.integer(substr(shown,6,7))]," ",substr(shown,9,10),
                   ifelse(timed,paste0(", ",substr(shown,12,16)),""))
  labels[is.na(shown)] <- NA_character_
  labels
}

local_day <- function(x,zone=display_zone()) substr(local_time(x,zone),1,10)

local_day_instants <- function(day,zone,step=60L) {
  noon <- as.POSIXct(paste(day,"12:00"),format="%Y-%m-%d %H:%M",tz=zone)
  if (is.na(noon)) return(noon[FALSE])
  instants <- noon + seq(-86400,86400,by=step)
  instants[format(instants,"%Y-%m-%d",tz=zone)==as.character(day)]
}

# Compare a calendar day to a precise limit by their overlap. Derive both
# boundaries from the lab zone, including its 23- and 25-hour days.
day_bounds <- function(day,zone=Sys.getenv("CULTR_TZ","America/New_York")) {
  instants <- local_day_instants(day,zone)
  if (!length(instants)) invalid("occurred_at","This date does not exist in the configured time zone.")
  utc_now(c(instants[1],instants[length(instants)]+59))
}
earliest_at <- function(x) if (day_only(x)) day_bounds(x)[1] else x
latest_at <- function(x) if (day_only(x)) day_bounds(x)[2] else x

time_action <- function(kind,label=NULL) {
  name <- switch(kind,culture_start="Culture start",feed="Feed",note="Note",end_treatment="End treatment",
                 freeze_passage="Freeze & Passage",rename="Rename",regroup="Regroup",plan_kinds[[kind]])
  if (is.null(label)) name else sprintf('%s for "%s"',name,label)
}

time_order_error <- function(field,kind,label,at,other,direction,stock=FALSE) {
  zone <- display_zone()
  cause <- if (stock) switch(other$kind,
    freeze="the Freeze for this stock",
    passage="the Freeze & Passage for this stock",
    thaw=sprintf('the %s Thaw from this stock for "%s"',if (direction=="before") "previous" else "next",other$label)
  ) else time_action(other$kind,if (other$label!=label) other$label)
  message <- sprintf("%s cannot be %s %s (%s).",time_action(kind,label),direction,cause,
                     local_time(other$occurred_at,zone,disambiguate=TRUE))
  # A date-only transfer can follow a timed record on the same day. Give the
  # user the actual limit without attributing a clock time to the transfer.
  if (direction=="before" && day_only(other$occurred_at) && !day_only(at) &&
      local_day(at,zone)==other$occurred_at)
    message <- paste0(message," Because of earlier work that day, choose ",
                      local_time(other$sort_at,zone,disambiguate=TRUE)," or later.")
  invalid(field,message)
}

# Draws consume the stock in entry order. When moving an existing draw, the
# neighbors on both sides constrain it. External Thaws have no stock ledger.
check_stock_time <- function(db,stock_id,label,at,position=Inf) {
  if (is.null(stock_id)) return()
  events <- query(db,"SELECT e.rowid AS position,e.kind,e.occurred_at,e.sort_at,g.label
    FROM ordered_events e JOIN culture_groups g ON g.id=e.group_id
    WHERE e.id IN (SELECT freeze_event_id FROM frozen_stocks WHERE id=?
                   UNION ALL SELECT event_id FROM thaw_draws WHERE stock_id=?)
    ORDER BY e.rowid",stock_id,stock_id)
  previous <- tail(events[events$position<position,],1)
  later <- head(events[events$position>position,],1)
  if (nrow(previous) && latest_at(at)<previous$sort_at)
    time_order_error("occurred_at","thaw",label,at,previous,"before",stock=TRUE)
  if (nrow(later) && earliest_at(at)>latest_at(later$occurred_at))
    time_order_error("occurred_at","thaw",label,at,later,"after",stock=TRUE)
}

# Prefer a named event (especially Thaw or Passage) when it also marks the
# culture start. Registration itself may have been logged much later.
check_not_before <- function(group,kind,at,prior,field) {
  last <- latest_at(at)
  bound <- if (nrow(prior)) prior[match(max(prior$sort_at),prior$sort_at),]
  start <- group$started_at %||% group$started_on
  if (!is.null(start)) {
    first <- earliest_at(start)
    if (is.null(bound) || first>bound$sort_at)
      bound <- list(kind="culture_start",label=group$label,occurred_at=start,sort_at=first)
  }
  if (!is.null(bound) && last<bound$sort_at)
    time_order_error(field,kind,group$label,at,bound,"before")
}

check_not_after <- function(group,kind,at,later,field) {
  if (!nrow(later)) return()
  ends <- vapply(later$occurred_at,latest_at,"")
  limit <- min(ends)
  if (earliest_at(at)>limit)
    time_order_error(field,kind,group$label,at,later[match(limit,ends),],"after")
}

insert_episode <- function(db,id,line,at,passage,source) {
  date <- day_only(at)
  execute(db,"INSERT INTO episodes VALUES (?,?,?,?,?,?,?)",id,line,
          if (!date) at,if (date) at,if (date) "date" else "second",passage,source)
}

# For mixed-precision records put a day-only event after its predecessors
# on that day. This UTC key is private to sorting, boundaries and chart layout.
# No guessed time is returned as a performed value.
day_order_key <- function(db,id,bounds) {
  prior <- query(db,"WITH target AS (
      SELECT id,group_id,kind,rowid AS position FROM events WHERE id=?
    ), participants AS (
      SELECT group_id FROM target WHERE kind!='thaw'
      UNION SELECT r.parent_id FROM group_relations r JOIN target t ON t.id=r.event_id
        WHERE t.kind='passage'
    ), related AS (
      SELECT event_id FROM group_relations WHERE child_id IN participants
      UNION SELECT r.event_id FROM group_relations r JOIN events e ON e.id=r.event_id
        WHERE r.parent_id IN participants AND e.kind IN ('split_group','passage')
      UNION SELECT f.freeze_event_id FROM frozen_stocks f JOIN thaw_draws t ON f.id=t.stock_id WHERE t.event_id=?
      UNION SELECT a.event_id FROM thaw_draws a JOIN thaw_draws b ON b.stock_id=a.stock_id WHERE b.event_id=?
    ), times(at) AS (
      SELECT e.sort_at FROM ordered_events e,target t WHERE e.rowid<t.position
        AND ((e.group_id IN participants AND e.kind NOT IN ('correct','register_group')
              -- Notes constrain membership changes, not routine readings.
              AND (e.kind!='note' OR t.kind IN ('split_group','passage','freeze','harvest_cells','end')))
             OR e.id IN related)
      UNION ALL SELECT started_at FROM group_episodes WHERE group_id IN participants
    )
    SELECT max(at) AS prior FROM times WHERE at BETWEEN ? AND ?",
    id,id,id,bounds[1],bounds[2])$prior
  utc_minute(max(bounds[1],prior,na.rm=TRUE))
}

save_day_order <- function(db,id,day) {
  key <- day_order_key(db,id,day_bounds(day))
  execute(db,"INSERT OR REPLACE INTO event_day_order(event_id,sort_at) VALUES (?,?)",
          id,key)
}

# A correction can move a later day-only transfer along the same day. An
# exact record in a successor group or a later draw still limits that move.
check_later_times <- function(db,id,key,field,edited) {
  conflict <- query(db,paste0("WITH target AS (
      SELECT e.rowid AS position,e.group_id,e.kind,e.occurred_at,g.label
      FROM events e JOIN culture_groups g ON g.id=e.group_id WHERE e.id=?
    ), affected AS (
      SELECT group_id FROM target
      UNION SELECT parent_id FROM group_relations,target WHERE event_id=? AND kind='passage'
      UNION SELECT child_id FROM group_relations WHERE event_id=?
    ), linked AS (
      SELECT event_id FROM group_relations WHERE parent_id IN affected AND relation!='thaw'
      UNION SELECT t.event_id FROM thaw_draws t JOIN frozen_stocks f ON f.id=t.stock_id WHERE f.freeze_event_id=?
      UNION SELECT a.event_id FROM thaw_draws a JOIN thaw_draws b ON a.stock_id=b.stock_id WHERE b.event_id=?
    )
    SELECT ",record_action_sql," AS kind,e.occurred_at,g.label,t.kind AS transfer,t.occurred_at AS day,t.label AS source
    FROM events e JOIN culture_groups g ON g.id=e.group_id CROSS JOIN target t
    WHERE e.rowid>t.position AND length(e.occurred_at)>10
      AND e.kind NOT IN ('correct','register_group') AND e.occurred_at<?
      AND (e.group_id IN affected OR e.id IN linked) ORDER BY e.occurred_at,e.rowid LIMIT 1"),
    id,id,id,id,id,key)
  if (nrow(conflict)) {
    change <- if (is.null(edited)) "This change" else paste("Changing",time_action(edited))
    invalid(field,sprintf("%s would put %s (%s) after %s (%s).",change,
      time_action(conflict$transfer,conflict$source),conflict$day,
      time_action(conflict$kind,conflict$label),local_time(conflict$occurred_at,display_zone(),disambiguate=TRUE)))
  }
}

revise_event_time <- function(db,changes) {
  id <- changes$target_event_id
  value <- changes$replacement
  position <- query(db,"UPDATE events SET occurred_at=? WHERE id=? RETURNING rowid AS position",value,id)$position
  if (day_only(value)) save_day_order(db,id,value) else if (day_only(changes$previous))
    execute(db,"DELETE FROM event_day_order WHERE event_id=?",id)
  refresh_day_order(db,position,c(changes$previous,value),"replacement_at",changes$target_kind)
}

# Rebuild only records after the edited or withdrawn record. Return the kinds
# that moved, since an untimed Feed can move when another record changes.
refresh_day_order <- function(db,position,times,field,edited=NULL) {
  zone <- display_zone()
  moved <- character()
  dates <- unique(local_day(times,zone))
  for (day in dates) {
    later <- records(query(db,"SELECT e.id,e.kind,d.sort_at,
      (e.kind='split_group' AND NOT EXISTS (SELECT 1 FROM group_relations r WHERE r.event_id=e.id)) AS rename_only
      FROM event_day_order d
      JOIN events e ON e.id=d.event_id WHERE e.occurred_at=?
      AND e.rowid>? ORDER BY e.rowid",day,position))
    if (!length(later)) next
    bounds <- day_bounds(day,zone)
    for (e in later) {
      key <- day_order_key(db,e$id,bounds)
      # A routine correction can cross a date-only Rename. Keep the Rename
      # before the next timed name change, using entry order for a tie.
      if (e$rename_only && key>e$sort_at) {
        next_change <- query(db,"SELECT min(n.sort_at) AS at FROM events r
          JOIN ordered_events n ON n.group_id=r.group_id AND n.rowid>r.rowid
          WHERE r.id=? AND n.kind IN ('split_group','passage') AND length(n.occurred_at)>10",e$id)
        key <- min(key,next_change$at,na.rm=TRUE)
      }
      if (key==e$sort_at) next
      if (key>e$sort_at && !e$rename_only && e$kind %in% c("split_group","passage",
                                       "freeze","thaw","harvest_cells","end"))
        check_later_times(db,e$id,key,field,edited)
      execute(db,"UPDATE event_day_order SET sort_at=? WHERE event_id=?",key,e$id)
      moved <- union(moved,e$kind)
    }
  }
  # Moving an earlier entry can also move a date-only Treat. A precise end
  # on the same day still has to follow that start in the corrected History.
  if ("treat" %in% c(edited,moved)) {
    conflict <- query(db,"SELECT g.label,e.occurred_at FROM events e
      JOIN culture_groups g ON g.id=e.group_id JOIN event_details d ON d.event_id=e.id
      JOIN json_each(d.detail_json,'$.operation.treatment_ids') ids
      JOIN event_day_order start ON start.event_id=ids.value
      WHERE e.kind='treat' AND length(e.occurred_at)>10 AND e.occurred_at<start.sort_at LIMIT 1")
    if (nrow(conflict))
      invalid(field,sprintf('This change would put Treat for "%s" after End treatment (%s). Check the times.',
        conflict$label,local_time(conflict$occurred_at,zone,disambiguate=TRUE)))
  }
  moved
}
