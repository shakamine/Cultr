source("src/load.R")
source("src/ui.R")

test_freeze_passage <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Combined record test")
  preview <- function(kind,...) dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
  commit <- function(d,links=NULL) dispatch_tool(db,"commit_operation",
    list(draft_id=d$draft_id,request_id=new_id(db)),c(ctx,list(plan_links=links)))
  save <- function(...) commit(preview(...))
  reject <- function(expr,pattern) {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),grepl(pattern,err$message,ignore.case=TRUE))
  }
  day <- "2026-01-02"
  line <- save("register_cell_line",name="Fixture")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish",area_cm2=10)$entity_id
  parent <- save("register_group",label="Source",quantity=3L,passage=4L,
    cell_line_id=line,vessel_id=dish,started_on="2026-01-01")$entity_id
  group <- function(id) group_snapshot(db,id)
  stock <- function() records(query(db,stock_select))[[1]]
  dest <- list(label="Branch",vessel_id=dish,quantity=1L,mode="live_cells",dose=55)
  lot <- list(label="Shared",vials=3L,storage_location="Test",cells_per_vial=15,
              freezing_medium="Frozen A",volume_per_vial_ml=0.75)
  operation <- function(freeze) preview("passage",group_id=parent,occurred_at=day,harvested=2L,
    count_mode="live",concentration=100,volume_ml=1,outputs=list(dest),freeze=freeze)
  reject(operation(list(vials=0L)),"1,000,000")
  reject(operation(list(vials=1L,volume_per_vial_ml=0)),"greater than 0")
  reject(operation(list(vials=1L,freezing_medium=strrep("X",121))),"120")
  reject(operation(list(vials=2L,wells_per_vial=1)),"confluence")
  reject(operation(c(lot,list(quantity=1L))),"unknown")
  excess <- operation(modifyList(lot,list(vials=4L)))
  stopifnot(length(excess$warnings)>0,isTRUE(all.equal(excess$changes$allocated_ml,1.15)))
  plan <- new_plan(db,"Shared work")
  item <- plan_insert(db,list(plan_id=plan,kind="freeze",group_id=parent,day=day))
  d <- operation(lot)
  links <- plan_link_preview(db,d,item)
  stopifnot(!length(d$warnings),d$changes$allocated_ml==1,group(parent)$quantity==3L,
    nrow(query(db,"SELECT * FROM frozen_stocks"))==0,links$preferred==item)
  event <- commit(d,plan_link_inputs(links,list(plan_link=item)))
  id <- event$event_id
  child <- event$children[[1]]$group_id
  stopifnot(plan_item(db,item)$event_id==id,stock()$freeze_event_id==id,stock()$passage==4,
    identical(stock()$freezing_medium,"Frozen A"),isTRUE(stock()$volume_per_vial_ml==0.75),
    identical(recent_freezing_media(db),"Frozen A"),!length(media_by_line(db)$default),
    group(child)$passage==5,group(parent)$quantity==1,stock()$remaining_vials==3,
    nrow(query(db,"SELECT * FROM events WHERE kind IN ('freeze','passage')"))==1,
    length(compare_data(db,parent,"UTC")$groups[[1]]$density)==1)
  reject(preview("freeze",group_id=parent,occurred_at=day,quantity=1L,vials=1L,label="Shared"),'"Shared" already exists')
  edit <- function(freeze,save=FALSE) {
    g <- group(parent)
    f <- list(kind="passage",group=g,target=edit_target(db,id,g),event_id=id,
              version=change_version(db),destination_ids=child)
    op <- f$target$detail$operation
    op$freeze <- freeze
    values <- list(branch=op,dest_ids=1L)
    if (save) commit_edit(db,f,values,ctx) else review_edit(db,f,values)
  }
  stopifnot(edit(NULL)$required,stock()$remaining_vials==3,plan_item(db,item)$status=="completed")
  edit(NULL,TRUE)
  stopifnot(nrow(query(db,"SELECT * FROM frozen_stocks"))==0,plan_item(db,item)$status=="pending",
    !length(recent_freezing_media(db)),
    group(parent)$quantity==1,group(child)$quantity==1)
  edit(lot,TRUE)
  stopifnot(grepl("Freeze & Passage",plan_link_candidates(db,item)[[1]]$label,fixed=TRUE))
  same <- stock()$id
  thaw <- function(label,when=day) preview("thaw",stock_id=same,occurred_at=when,
    label=label,vials=2L,vessel_id=dish,quantity=1L)
  reject(thaw("Early","2026-01-01"),"Freeze")
  draw <- commit(thaw("From stock"))
  stopifnot(group(draw$entity_id)$passage==4,stock()$remaining_vials==1)
  reject(edit(NULL,TRUE),'2 vials.*Thaw for "From stock".*2026-01-02')
  reject(edit(modifyList(lot,list(vials=1L)),TRUE),'stock "Shared".*at least 2 vials.*entered 1.*Thaw for "From stock".*2026-01-02')
  reject(preview_void(db,id),'2 vials.*Thaw for "From stock".*2026-01-02')
  edit(modifyList(lot,list(vials=4L,freezing_medium="Frozen B",volume_per_vial_ml=0.25)),TRUE)
  stopifnot(stock()$id==same,stock()$remaining_vials==2,
    identical(recent_freezing_media(db),"Frozen B"),isTRUE(stock()$volume_per_vial_ml==0.25),
    read_detail(db,draw$event_id)$changes$vials_before==4,group(parent)$quantity==1)
  exported <- export_snapshot(db,parent,zone="UTC")$records
  combined <- Filter(function(r) r$id==id,exported)[[1]]
  stopifnot(identical(combined$freeze$freezing_medium,"Frozen B"),isTRUE(combined$freeze$volume_per_vial_ml==0.25),
            is.null(combined$freeze$storage_location),isTRUE(combined$measurement$volume_ml==1))
  commit_void(db,preview_void(db,draw$event_id))
  stopifnot(stock()$remaining_vials==4)
  commit_void(db,preview_void(db,id))
  stopifnot(group(parent)$quantity==3,nrow(query(db,"SELECT * FROM frozen_stocks"))==0,
    !length(recent_freezing_media(db)),
    nrow(query(db,"SELECT * FROM culture_groups"))==1,!nrow(query(db,"PRAGMA foreign_key_check")))
  cat("PASS: Freeze & Passage preview, single debit, plan, edits, thaw and atomic void.\n")
}
test_freeze_passage()
