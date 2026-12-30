source("src/load.R")
source("src/ui.R")

test_culture_search <- function() {
  # A date-only reading never shows a made-up duration. A Feed uses the
  # lab's calendar day, including a midnight that differs from UTC.
  ago <- function(at,days_only=FALSE) relative_time(at,"America/New_York",days_only,
    as.POSIXct("2026-03-08 08:00:00",tz="UTC"))
  stopifnot(ago(NULL)=="—",ago("2026-03-08")=="Today",ago("2026-03-06")=="2 days ago",
            ago("2026-03-08T07:45:00Z")=="15 min ago",ago("2026-03-08T07:00:00Z")=="1 hour ago",
            ago("2026-03-08T06:00:00Z")=="2 hours ago",ago("2026-03-08T06:00:00Z",TRUE)=="Today",
            ago("2026-03-08T04:59:00Z",TRUE)=="Yesterday")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Search test")
  add <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)$entity_id
  }
  line <- add("register_cell_line",name="Example line")
  vessel <- add("register_vessel",name="Example dish",unit="dish")
  for (label in c("Group A","Group B"))
    add("register_group",label=label,cell_line_id=line,vessel_id=vessel,quantity=1L)
  server <- function(input,output,session) mount_workspace(input,output,session,db,"UTC")
  testServer(server,{
    session$setInputs(inventory="active",search="")
    table_has <- function(text) grepl(text,output$current_table$html,fixed=TRUE)
    stopifnot(table_has("Group A"),table_has("Group B"))
    # A pasted spreadsheet row must filter the list and keep selection reactive.
    for (separator in c("\t","\u2028","\u2029","\x01")) {
      session$setInputs(search=paste0("Group",separator,"B"))
      stopifnot(!session$isClosed(),table_has("Group B"),!table_has("Group A"),
                is.null(output$group_header),output$group_view=="inventory")
    }
    session$setInputs(search=paste0(strrep(" ",120),"Group A"))
    stopifnot(table_has("Group A"),!table_has("Group B"))
    session$setInputs(search="missing")
    stopifnot(table_has("No cultures match"))
    session$setInputs(search="\t\u3000")
    stopifnot(!session$isClosed(),table_has("Group A"),table_has("Group B"))
  })
  # Registration and Void leave the search untouched, even when the saved
  # group falls outside the operator's search.
  testServer(server,{
    updates <- list()
    session$sendInputMessage <- function(name,message) updates[[name]] <<- message$value
    session$setInputs(inventory="active",search="")
    for (i in 1:3) {
      if (i==2L) session$setInputs(search="Group A")
      if (i==3L) {
        session$setInputs(search="",group_by_lineage=TRUE)
        session$setInputs(inventory_origin=query(db,"SELECT id FROM culture_groups WHERE label='Group A'")$id)
      }
      name <- paste("Group Wrong",i)
      session$setInputs(new_group=i)
      session$setInputs(label=name,cell_line_id=line,vessel_id=vessel,quantity=1L,start_unknown=TRUE)
      session$setInputs(save_record=i)
      stopifnot(is.null(updates$search),grepl(name,output$group_header$html,fixed=TRUE),
                grepl("Group A",output$current_table$html,fixed=TRUE),
                grepl(name,output$current_table$html,fixed=TRUE)==(i==1L))
      id <- query(db,"SELECT id FROM culture_groups WHERE label=?",name)$id
      session$setInputs(pick_correction=list(id=group_creation_event(db,id)$id,source=FALSE))
      session$setInputs(pick_void=i)
      session$setInputs(confirm_void=i)
      stopifnot(!nrow(query(db,"SELECT id FROM culture_groups WHERE id=?",id)),
                is.null(updates$search),grepl("Group A",output$current_table$html,fixed=TRUE))
    }
  })
  # Copying planned quantities from Cultures must not change the launch context.
  for (from_plans in c(FALSE,TRUE)) testServer(server,{
    updates <- list()
    session$sendInputMessage <- function(name,message) updates[[name]] <<- message$value
    item <- plan_write(db,list(op="save",mode="new",rows=list(
      list(kind="register_group",amounts=list(quantity=2L)))))$ids[[1]]
    session$setInputs(inventory="active",search="Group A")
    if (from_plans) session$setInputs(plan_request=list(op="record",id=item,revision=1L))
    else session$setInputs(new_group=1)
    session$setInputs(planned_choice=paste0(item,":1"),use_planned=1)
    stopifnot(identical(as.integer(updates$quantity),2L))
    name <- if (from_plans) "From Plans" else "From Cultures"
    session$setInputs(label=name,cell_line_id=line,vessel_id=vessel,quantity=2L,start_unknown=TRUE)
    session$setInputs(save_record=1)
    session$setInputs(plan_link=item,commit=1)
    stopifnot(is.null(updates$search),plan_item(db,item)$status=="completed",
              grepl("Group A",output$current_table$html,fixed=TRUE),
              !grepl(name,output$current_table$html,fixed=TRUE))
    if (from_plans) stopifnot(is.null(output$group_header))
    else stopifnot(grepl(name,output$group_header$html,fixed=TRUE))
  })
  # Twenty earlier matches fill the first page. Follow the saved ID when
  # the browser acknowledges the inventory switch.
  for (label in sprintf("A%02d-target",1:20))
    add("register_group",label=label,cell_line_id=line,vessel_id=vessel,quantity=1L)
  testServer(server,{
    session$setInputs(inventory="ended",search="targ")
    session$setInputs(new_group=1)
    session$setInputs(label="target",cell_line_id=line,vessel_id=vessel,quantity=1L,start_unknown=TRUE)
    session$setInputs(save_record=1)
    id <- query(db,"SELECT id FROM culture_groups WHERE label='target'")$id
    stopifnot(length(id)==1L)
    session$setInputs(inventory="active")
    stopifnot(grepl(paste0('data-group-id="',id,'"'),output$group_header$html,fixed=TRUE),
              grepl(id,output$current_table$html,fixed=TRUE),
              !grepl("groups_next",output$culture_pages$html,fixed=TRUE))
    session$setInputs(groups_prev=1)
    stopifnot(grepl("A01-target",output$current_table$html,fixed=TRUE),
              grepl("groups_next",output$culture_pages$html,fixed=TRUE))
  })
  # A reading recorded while the inventory is open would sort onto page 1.
  # Show the change on page 2, keeping selection through edits and voids.
  for (gid in query(db,"SELECT id FROM culture_groups WHERE label LIKE 'A%-target'")$id)
    add("observe",group_id=gid,occurred_at="2026-04-02",confluence_pct=15)
  target <- query(db,"SELECT id FROM culture_groups WHERE label='target'")$id
  testServer(server,{
    updates <- character()
    session$sendInputMessage <- function(name,message) updates <<- c(updates,name)
    session$setInputs(inventory="active",search="targ",culture_sort="last_observation_asc")
    session$setInputs(groups_next=1)
    session$setInputs(pick_group=target)
    check_page <- function(reading) {
      stopifnot(grepl(paste0('data-group-id="',target,'"'),output$group_header$html,fixed=TRUE),
                !grepl("A01-target",output$current_table$html,fixed=TRUE),
                grepl(reading,output$current_table$html,fixed=TRUE),
                !any(c("search","inventory","culture_sort") %in% updates))
    }
    check_page("No observation")
    add("observe",group_id=target,occurred_at="2026-04-01",confluence_pct=30)
    session$elapse(901)
    check_page("30%")
    session$setInputs(action_note=1)
    session$setInputs(performed_mode="day",performed_day="2026-04-01",note="Follow-up",save_record=2)
    stopifnot(identical(query(db,"SELECT group_id FROM events WHERE kind='note'")$group_id,target))
    reading <- query(db,"SELECT id FROM events WHERE kind='observe' AND group_id=?",target)$id
    session$setInputs(pick_correction=list(id=reading,source=FALSE))
    session$setInputs(performed_day="2026-04-03",note="")
    session$setInputs(save_record=3)
    check_page("30%")
    session$setInputs(pick_correction=list(id=reading,source=FALSE))
    session$setInputs(pick_void=1)
    session$setInputs(confirm_void=1)
    check_page("No observation")
    add("feed",group_id=target,occurred_at="2026-04-01",confluence_pct=50)
    session$elapse(901)
    check_page("50%")
    combined <- query(db,"SELECT id FROM events WHERE kind='observe' AND group_id=?",target)$id
    session$setInputs(pick_correction=list(id=combined,source=FALSE))
    session$setInputs(pick_void=2)
    session$setInputs(confirm_void=2)
    check_page("No observation")
  })
  # A single edit can rename a group and bring it back to the active list.
  id <- add("register_group",label="Prior",cell_line_id=line,vessel_id=vessel,quantity=1L)
  birth <- group_creation_event(db,id)$id
  add("end",group_id=id,occurred_at="2026-06-01",quantity=1L)
  testServer(server,{
    updates <- list()
    session$sendInputMessage <- function(name,message) updates[[name]] <<- message$value
    session$setInputs(inventory="ended",search="Prior")
    session$setInputs(pick_group=id)
    session$setInputs(pick_correction=list(id=birth,source=FALSE))
    session$setInputs(edit_group_label="Reopened",edit_quantity=2L,edit_line=line,edit_vessel=vessel,
                      start_unknown=TRUE)
    session$setInputs(preview=1)
    session$setInputs(commit=1)
    stopifnot(identical(updates$inventory,"active"),is.null(updates$search))
    session$setInputs(inventory=updates$inventory)
    stopifnot(grepl(paste0('data-group-id="',id,'"'),output$group_header$html,fixed=TRUE),
              grepl("Reopened",output$group_header$html,fixed=TRUE))
  })
  # Record the newest freeze first, then a batch of older stocks. Sort before
  # paging and keep label order for ties, with or without a search.
  recent <- add("register_group",label="Recent",cell_line_id=line,vessel_id=vessel,quantity=1L)
  add("freeze",group_id=recent,quantity=1L,vials=1L,label="Lot 23",occurred_at="2026-06-02")
  source <- add("register_group",label="Stock source",cell_line_id=line,vessel_id=vessel,quantity=22L)
  for (i in 1:22)
    add("freeze",group_id=source,quantity=1L,vials=1L,label=sprintf("Lot %02d",i),
        storage_location=if (i==22L) "Last box" else "First box",occurred_at="2026-06-01")
  read_stocks <- function() stock_rows(db,stock_names(db,"UTC"),"UTC")
  stocks <- read_stocks()
  check <- function(term,offset=0L) vapply(stock_page(stock_results(stocks,term),offset)$rows,`[[`,"","label")
  result <- stock_results(stocks,"lot")
  stopifnot(identical(head(check(""),2L),c("Lot 23","Lot 01")),identical(check(""),check("lot")),
            length(check("lot"))==20L,identical(check(" lot 22 "),"Lot 22"),
            identical(check("Lot 02"),"Lot 02"),identical(check("2026-06-02"),"Lot 23"),
            identical(check("LAST BOX"),"Lot 22"),identical(check("stock source",20L),c("Lot 21","Lot 22")),
            identical(check("",20L),c("Lot 20","Lot 21","Lot 22")),identical(check("",20L),check("lot",20L)),
            result$totals[[line]]$lots==23L,result$totals[[line]]$vials==23L,stock_page(result,40L)$offset==20L,
            !length(stock_page(stock_results(stocks,"No such data"),20L)$rows))
  other <- add("register_group",label="Other",cell_line_id=line,vessel_id=vessel,quantity=2L)
  for (i in 1:2) add("freeze",group_id=other,quantity=1L,vials=1L,occurred_at="2026-06-01")
  labels <- stock_names(db,"UTC")
  unnamed <- labels[startsWith(labels,"Unlabeled")]
  stopifnot(length(unnamed)==2L,!anyDuplicated(unnamed))
  for (id in names(unnamed)) {
    match <- stock_results(read_stocks(),unnamed[[id]])$rows
    stopifnot(length(match)==1L,match[[1]]$id==id)
  }
  clone <- add("register_cell_line",name="Example Line",clone="Blue")
  owner <- add("register_group",label="Clone source",cell_line_id=clone,vessel_id=vessel,quantity=1L,passage=4L)
  add("freeze",group_id=owner,quantity=1L,vials=7L,label="Clone stock",note="Box lid",occurred_at="2026-06-04")
  stocks <- read_stocks()
  choices <- stock_choices(stocks)
  all_clones <- choices[endsWith(names(choices),"· All clones")]
  stopifnot(length(all_clones)==1L,stock_results(stocks,scope=all_clones)$vials==32L,
            choices[["Example line / No clone"]]==paste0("id:",line),
            choices[["Example Line / Blue"]]==paste0("id:",clone))
  subset <- stock_results(stocks,"P4 BLUE\t2026-06",scope=all_clones)
  stopifnot(length(subset$rows)==1L,subset$rows[[1]]$note=="Box lid",
            stock_results(stocks,scope=paste0("id:",clone))$vials==7L,
            stock_results(stocks,sort="oldest")$rows[[2]]$day=="2026-06-01",
            stock_results(stocks,sort="passage")$rows[[1]]$clone=="Blue")
  stocks[[1]]$remaining_vials <- 0L
  stopifnot(stock_results(stocks,"blue")$empty==1L,!length(stock_results(stocks,"blue")$rows),
            stock_results(stocks,exhausted=TRUE,sort="most")$rows[[1]]$cell_line_id==line)

  for (label in c("H10","H2-12","H2","H1","H2-3"))
    add("register_group",label=label,cell_line_id=line,vessel_id=vessel,quantity=1L)
  by_name <- function(search,offset=0L) {
    page <- list_cultures(db,list(search=search,sort="label_asc",limit=3L,offset=offset))
    stopifnot(is.null(page$order))
    vapply(page$cultures,`[[`,"","label")
  }
  stopifnot(identical(by_name("H2"),c("H2","H2-3","H2-12")),
            identical(by_name("H",2L),c("H2-3","H2-12","H10")),
            !length(by_name("Missing group")),identical(label_order(c("aa","B")),1:2))
  # Keep page positions on refresh, but fetch fresh observations for the page.
  filters <- list(search="H2",cell_line="Example line",sort="label_asc",limit=1L,offset=1L)
  before <- list_cultures(db,filters,prior_ids=character())
  add("observe",group_id=before$cultures[[1]]$id,occurred_at="2026-06-01",confluence_pct=35)
  added <- add("register_group",label="H2-1",cell_line_id=line,vessel_id=vessel,quantity=1L)
  after <- list_cultures(db,filters,prior_ids=before$order)
  stopifnot(identical(after$order,c(before$order,added)),after$cultures[[1]]$label=="H2-3",
            isTRUE(after$cultures[[1]]$last_confluence_pct==35),
            list_cultures(db,filters)$cultures[[1]]$label=="H2-1")
  cat("PASS: relative times, natural label order, filters and selection across pages and renamed groups.\n")
}
test_culture_search()
