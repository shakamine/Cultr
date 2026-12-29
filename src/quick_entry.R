# Cards and list rows share one form. Only the chosen operation contributes
# fields to the save, even if a hidden panel still contains an earlier value.
feed_fields <- function(db,r) {
  tagList(medium_input(media_by_line(db),label="Medium used (optional)",value=r$medium),
          checkboxInput("washed","Washed"))
}

# Keep the page order and plan revisions from the time the form opened.
quick_session <- function(db,groups,scheduled=list(),links=list()) {
  ids <- vapply(groups,`[[`,"","id")
  kinds <- c("observe","feed")
  # A held item is eligible only when opened explicitly from Plans.
  selected <- vapply(scheduled,`[[`,"","id")
  items <- Filter(function(i) i$kind %in% kinds && (!i$needs_review || i$id %in% selected),
                  pending_for_groups(db,ids,kinds))
  list(kind="quick",token=new_id(db),groups=stats::setNames(groups,ids),
       items=stats::setNames(items,vapply(items,`[[`,"","id")),
       selected=links,scheduled=stats::setNames(scheduled,vapply(scheduled,`[[`,"","group_id")))
}

quick_data <- function(f,zone) {
  groups <- lapply(f$groups,function(r) {
    previous <- if (!is.null(r$last_observed_at))
      paste0(relative_time(r$last_observed_at,zone),
             if (!is.null(r$last_observation_group_id) && r$last_observation_group_id!=r$id)
               paste0(" · From ",r$last_observation_group_label))
    list(id=r$id,label=r$label,medium=r$medium,line=r$cell_line_id,previous=previous,
         suspension=identical(r$culture_mode,"suspension"),volume=r$observation_volume_ml,
         lastPct=r$last_confluence_pct,lastLive=r$last_live_cells_ml,
         context=paste(c(r$cell_line,r$clone,short_passage(r),paste(r$quantity,"×",r$vessel)),collapse=" · "),
         lastFeed=paste("Last feed ·",last_feed_text(r,zone)),
         selected=lapply(Filter(function(i) identical(i$group_id,r$id),f$selected),function(i) i$id),
         scheduled=f$scheduled[[r$id]]$id)
  })
  captions <- plan_link_captions(f$items)
  items <- lapply(f$items,function(i)
    list(id=i$id,kind=i$kind,group=i$group_id,label=captions$labels[[i$id]],
         short=captions$suffixes[[i$id]],day=i$day,time=i$time,plan=i$plan_name))
  json(list(groups=unname(groups),items=unname(items),
            today=format(Sys.time(),"%Y-%m-%d",tz=zone)))
}

quick_tabs <- function(sections,groups) {
  div(class="quick-tabs",role="group",`aria-label`="Group drafts",
    lapply(sections,function(section) {
      label <- paste(vapply(section$roots,`[[`,"","display"),collapse=" + ")
      div(class="quick-lineage",role="group",`aria-label`=paste("Lineage",label),
          style=paste("grid-column:span",length(section$indices)),
          div(class="quick-lineage-bar",title=label,
              tags$b(culture_icon("lineage"),label)),
          lapply(section$indices,function(i) {
            name <- groups[[i]]$label
            tags$button(type="button",title=name,tags$b(name))
          }))
    }))
}

quick_modal <- function(db,f,r,zone,feed,focus_reading,origins=NULL) {
  button <- function(id,text,...) tags$button(id=id,type="button",class="btn btn-default",...,text)
  plan_controls <- function(kind,what) {
    div(class="quick-link",`data-kind`=kind,hidden=NA,
        tags$strong(class="quick-link-head"),
        tags$label(tags$input(type="checkbox"),tags$span()),
        div(class="quick-choices",role="group",`aria-label`=paste("Link",what)),
        tags$select(class="form-control",`aria-label`=paste("Link",what),hidden=NA))
  }
  other <- function(kind,what) div(class="quick-other",hidden=NA,
    tags$label(`for`=paste0("quick_",kind,"_link"),paste("Link",what,"(optional)")),
    tags$select(id=paste0("quick_",kind,"_link"),class="form-control"))
  navigation <- length(f$groups)>1L
  if (navigation) {
    ids <- names(f$groups)
    if (is.null(origins)) origins <- inventory_origins(db,ids)
    sections <- lineage_blocks(origins[ids])
    tabs <- quick_tabs(sections,f$groups)
    # Only reorder the displayed drafts. The selected group and links use IDs.
    f$groups <- f$groups[unlist(lapply(sections,`[[`,"indices"),use.names=FALSE)]
  }
  showModal(modalDialog(
    title=tagList(help_title("Observe / Feed","observe"),
      tags$button(id="quick_reset",type="button",class="group-link","Reset",disabled=NA)),
    div(class="record-form quick-entry",`data-form-token`=f$token,`data-quick`=quick_data(f,zone),`data-start`=r$id,
      `data-focus-reading`=if (focus_reading) NA,
      if (navigation) tabs,
      div(class="quick-nav",
        if (navigation) button("quick_prev","‹ Prev"),
        div(`aria-live`="polite",tags$strong(r$label),tags$small(),div(class="quick-context")),
        if (navigation) button("quick_next","Next ›")),
      performed_input(zone),
      record_plan_date("quick-scheduled"),
      div(class="quick-reading",
          confluence_slider("confluence_pct","Confluence",optional=TRUE,
            action=tags$button(type="button",class="group-link area-guide-toggle",
              `aria-expanded`="false",`aria-controls`="area_guide",
              tags$svg(width=14,height=14,viewBox="0 0 24 24",`aria-hidden`="true",
                tags$circle(cx=12,cy=12,r=10.1,fill="none",stroke="currentColor",`stroke-width`=1.9),
                tags$path(fill="currentColor",d="M1.9 12C8 4 15 20 22.1 11A10.1 10.1 0 0 1 1.9 12Z")),
              "Area guide")),
          suspension_inputs(),
          tags$small(class="field-hint quick-previous"),
          div(id="area_guide",class="area-guide",hidden=NA,role="group",`aria-label`="Illustrative coverage",
            lapply(c("Dispersed","Clustered"),function(label)
              tags$figure(div(tags$canvas(role="img")),tags$figcaption(label))))),
      div(class="quick-feed",
          checkboxInput("quick_feed",tagList(culture_icon("feed"),"Feed"),feed),
          tags$small(class="field-hint")),
      div(class="quick-feed-fields",field_grid(feed_fields(db,r))),
      plan_controls("observe","observation"),plan_controls("feed","feed"),
      tags$details(class="quick-details extra-fields",tags$summary("Notes & details"),
        field_grid(wide_field(textAreaInput("note","Notes",rows=2)),
          div(class="quick-note wide-field",hidden=NA,checkboxInput("keep_note","Keep as note")),
          operator_input(),
          other("observe","observation"),other("feed","feed")))),
    fade=FALSE,footer=tagList(
      if (navigation) tags$small(class="quick-summary",`aria-live`="polite"),
      div(class="quick-discard",hidden=NA,tags$strong("Discard unsaved entries?"),
          button("quick_keep","Keep editing"),modalButton("Discard")),
      div(class="quick-submit",
        button("quick_cancel","Cancel",`data-dismiss`="modal"),
        tags$button(type="button",id="save_record",class="btn btn-primary",disabled=NA,"Save")))))
}

# Explicitly link the event the user selected, including the observation
# paired with Feed. A scheduled observation is fixed only if recorded.
quick_links <- function(f,r,values,op) {
  scheduled <- f$scheduled[[r$id]]
  choose <- function(kind,key) {
    id <- values[[key]]
    if (kind=="observe" && identical(scheduled$kind,kind)) id <- scheduled$id
    if (blank(id)) return(NULL)
    item <- f$items[[id]]
    if (!identical(item$kind,kind) || (!is.null(item$group_id) && item$group_id!=r$id))
      invalid("schedule","Choose a matching scheduled item or clear the link.")
    item[c("id","revision")]
  }
  obs <- if (has_reading(op)) choose("observe","observe_link")
  if (op$kind=="feed") list(link=choose("feed","feed_link"),observation=obs)
  else list(link=obs)
}

# Never start a second transaction for a companion observation or a plan.
# A failure on any panel rolls back all drafts, events and plan completions.
save_quick_entries <- function(db,f,entries,zone,ctx,preview=FALSE) {
  if (!length(entries)) invalid("record","Enter a reading, select Feed or save a note.")
  ids <- vapply(entries,`[[`,"","id")
  if (anyDuplicated(ids) || !all(ids %in% names(f$groups)))
    invalid("record","Check the groups and reopen the form.")
  transaction <- if (preview) with_preview else write_transaction
  transaction(db,{
    clear_expired_drafts(db)
    lapply(entries,function(values) {
      r <- f$groups[[values$id]]
      tryCatch({
        kind <- if (isTRUE(values$quick_feed)) "feed" else "observe"
        if (isTRUE(values$keep_note)) {
          if (kind=="feed" || has_reading(values) || !is.null(values$viability_pct) ||
              (!is.null(values$volume_per_vessel_ml) && !isTRUE(values$volume_per_vessel_ml==r$observation_volume_ml)))
            invalid("note","Clear the reading and Feed before saving a standalone note.")
          if (blank(values$note)) invalid("note","Enter a note.")
          kind <- "note"
          values$operator_name <- values$performed_by
        }
        op <- form_operation(list(group=r,kind=kind),values,zone)
        checked <- validate_fields(list(operation=op),catalog$preview_operation$inputSchema)
        links <- if (kind!="note") quick_links(f,r,values,op)
        draft <- draft_operation(db,checked$operation)
        if (draft$expected_revision!=r$revision)
          invalid("group_id","This group changed. Reset it to save the others, or reopen the form.")
        if (preview) {
          labels <- lapply(Filter(Negate(is.null),links),function(link) {
            plan_validate_revision(plan_item(db,link$id),link$revision)
            plan_link_labels(f$items)[[link$id]]
          })
          tagList(tags$h4(paste(r$label,title_for[[kind]],sep=" · "),
                          if (!is.null(draft$observation)) " + Observation"),
            lapply(labels,function(text) p(paste("Link ·",text))),
            lapply(draft$warnings,function(w) p(class="record-warning",role="alert",w)),
            record_review_ui(list(kind=kind,group=r),draft,zone,NULL))
        } else commit_draft(db,draft$draft_id,new_id(db),c(ctx,list(plan_links=links)))
      },cultr_error=function(e) {
        e$group_id <- r$id
        e$message <- paste(r$label,"·",e$message)
        stop(e)
      })
    })
  })
}

ongoing_treatments_ui <- function(r,zone) {
  entries <- r$ongoing_treatments
  if (!length(entries)) return(NULL)
  div(class="ongoing-strip",
    lapply(entries,function(t) tags$span(culture_icon("treat",inline=TRUE),t$treatment,
      tags$span(class="treatment-age",treatment_age(t$occurred_at,zone)),
      tags$time(datetime=t$occurred_at,local_time(t$occurred_at,zone)))),
    culture_action("end_treatment","End treatment",class="group-link"))
}

# Compare the displayed minute, since two distinct starts can look identical.
treatment_display <- function(entries,zone,db=NULL) {
  if (!length(entries)) return(list())
  ids <- vapply(entries,`[[`,"","id")
  treatments <- vapply(entries,`[[`,"","treatment")
  started <- local_time(vapply(entries,`[[`,"","occurred_at"),zone,disambiguate=TRUE)
  keys <- paste(treatments,started,sep=" · ")
  repeated <- duplicated(keys) | duplicated(keys,fromLast=TRUE)
  if (any(repeated)) {
    suffix <- substr(ids[repeated],1,8)
    if (!is.null(db)) {
      origins <- treatment_starts(db,as.list(ids[repeated]))
      suffix <- paste(origins$label,suffix,sep=" · ")
    }
    started[repeated] <- paste(started[repeated],suffix,sep=" · ")
  }
  lapply(seq_along(ids),function(i) list(id=ids[i],name=treatments[i],started=started[i]))
}

end_treatment_inputs <- function(r,zone) {
  entries <- treatment_display(r$ongoing_treatments,zone)
  ids <- vapply(entries,`[[`,"","id")
  labels <- vapply(entries,function(t) paste(t$name,t$started,sep=" · "),"")
  tagList(wide_field(checkboxGroupInput("treatment_ids","Ongoing treatments",
          stats::setNames(ids,labels),selected=if (length(ids)==1L) ids)),
          performed_input(zone),record_notes())
}
