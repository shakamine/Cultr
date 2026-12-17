source("src/load.R")
source("src/ui.R")

test_passage_remaining <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Partial Passage")
  preview <- function(kind,...) dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
  commit <- function(d,links=NULL,key=new_id(db)) dispatch_tool(db,"commit_operation",
    list(draft_id=d$draft_id,request_id=key),c(ctx,list(plan_links=links)))
  save <- function(...) commit(preview(...))
  reject <- function(expr,pattern=NULL) {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),is.null(pattern) || grepl(pattern,err$message,fixed=TRUE))
  }
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Dish",unit="dish")$entity_id
  register <- function(label) save("register_group",label=label,quantity=3L,cell_line_id=line,vessel_id=vessel,
    started_on="2026-01-01",passage=2L)
  group <- function(id) group_snapshot(db,id)
  child <- function(record) record$children[[1]]$group_id
  dest <- function(label) list(label=label,vessel_id=vessel,quantity=1L,mode="ratio",dose=3)
  day <- "2026-01-02"
  passage <- function(id,backup,name,n=2L,...) preview("passage",group_id=id,harvested=n,occurred_at=day,
    retained_label=backup,outputs=list(dest(name)),...)
  edit <- function(e,field,...) save("correct",group_id=e$entity_id,event_id=e$event_id,field=field,...)
  void <- function(e) save("void",group_id=e$entity_id,event_id=e$event_id)
  birth <- register("Main")
  id <- birth$entity_id
  before <- group(id)
  other <- register("Other")$entity_id
  reject(passage(id,"main","Next"),"different label")
  reject(passage(id,"Backup","backup"),"Another row")
  reject(passage(id,"Other","Main"),"already uses")
  reject(passage(id,"Backup","Main",3L),"at least one")
  reject(preview("passage",group_id=id,harvested=1L,occurred_at=day,outputs=list(dest("Main"))))
  plan_write(db,list(op="save",mode="new",rows=list(list(kind="feed",planned_label="Reserved"))))
  reject(passage(id,"Reserved","Main"),"planned group")
  stale <- passage(id,"New","Main")
  register("New")
  reject(commit(stale))
  stopifnot(group(id)$quantity==3L,group(id)$label=="Main")

  # A single entry has one source, a distinct seeded destination and no split.
  d <- passage(id,"Backup","Main")
  stopifnot(d$changes$rename$transferred,d$changes$sources[[1]]$remaining==1L,group(id)$label=="Main")
  key <- new_id(db)
  p <- commit(d,key=key)
  heir <- child(p)
  stopifnot(commit(d,key=key)$event_id==p$event_id,p$entity_id==id,p$retained_label=="Backup",
    group(id)$label=="Backup",group(id)$quantity==1L,group(id)$episode_id==before$episode_id,
    group(id)$passage==2L,heir!=id,group(heir)$label=="Main",group(heir)$passage==3L,
    group(heir)$episode_id!=before$episode_id,
    identical(query(db,"SELECT relation FROM group_relations WHERE event_id=?",p$event_id)$relation,"passage"))
  # Both the inline editor and individual corrections preserve a positive
  # remainder. A correction to an older count replays the same rule.
  count <- function(n) edit(p,"source_quantities",replacement_quantities=list(list(quantity=n)))
  reject(count(3L),"Backup")
  reject(edit(birth,"quantity",replacement_quantity=2L),"Backup")
  reject(edit(birth,"group_label",replacement_text="Rewrite"))
  reject(edit(p,"destinations",destination_changes=list(list(group_id=heir,label="Replacement"))))
  f <- list(group=group(id),kind="passage",target=edit_target(db,p$event_id,group(id)),
    event_id=p$event_id,version=change_version(db),destination_ids=heir)
  op <- f$target$detail$operation
  op$harvested <- 3L
  reject(review_edit(db,f,list(branch=op,dest_ids=1L)),"Backup")
  count(1L)
  edit(p,"destinations",destination_changes=list(list(group_id=heir,quantity=2L)))
  stopifnot(group(id)$quantity==2L,group(heir)$quantity==2L,
    read_detail(db,p$event_id)$changes$rename$previous=="Main")
  again <- save("split_group",group_id=id,occurred_at=day,retained_label="Later",outputs=list())
  reject(void(p),"later rename")
  void(again)
  void(p)
  stopifnot(group(id)$label=="Main",group(id)$quantity==3L,group_label_status(db,"Backup")=="available",
    !nrow(query(db,"SELECT 1 FROM culture_groups WHERE id=?",heir)))

  # Only the primary source changes its name. A full pooled source can
  # still pass its label on, and a combined Freeze is rolled back together.
  mix <- list(list(group_id=other,harvested=1L))
  reject(passage(id,"Backup","Other",additional_pooled_sources=mix))
  mix[[1]]$harvested <- 3L
  combined <- commit(passage(id,"Backup","Other",additional_pooled_sources=mix,
    freeze=list(vials=1L,label="Stock")))
  stopifnot(group(id)$label=="Backup",group(other)$status=="ended",group(child(combined))$label=="Other",
    group_label_status(db,"Main")=="taken",!is.null(combined$stock_id))
  void(combined)
  stopifnot(group(id)$label=="Main",group(other)$quantity==3L,!nrow(query(db,"SELECT 1 FROM frozen_stocks")))

  plan <- new_plan(db,"Follow-up")
  add <- function(kind) plan_insert(db,list(plan_id=plan,kind=kind,day=day,group_id=id))
  scheduled <- add("passage")
  keep <- add("observe")
  move <- add("feed")
  later <- add("observe")
  d <- passage(id,"Backup","Main")
  links <- plan_link_preview(db,d,scheduled)
  html <- as.character(plan_link_controls(links))
  stopifnot(grepl("Keep on Backup",html),grepl("Move to Main",html))
  input <- list(plan_link=scheduled)
  input[[paste0("plan_route_",keep)]] <- "keep"
  input[[paste0("plan_route_",move)]] <- "move_1"
  saved <- commit(d,plan_link_inputs(links,input))
  stopifnot(plan_item(db,scheduled)$event_id==saved$event_id,
    plan_item(db,keep)$group_id==id,!plan_item(db,keep)$needs_review,
    plan_item(db,move)$group_id==child(saved),plan_item(db,later)$group_id==id,
    plan_item(db,later)$needs_review==1L,!nrow(query(db,"PRAGMA foreign_key_check")))
  reject(void(saved),"plan item")
}

test_passage_remaining()
cat("PASS: partial Passage, retained source, name transfer, corrections, freeze, Void and scheduled work.\n")
