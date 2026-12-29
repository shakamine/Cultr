# Shiny owns the options for the latest request. Model output and saved chat
# text cannot directly select a record or invoke a handler.
ai_check_draft <- function(a) {
  d <- a$draft
  if (is.null(d)) return()
  editing <- a$operation=="edit"
  kind <- if (editing) a$record_kind else a$operation
  if (is.null(kind) || !kind %in% c("observe","feed","note",if (!editing) "passage"))
    invalid("ai","Open this form without a draft and enter the details manually.")
  fields <- c("performed_day","performed_clock","note",switch(kind,
    observe=observation_keys,feed=c("medium","washed",if (!editing) observation_keys),
    passage=c("harvested","count_mode","concentration","volume_ml","viability_pct","outputs")))
  if (!length(d) || !all(names(d) %in% fields)) invalid("ai","Check the fields for this operation.")
  if (!is.null(d$performed_day)) calendar_date(d$performed_day,"Performed date")
  if (length(d$outputs)) {
    labels <- vapply(d$outputs,function(x) x$label %||% "","")
    if (anyDuplicated(label_keys(labels)) || (length(labels)>1L && any(!nzchar(labels))))
      invalid("ai","Name each destination separately.")
    for (out in d$outputs) {
      if (!length(out) || (!is.null(out$dose) && is.null(out$mode)))
        invalid("ai","Specify the destination and seeding method with each amount.")
    }
  }
}

ai_record_groups <- function(db,a) {
  if (is.null(a$group_label) && is.null(a$group_id))
    invalid("ai","Select a group or include its label in your request.")
  editing <- a$operation=="edit"
  groups <- records(query(db,paste("SELECT g.id,g.label,g.quantity,g.culture_mode,v.name AS vessel,v.unit AS quantity_unit,",
    if (editing) archive_original_sql else "NULL","AS original FROM culture_groups g JOIN vessels v ON v.id=g.vessel_id",
    "WHERE (? IS NULL OR g.id=?)",if (!editing) "AND g.status='active'","ORDER BY g.label"),a$group_id,a$group_id))
  if (!is.null(a$group_label)) {
    key <- label_keys(a$group_label)
    groups <- Filter(function(g) key %in% label_keys(c(g$label,g$original)),groups)
  }
  if (!length(groups)) invalid("ai",if (editing) "No matching group. Check the label."
    else "No matching active group. Check the label or select the group again.")
  groups
}

ai_stock_choices <- function(db,a,zone) {
  external <- list(list(kind="thaw",key="new",label="External vials"))
  if (identical(a$source,"external")) {
    if (!is.null(a$stock_label)) invalid("ai","Choose a listed stock or external vials.")
    return(external)
  }
  stocks <- records(query(db,paste(stock_select,"WHERE s.remaining_vials>0 ORDER BY e.sort_at DESC,s.id")))
  labels <- stock_names(db,zone)
  if (!is.null(a$stock_label)) stocks <- Filter(function(s)
    label_keys(a$stock_label) %in% label_keys(c(s$label,labels[[s$id]])),stocks)
  pools <- stock_pool_sources(db,stocks)
  matches <- function(g) (is.null(a$group_id) || g$id==a$group_id) &&
    (is.null(a$group_label) || label_keys(g$label)==label_keys(a$group_label))
  options <- Filter(Negate(is.null),lapply(stocks,function(s) {
    sources <- pools[[s$freeze_event_id]] %||% list(list(id=s$source_group_id,label=s$source_label))
    if (!any(vapply(sources,matches,TRUE))) return(NULL)
    origin <- paste(ai_values(sources,"label"),collapse=" + ")
    list(kind="thaw",stock=s$id,revision=s$revision,key=s$id,
         label=paste(labels[[s$id]],origin,vial_count(s$remaining_vials),sep=" · "))
  }))
  if (identical(a$source %||% "choose","choose") &&
      is.null(a$stock_label) && is.null(a$group_label) && is.null(a$group_id))
    return(c(external,options))
  if (!length(options)) invalid("ai","No matching stock has vials available. Check Frozen stock.")
  options
}

ai_edit_choices <- function(db,a,zone,groups) {
  # A child's History can show a parent's record. Keep both the view and the
  # owner so the same edit restrictions apply as in History.
  options <- list()
  version <- change_version(db)
  for (g in groups) {
    events <- history_source_labels(db,history_events(db,list(group_id=g$id,order="desc"),inline=TRUE,ids=a$event_id))
    for (e in events) {
      if (!history_editable(e)) next
      kinds <- c(e$kind,if (!is.null(e$details$operation$freeze)) "freeze")
      if (!is.null(a$record_kind) && !a$record_kind %in% kinds) next
      if (!is.null(a$day) && !identical(local_day(e$occurred_at,zone),a$day)) next
      summary <- ai_help_text(history_headline(e,g,zone))
      label <- paste(c(e$owner_label,history_operation(e),
        local_time(e$occurred_at,zone,disambiguate=TRUE),substr(summary,1,100)),collapse=" · ")
      options[[e$id]] <- list(kind="edit",group=g$id,owner=e$group_id,event=e$id,
        destination_id=history_destination(e,g$id)$id,key=e$id,label=label,revision=version)
      if (isTRUE(a$latest)) break
    }
  }
  if (!length(options)) invalid("ai","No matching editable record. Check the date and group in History.")
  unname(options)
}

ai_record_choices <- function(db,a,zone) {
  kind <- a$operation
  if (kind!="edit" && any(c("event_id","record_kind","latest") %in% names(a)))
    invalid("ai","Specify Edit to change an existing record.")
  if (kind!="thaw" && any(c("stock_label","source") %in% names(a)))
    invalid("ai","Only Thaw accepts a vial source.")
  if (kind %in% plan_starts && (!length(reference_cell_lines(db,1)) || !length(reference_vessels(db,1))))
    invalid("ai","Register a cell line and vessel in Reference data first.")
  if (kind=="register_group") return(list(list(kind=kind,key="new",label="Register group")))
  if (kind=="thaw") return(ai_stock_choices(db,a,zone))
  groups <- ai_record_groups(db,a)
  if (kind=="edit") return(ai_edit_choices(db,a,zone,groups))
  lapply(groups,function(g) {
    if (kind %in% ai_quick_kinds && length(a$draft)) {
      suspension <- g$culture_mode=="suspension"
      wrong <- if (suspension) "confluence_pct" else names(suspension_reading)
      if (any(names(a$draft) %in% wrong))
        invalid("ai",if (suspension) "Use live cells/mL for this group." else "Use confluence for this group.")
    }
    if (kind=="end_treatment" && !length(list_cultures(db,list(group_id=g$id))$cultures[[1]]$ongoing_treatments))
      invalid("ai","This group has no active treatments.")
    list(kind=kind,group=g$id,key=g$id,quantity=g$quantity,label=g$label)
  })
}

ai_quick_kinds <- c("observe","feed")

ai_record_plans <- function(db,choice,day) {
  kind <- choice$kind
  if (!kind %in% names(plan_kinds) || (kind=="split_group" && choice$quantity<2)) return(list())
  kinds <- if (kind %in% ai_quick_kinds) ai_quick_kinds else kind
  items <- if (kind %in% plan_starts) pending_for_groups(db,character(),kind) else
    pending_for_groups(db,choice$group)
  items <- Filter(function(i) i$kind %in% kinds && !i$needs_review,items)
  if (!length(items)) return(list())
  labels <- plan_link_labels(items)
  distance <- abs(as.integer(as.Date(vapply(items,function(i) i$day %||% NA_character_,""))-as.Date(day)))
  unname(lapply(order(distance),function(n) {
    i <- items[[n]]
    list(id=i$id,revision=i$revision,kind=i$kind,label=labels[[i$id]],
         near=isTRUE(distance[n]<=1L),due=isTRUE(distance[n]==0L))
  }))
}

ai_record_proposal <- function(db,a,zone) {
  ai_check_draft(a)
  choices <- ai_record_choices(db,a,zone)
  day <- a$day %||% a$draft$performed_day %||% format(Sys.time(),"%Y-%m-%d",tz=zone)
  # Exact active labels are unique. Edit has no plans and all Thaw sources
  # share the same unassigned items, so send one list per request.
  plans <- ai_record_plans(db,choices[[1]],day)
  editing <- a$operation=="edit"
  direct <- !editing && is.null(a$follow_up) && a$intent=="open" && length(choices)==1L
  list(token=new_id(db),title=a$follow_up %||% (if (editing) "Review the record to edit" else unname(title_for[[a$operation]])),
       choices=choices,plans=plans,fill=length(a$draft)>0L,question=!is.null(a$follow_up),
       auto=direct && !length(plans),update=direct && length(a$draft)>0L)
}

ai_record_links <- function(db,plans,ids,group) {
  if (!length(ids)) return(list())
  if (!is.list(ids) || length(ids)>2L || !all(vapply(ids,ai_context_id,TRUE)))
    invalid("ai","Choose a matching scheduled item.")
  items <- lapply(ids,function(id) {
    match <- Filter(function(i) identical(i$id,id),plans)
    if (length(match)!=1L) invalid("ai","Choose a matching scheduled item.")
    i <- plan_item(db,id)
    plan_validate_revision(i,match[[1]]$revision)
    plan_record_group(db,i,group)
    i
  })
  kinds <- ai_values(items,"kind")
  if (anyDuplicated(kinds)) invalid("ai","Choose only one item per operation.")
  stats::setNames(items,kinds)
}

ai_edit_values <- function(d,target) {
  fields <- names(d)
  dates <- fields %in% c("performed_day","performed_clock")
  if (!all(ifelse(dates,"occurred_at",fields) %in% target$fields))
    invalid("ai","This record has different fields. Check the selected entry and ask again.")
  names(d) <- ifelse(dates | fields=="note",fields,
                     ifelse(fields=="confluence_pct","replacement_pct",paste0("edit_",fields)))
  d
}

ai_draft_target <- function(f,choice) {
  if (choice$kind=="edit") return(identical(f$event_id,choice$event) && !is.null(f$target))
  if (choice$kind %in% ai_quick_kinds) return(f$kind=="quick" && choice$group %in% names(f$groups))
  identical(f$kind,choice$kind) && is.null(f$target) && identical(f$group$id,choice$group)
}

# The model names destinations, never tab numbers. Map against the current
# labels (including typing that has not reached Shiny's debounced inputs).
ai_passage_rows <- function(outputs,group,vessels,ids,tabs) {
  actual <- vapply(tabs,function(x) x$label %||% "","",USE.NAMES=FALSE)
  labels <- vapply(outputs,function(x) x$label %||% "","")
  keys <- label_keys(actual)
  if (length(ids)!=length(actual) || anyDuplicated(keys[nzchar(keys)]) ||
      (length(ids)>1L && any(!nzchar(labels))) ||
      (sum(!nzchar(keys))>1L && any(!label_keys(labels) %in% keys)))
    invalid("ai","Name the destinations in the form first, then ask again.")
  mapped <- plan_destination_tabs(ids,actual,labels)
  # Validate the whole proposal before creating even one new tab.
  lapply(seq_along(outputs),function(i) {
    out <- outputs[[i]]
    tab <- if (!is.na(mapped[i])) tabs[[match(mapped[i],ids)]]
    suspension <- tab$suspension %||% identical(group$culture_mode,"suspension")
    if (identical(out$mode,if (suspension) "live_cells_cm2" else "live_cells_ml"))
      invalid("ai","Check the destination culture type and seeding units first.")
    if (!is.null(out$vessel)) {
      hits <- Filter(function(v) label_keys(v$name)==label_keys(out$vessel),vessels)
      if (length(hits)!=1L) invalid("ai","Use the exact vessel name or select it in the form.")
      out$vessel_id <- hits[[1]]$id
      if (!is.null(tab$locked_vessel) && !identical(tab$locked_vessel,out$vessel_id))
        invalid("ai","Select the vessel manually and check the volume for this destination.")
      out$vessel <- NULL
    }
    if (!is.null(out$dose)) {
      out[[seeding_input(out$mode)]] <- out$dose
      out$dose <- NULL
    }
    if (nzchar(tab$label %||% "")) out$label <- NULL
    list(id=mapped[i],fields=out)
  })
}

ai_passage_values <- function(d,rows,add) {
  d$outputs <- NULL
  for (row in rows) {
    id <- row$id
    if (is.na(id)) id <- add(select=FALSE)
    if (length(row$fields)) d[paste0("dest_",id,"_",names(row$fields))] <- row$fields
  }
  d
}

mount_ai_records <- function(input,session,db,zone,open_record,quick_form,open_edit,
                             form=NULL,pending=NULL,dest_ids=NULL,add_destination=NULL) {
  latest <- NULL
  # Keep the review requirement on the server even for the ordinary Save button.
  # Reset only clears the corresponding quick-entry tab.
  observeEvent(input$ask_applied,{
    update <- input$ask_applied
    f <- req(form())
    req(identical(f$token,update$token),is.null(pending()))
    if (f$kind=="quick") req(update$group %in% names(f$groups))
    else req(identical(f$group$id,update$group))
    f$assisted <- if (f$kind=="quick" && isTRUE(update$reset)) setdiff(f$assisted,update$group) else
      union(f$assisted,update$group)
    form(f)
  },priority=20)
  session$userData$prepare_form <- function(a) {
    # The asynchronous reply needs the same session's stock labels as the click.
    result <- withReactiveDomain(session,isolate(ai_record_proposal(db,a,zone)))
    latest <<- list(request=a,result=result)
    result
  }
  observeEvent(input$ask_record,{
    require_current_session(session)
    pick <- input$ask_record
    fail <- function(message) session$sendCustomMessage("ask-record-error",message)
    tryCatch({
      if (is.null(latest) || !identical(pick$token,latest$result$token) ||
          !scalar_text(pick$key)) invalid("ai","Ask again to refresh these choices.")
      matches <- Filter(function(x) x$key==pick$key,latest$result$choices)
      if (length(matches)!=1L) invalid("ai","Choose one of the available records.")
      choice <- matches[[1]]
      fresh <- ai_record_proposal(db,latest$request,zone)
      if (!identical(fresh$plans,latest$result$plans) || !any(vapply(fresh$choices,identical,TRUE,choice))) {
        latest$result <<- fresh
        return(session$sendCustomMessage("ask-record-refresh",fresh))
      }
      group <- NULL
      if (choice$kind!="edit" && !is.null(choice$group)) {
        rows <- list_cultures(db,list(group_id=choice$group))$cultures
        if (!length(rows)) invalid("ai","This group is no longer active.")
        group <- rows[[1]]
      }
      links <- ai_record_links(db,fresh$plans,pick$links,group)
      values <- latest$request$draft
      reuse <- !is.null(pick$reuse)
      if (reuse) {
        f <- form()
        if (!fresh$fill || is.null(f) || !identical(f$token,pick$reuse) ||
            !is.null(pending()) || !ai_draft_target(f,choice) ||
            (choice$kind=="edit" && !identical(f$version,choice$revision)))
          invalid("ai","The form changed. Check the target and ask again.")
      }
      # Resolve fields and references before replacing the operator's draft.
      passage <- destinations <- NULL
      if (choice$kind=="edit") {
        if (reuse) target <- f$target
        else {
          owner <- group_snapshot(db,choice$owner)
          target <- edit_target(db,choice$event,owner)
        }
        if (fresh$fill) values <- ai_edit_values(values,target)
      } else if (choice$kind=="passage" && length(values$outputs)) {
        if (reuse) {
          ids <- dest_ids()
          tabs <- pick$tabs
          valid_tab <- function(x) is.list(x) && scalar_text(x$label) && (isTRUE(x$suspension) || isFALSE(x$suspension))
          if (!identical(names(tabs),as.character(ids)) || !all(vapply(tabs,valid_tab,TRUE)))
            invalid("ai","The destinations changed. Check them and ask again.")
          vessels <- f$vessels
        } else {
          # A linked plan is available through Copy values. Only an existing
          # form has destination labels that the operator may want to keep.
          tabs <- list(list())
          ids <- 1L
          vessels <- reference_vessels(db)
          passage <- list(vessels=vessels,destinations=tabs)
        }
        destinations <- ai_passage_rows(values$outputs,group,vessels,ids,tabs)
      }
      if (!reuse) {
        if (choice$kind=="edit") open_edit(owner,target,choice$group,choice$destination_id)
        else if (choice$kind %in% plan_starts) {
          stock <- if (!is.null(choice$stock))
            records(query(db,paste(stock_select,"WHERE s.id=? AND s.remaining_vials>0"),choice$stock))[[1]]
          open_record(choice$kind,item=links[[choice$kind]],stock=stock)
        } else if (choice$kind %in% ai_quick_kinds) {
          # An unchecked item in chat must stay unchecked when the form opens.
          attr(links,"explicit") <- length(fresh$plans)>0L
          quick_form(group,choice$kind,list(group),links=links,focus_reading=FALSE)
        } else open_record(choice$kind,group,links[[choice$kind]],passage=passage)
      }
      if (fresh$fill) {
        f <- form()
        if (is.null(f) || !ai_draft_target(f,choice)) invalid("ai","Open the intended record and try again.")
        if (choice$kind=="feed") values <- c(list(quick_feed=TRUE),values)
        if (length(destinations)) values <- ai_passage_values(values,destinations,add_destination)
        # Dynamic tabs are appended at the end of the current Shiny flush.
        message <- list(token=f$token,group=choice$owner %||% choice$group,values=values,kind=choice$kind)
        session$onFlushed(function() session$sendCustomMessage("ask-fill",message),once=TRUE)
      }
      latest <<- NULL
    },cultr_error=function(e) fail(e$message))
  })
}
