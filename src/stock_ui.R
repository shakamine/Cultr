# Shared by Frozen stock and the source picker in Plans. Keep presentation
# fields out of stock_select, which also supplies the public read tools.
stock_rows <- function(db,labels,zone) {
  rows <- records(query(db,paste0("WITH stock AS (",stock_select,")
    SELECT s.*,l.clone,e.effective_note AS note,o.sort_at
    FROM stock s JOIN cell_lines l ON l.id=s.cell_line_id
    JOIN effective_events e ON e.id=s.freeze_event_id
    JOIN ordered_events o ON o.id=s.freeze_event_id
    ORDER BY o.sort_at DESC,s.label,s.id")))
  if (!length(rows)) return(rows)
  sources <- stock_sources(db,rows)
  lapply(rows,function(s) {
    s$display <- labels[[s$id]]
    s$day <- local_day(s$frozen_at,zone)
    s$sources <- sources[[s$freeze_event_id]]
    origins <- vapply(s$sources,`[[`,"","label")
    s$keys <- label_keys(c(s$display,s$cell_line,s$clone,origins,s$storage_location))
    s
  })
}

# Only the all-clones filter shares a key across spellings. Keep each ID and display name.
stock_line_scope <- function(s) paste0("line:",label_keys(s$cell_line))

stock_results <- function(rows,search=NULL,scope="",sort="newest",exhausted=FALSE) {
  terms <- strsplit(label_keys(search %||% ""),"[\\h\\v]+",perl=TRUE)[[1L]]
  # In "Box B", the B in Box must not match every other box.
  matches_term <- function(term,s) {
    if (length(terms)>1L && grepl("^[a-z0-9]$",term))
      return(any(grepl(paste0("\\b",term,"\\b"),s$keys)))
    # "Batch 02" should not match every lot frozen in 2026.
    term==tolower(short_passage(s)) || any(grepl(term,s$keys,fixed=TRUE)) ||
      ((nchar(term)>=4L || grepl("-",term,fixed=TRUE)) && grepl(term,s$day,fixed=TRUE))
  }
  matches <- Filter(function(s) {
    if (!blank(scope) && !scope %in% c(stock_line_scope(s),paste0("id:",s$cell_line_id))) return(FALSE)
    all(vapply(terms,matches_term,TRUE,s=s))
  },rows)
  available <- Filter(function(s) s$remaining_vials>0L,matches)
  empty <- length(matches)-length(available)
  if (!isTRUE(exhausted)) matches <- available
  # In newest-first input order the first available row defines group order.
  ids <- function(items) vapply(items,`[[`,"","cell_line_id")
  groups <- unique(c(ids(available),ids(matches)))
  counts <- vapply(matches,`[[`,0,"remaining_vials")
  key <- switch(sort %||% "newest",
    oldest=vapply(matches,`[[`,"","sort_at"),
    passage=vapply(matches,function(s) s$passage %||% Inf,0),
    most=-counts, seq_along(matches))
  index <- order(match(ids(matches),groups),counts==0,key,method="radix")
  by_group <- split(counts,ids(matches))
  list(rows=matches[index],empty=empty,vials=sum(counts),
       totals=lapply(by_group,function(x) list(lots=length(x),vials=sum(x))))
}

stock_page <- function(result,offset) {
  size <- length(result$rows)
  start <- min(offset,20L*(max(0L,size-1L)%/%20L))
  list(rows=result$rows[start+seq_len(min(20L,size-start))],offset=start,more=size>start+20L)
}

stock_group_name <- function(s) paste(c(s$cell_line,s$clone),collapse=" / ")

stock_totals <- function(lots,vials) {
  amount <- function(n,unit) paste(n,paste0(unit,if (n!=1) "s" else ""))
  tags$span(class="stock-totals",amount(lots,"lot"),tags$strong(amount(vials,"vial")))
}

stock_balance <- function(s) {
  n <- s$initial_vials
  left <- s$remaining_vials
  vial <- function(i) tags$svg(viewBox="0 0 14 25",class=if (i>left) "used",
    tags$rect(x=1,y=1,width=12,height=5,rx=1,fill="currentColor"),
    tags$path(d="M2 7v12a5 5 0 0 0 10 0V7",stroke="currentColor",fill="none",`stroke-width`=1.5),
    if (i<=left) tags$path(d="M4 12h6v7a3 3 0 0 1-6 0Z",fill="currentColor"))
  tags$span(class="stock-balance",
    tags$span(class="stock-rack",`aria-hidden`="true",
      if (n>6) tagList(vial(1),"×") else lapply(seq_len(n),vial)),
    tags$span(`aria-label`=paste(left,"of",n,"vials left"),tags$strong(left),paste0(" / ",n)))
}

stock_details <- function(s) {
  field <- function(k,v) if (!blank(v)) div(tags$dt(k),tags$dd(v))
  tagList(tags$strong(s$display),
    tags$dl(field("Confluence",if (!is.null(s$confluence_pct)) paste0(s$confluence_pct,"%")),
      field("Freezing medium",s$freezing_medium),
      field("Volume per vial",if (!is.null(s$volume_per_vial_ml)) paste(s$volume_per_vial_ml,"mL")),
      field("Notes",s$note)))
}

stock_label_button <- function(label) {
  # Preserve the identifying suffix when only the middle fits poorly.
  cut <- if (nchar(label)>14L) nchar(label)-min(8L,nchar(label)%/%3L) else nchar(label)
  tags$button(type="button",class="stock-label",`aria-expanded`="false",`aria-label`=label,.noWS="inside",
    tags$span(substr(label,1L,cut),.noWS="outside"),if (cut<nchar(label)) tags$span(substring(label,cut+1L)))
}

stock_lot <- function(s,picker) {
  contents <- if (!is.null(s$cells_per_vial)) tagList(cell_count(s$cells_per_vial)," cells")
    else if (!is.null(s$wells_per_vial)) paste(s$wells_per_vial,"wells eq.")
  link <- function(i) {
    source <- s$sources[[i]]
    tagList(if (i>1L) " + ",tags$button(type="button",class="group-link",
      id=if (picker) paste("lot-source",s$id,i,sep="-"),`data-source-id`=source$id,source$label))
  }
  tagList(tags$tr(class=paste("stock-row stock-lot",if (!s$remaining_vials) "depleted"),
    tags$td(class="stock-name",stock_label_button(s$display)),
    tags$td(class="stock-pass",short_passage(s)),
    tags$td(class="stock-day",tags$time(datetime=s$day,date_with_weekday(s$day))),
    tags$td(class="stock-per",contents %||% "—",if (!is.null(contents)) tags$span(class="stock-unit"," / vial")),
    tags$td(class="stock-place",if (!is.null(s$storage_location)) tagList(culture_icon("location"),s$storage_location) else "—"),
    tags$td(class="stock-source",
      lapply(seq_along(s$sources),link),
      if (identical(s$culture_mode,"suspension")) tags$small("Suspension")),
    tags$td(class="stock-count",stock_balance(s)),
    tags$td(class="stock-do",if (s$remaining_vials>0L)
      tags$button(type="button",class="btn btn-default",`data-thaw-id`=s$id,if (picker) "Select" else "Thaw")
      else "Exhausted")),
    tags$tr(class="stock-detail",hidden=NA,tags$td(colspan=8,stock_details(s))))
}

stock_table <- function(result,slice,picker=FALSE) {
  ids <- vapply(slice$rows,`[[`,"","cell_line_id")
  groups <- split(slice$rows,factor(ids,levels=unique(ids)))
  tags$table(class="stock-list",`aria-label`="Frozen stock",
    tags$thead(tags$tr(class="stock-row",lapply(c("Stock label","Passage","Frozen","Per vial",
      "Location","Source","Vials left",""),function(title) tags$th(scope="col",title)))),
    lapply(groups,function(rows) {
      first <- rows[[1L]]
      totals <- result$totals[[first$cell_line_id]]
      tags$tbody(tags$tr(tags$th(scope="rowgroup",colspan=8,
        tags$button(type="button",class="stock-heading",`aria-expanded`="true",
          tags$span(stock_group_name(first)),stock_totals(totals$lots,totals$vials)))),
        lapply(rows,stock_lot,picker=picker))
    }))
}

stock_choices <- function(rows) {
  ids <- vapply(rows,`[[`,"","cell_line_id")
  lines <- rows[!duplicated(ids)]
  groups <- split(lines,vapply(lines,stock_line_scope,""))
  options <- lapply(groups,function(group) {
    labels <- vapply(group,stock_group_name,"")
    values <- paste0("id:",vapply(group,`[[`,"","cell_line_id"))
    if (length(group)>1L) {
      first <- group[[1]]
      missing <- vapply(group,function(s) is.null(s$clone),TRUE)
      labels[missing] <- paste(labels[missing],"/ No clone")
      return(c(stats::setNames(stock_line_scope(first),paste(first$cell_line,"· All clones")),
               stats::setNames(values,labels)[order(labels)]))
    }
    stats::setNames(values,labels)
  })
  c("All cell lines"="",unlist(unname(options)))
}

stock_controls <- function(prefix,choices=c("All cell lines"=""),picker=FALSE) {
  key <- function(s) paste0(prefix,"_",s)
  div(class="stock-tools",
    div(class="culture-search",search_control(key("search"),"Find frozen stock","Find frozen stock")),
    tags$button(type="button",class="btn btn-default stock-filters",`aria-controls`=key("options"),
      `aria-expanded`="false",culture_icon("filter"),"Filters"),
    div(id=key("options"),class="stock-options",hidden=NA,
      selectInput(key("scope"),"Cell line / Clone",choices,selectize=FALSE),
      selectInput(key("order"),"Sort lots by",c("Newest first"="newest","Oldest first"="oldest",
        "Lowest passage"="passage","Most vials"="most"),selectize=FALSE),
      if (!picker) checkboxInput(key("exhausted"),"Show exhausted",FALSE)),
    div(class="stock-chips"))
}

stock_browser <- function(input,catalogue,prefix,offset) {
  filters <- reactive(list(
    search=input[[paste0(prefix,"_search")]],scope=input[[paste0(prefix,"_scope")]],
    sort=input[[paste0(prefix,"_order")]],exhausted=isTRUE(input[[paste0(prefix,"_exhausted")]])))
  observeEvent(filters(),offset(0L),ignoreInit=TRUE,priority=20)
  result <- reactive(do.call(stock_results,c(list(rows=catalogue()),filters())))
  slice <- reactive(stock_page(result(),offset()))
  list(result=result,slice=slice,table=function(picker=FALSE) {
    page <- slice()
    if (length(page$rows)) return(stock_table(result(),page,picker))
    empty <- result()$empty
    if (empty && !picker) return(div(class="empty actions","No matching vials left.",
      tags$button(type="button",class="btn btn-default stock-show-used",
        paste("Show",empty,if (empty==1L) "exhausted lot" else "exhausted lots"))))
    filtered <- !blank(filters()$search) || !blank(filters()$scope)
    div(class="empty actions",if (filtered) "No frozen stock matches these filters." else "No frozen stock available.",
      if (filtered) tags$button(type="button",class="btn btn-default stock-reset","Clear filters"))
  })
}

thaw_stock_summary <- function(s,lines) {
  line <- edit_reference(lines,s$cell_line_id)
  div(class="wide-field thaw-stock",
    div(tags$strong(stock_display(s$label,s$id,s$frozen_at)),
        div(paste(c(paste(c(line$name,line$clone),collapse=" / "),short_passage(s),s$storage_location),collapse=" · "))),
    div(class="stock-projection",`aria-live`="polite"),
    div(class="stock-shortage",role="alert",hidden=NA))
}

stock_source_history <- function(h,zone,origin) {
  div(id="stock_history",role="region",`aria-labelledby`="stock_history_title",
      div(class="modal-header",tags$h4(class="modal-title",id="stock_history_title",
          paste("Source history",h$group$label,sep=" · "))),
      div(class="modal-body",history_days(h$events,h$group,zone,"stock",read_only=TRUE)),
      div(class="modal-footer",tags$button(type="button",class="btn btn-default",id="pick_back",
          `data-origin`=origin,"← Back to lots")))
}

stock_picker <- function(item,rows) {
  planned <- item$amounts$vials
  modalDialog(title=tagList("Choose vials",
    div(class="stock-plan",plan_link_label(item),
        if (!is.null(planned)) tags$strong(paste(vial_count(planned),"planned")))),
    div(class="stock-picker",`data-plan-key`=plan_link_key(item),
        tags$button(type="button",class="btn btn-default",`data-use-external`=NA,"Use external vials"),
        stock_controls("pick",stock_choices(rows),picker=TRUE),
        uiOutput("pick_table"),uiOutput("pick_pages")),
    size="l",fade=FALSE,footer=modalButton("Cancel"))
}
