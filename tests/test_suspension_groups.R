source("src/load.R")
source("src/ui.R")

test_suspension_groups <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Culture settings fixture")
  preview <- function(kind,...) dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
  commit <- function(draft) dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  save <- function(...) commit(preview(...))
  reject <- function(expr,key) {
    err <- tryCatch(force(expr),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),identical(err$field,key))
  }
  group <- function(id) group_snapshot(db,id)
  stock <- function(id) records(query(db,paste(stock_select,"WHERE s.id=?"),id))[[1]]
  child <- function(event,n=1L) event$children[[n]]$group_id
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- function(name) save("register_vessel",name=name,unit="flask",area_cm2=25,area_source="Fixture")$entity_id
  first <- vessel("Flask A")
  second <- vessel("Flask B")
  day <- "2026-01-02"
  register <- function(label,...) save("register_group",label=label,quantity=15L,cell_line_id=line,
    vessel_id=first,passage=3L,started_on="2026-01-01",...)
  out <- function(label,vessel=first,...) list(label=label,quantity=5L,vessel_id=vessel,mode="ratio",dose=30,...)
  passage <- function(id,outputs,...) preview("passage",group_id=id,occurred_at=day,harvested=1L,
    outputs=outputs,...)
  correct <- function(event,field,...) preview("correct",event_id=event$event_id,group_id=event$entity_id,
    field=field,...)
  reject(register("Invalid",volume_per_vessel_ml=2),"volume_per_vessel_ml")
  reject(register("Invalid",culture_mode="suspension",volume_per_vessel_ml=0),"volume_per_vessel_ml")
  reject(register("Invalid",seed_live_per_ml=1),"seed_live_per_ml")
  reject(register("Invalid",seed_live_per_cm2=1,seed_live_per_unit=10),"seed_live_per_unit")
  dry <- register("Density",seed_live_per_cm2=0)
  seed_row <- function(id) {
    g <- compare_groups(db,id)
    g[g$id==id,]
  }
  stopifnot(seed_row(dry$entity_id)$initial==0)
  commit(correct(dry,"seed_live_per_cm2",replacement_value=4))
  stopifnot(seed_row(dry$entity_id)$initial==100)
  wet <- register("Volume",culture_mode="suspension",seed_live_per_ml=2)
  stopifnot(seed_row(wet$entity_id)$seed_live_cells_ml==2,is.na(seed_row(wet$entity_id)$initial))
  commit(correct(wet,"volume_per_vessel_ml",replacement_volume_ml=3))
  stopifnot(seed_row(wet$entity_id)$initial==6)
  unknown <- save("register_vessel",name="No area",unit="dish")$entity_id
  dest <- list(label="Area",quantity=1L,vessel_id=unknown,mode="live_cells_cm2",dose=10)
  mixed <- commit(passage(dry$entity_id,list(dest,out("Sibling"))))
  area_id <- child(mixed)
  stopifnot(seed_row(area_id)$seed_density==10,is.na(seed_row(area_id)$initial))
  save("edit_vessel",reference_id=unknown,name="No area",unit="dish",area_cm2=3)
  stopifnot(seed_row(area_id)$initial==30)
  save("edit_vessel",reference_id=unknown,name="No area",unit="dish")
  stopifnot(seed_row(area_id)$seed_density==10,is.na(seed_row(area_id)$initial))
  initial <- register("H01")
  root <- initial$entity_id
  transfer <- commit(passage(root,list(out("H02"),out("H03"))))
  a <- child(transfer)
  b <- child(transfer,2L)
  split <- save("split_group",group_id=a,occurred_at=day,outputs=list(list(label="H04",quantity=1L)))
  c <- child(split)
  reject(correct(split,"destinations",destination_changes=list(list(group_id=c,culture_mode="suspension"))),
         "destination_changes")
  old <- save("freeze",group_id=a,occurred_at=day,quantity=1L,vials=2L)
  before <- group(b)
  change <- correct(transfer,"destinations",destination_changes=list(list(group_id=a,
    culture_mode="suspension",volume_per_vessel_ml=10)))
  cards <- as.character(tagList(review_destination_edits(change$changes,"UTC")))
  stopifnot(grepl("H02",cards),!grepl("H03",cards),grepl("10 mL per vessel",cards),
    length(change$changes$previous)==2L,change$changes$previous[[1]]$culture_mode=="adherent",
    change$changes$replacement[[1]]$group_id==a,change$changes$replacement[[1]]$volume_per_vessel_ml==10,
    group(a)$culture_mode=="adherent")
  commit(change)
  stopifnot(identical(group(b),before),group(root)$culture_mode=="adherent",group(c)$culture_mode=="adherent",
    group(a)$volume_per_vessel_ml==10,stock(old$stock_id)$culture_mode=="adherent")
  reject(correct(transfer,"destinations",destination_changes=list(list(group_id=b,volume_per_vessel_ml=3))),
         "volume_per_vessel_ml")
  save("observe",group_id=a,occurred_at=day,live_cells_ml=50,volume_per_vessel_ml=8)
  reject(passage(a,list(out("Bad",volume_per_vessel_ml=5,clear_volume_per_vessel_ml=TRUE))),
         "clear_volume_per_vessel_ml")
  draft <- passage(a,list(out("H05"),out("H06",second),out("H07",clear_volume_per_vessel_ml=TRUE),
    out("H08",culture_mode="adherent")),count_mode="live",volume_ml=20,concentration=100,
    freeze=list(vials=2L,volume_per_vial_ml=1),retained_label="A remaining")
  rows <- draft$changes$allocations
  stopifnot(rows[[1]]$culture_mode=="suspension",rows[[1]]$volume_per_vessel_ml==10,
    rows[[2]]$culture_mode=="suspension",is.null(rows[[2]]$volume_per_vessel_ml),
    is.null(rows[[3]]$volume_per_vessel_ml),is.null(rows[[4]]$volume_per_vessel_ml),
    is.null(rows[[1]]$live_per_cm2),rows[[4]]$live_per_cm2>0)
  combined <- commit(draft)
  stopifnot(group(a)$label=="A remaining",group(a)$volume_per_vessel_ml==10,
    group(child(combined))$volume_per_vessel_ml==10,is.null(group(child(combined,2L))$volume_per_vessel_ml),
    stock(combined$stock_id)$culture_mode=="suspension")
  later <- save("freeze",group_id=a,occurred_at=day,quantity=1L,vials=2L,label="Suspension lot")
  stopifnot(stock(later$stock_id)$culture_mode=="suspension")
  repeat_split <- save("split_group",group_id=child(combined),occurred_at=day,retained_label="New name",
    outputs=list(list(label="Split child",quantity=2L)))
  stopifnot(group(child(repeat_split))$volume_per_vessel_ml==10,
    group(child(combined))$volume_per_vessel_ml==10)
  # Two independent destination corrections after a rename leave the earlier
  # measurement, split groups and stock snapshots intact.
  change <- correct(transfer,"destinations",destination_changes=list(list(group_id=a,culture_mode="adherent"),
    list(group_id=b,culture_mode="suspension",volume_per_vessel_ml=12)))
  stopifnot(length(change$changes$replacement)==2L)
  commit(change)
  stopifnot(is.null(group(a)$volume_per_vessel_ml),group(b)$volume_per_vessel_ml==12,
    group(c)$culture_mode=="adherent",group(child(combined))$volume_per_vessel_ml==10,
    stock(later$stock_id)$culture_mode=="suspension",query(db,"SELECT volume_per_vessel_ml FROM observations")[[1]]==8)
  thaw <- function(label,...) save("thaw",occurred_at=day,vials=1L,vessel_id=first,quantity=1L,label=label,...)
  thawed <- thaw("Thawed",stock_id=combined$stock_id,count_mode="live",concentration=200,volume_ml=5)
  stopifnot(group(thawed$entity_id)$culture_mode=="suspension",is.null(group(thawed$entity_id)$volume_per_vessel_ml),
    group(thaw("Override",stock_id=combined$stock_id,culture_mode="adherent")$entity_id)$culture_mode=="adherent")
  external <- thaw("External",cell_line_id=line,culture_mode="suspension",volume_per_vessel_ml=3)
  commit(correct(external,"volume_per_vessel_ml",clear_value=TRUE))
  stopifnot(is.null(group(external$entity_id)$volume_per_vessel_ml))
  commit(correct(thawed,"volume_per_vessel_ml",replacement_volume_ml=4))
  commit(correct(thawed,"culture_mode",replacement_text="adherent"))
  stopifnot(is.null(group(thawed$entity_id)$volume_per_vessel_ml),
    read_detail(db,thawed$event_id)$operation$culture_mode=="adherent",stock(combined$stock_id)$culture_mode=="suspension")

  # The primary source determines all defaults, even when its own volume is
  # unknown. Mixing volumes alone should not trigger the warning.
  primary <- register("P",culture_mode="suspension",volume_per_vessel_ml=6)$entity_id
  empty <- register("Empty",culture_mode="suspension")$entity_id
  # A measured source volume and a destination's default volume describe
  # different records. Neither may replace a blank value in the other.
  density <- function(label,...) list(label=label,vessel_id=first,quantity=1L,
    mode="live_cells_ml",dose=75,...)
  reject(passage(root,list(density("Invalid"))),"mode")
  trial <- passage(primary,list(density("Target"),out("Ratio"),density("No volume",clear_volume_per_vessel_ml=TRUE)),
    count_mode="live",concentration=300)
  targets <- trial$changes$allocations
  stopifnot(is.null(trial$changes$measurement$input$volume_ml),is.null(targets[[2]]$live_per_ml),
    targets[[1]]$live_per_ml==75,targets[[1]]$live_per_unit==450,targets[[1]]$ml_per_unit==1.5,
    is.null(targets[[1]]$live_per_cm2),is.null(targets[[3]]$live_per_unit),
    targets[[3]]$live_per_ml==75,is.null(targets[[3]]$ml_per_unit),
    any(grepl("No destination volume",unlist(trial$warnings))))
  over <- passage(primary,list(density("Target"),density("No volume",clear_volume_per_vessel_ml=TRUE)),
    count_mode="live",concentration=300,volume_ml=1)
  stopifnot(!is.null(over$changes$shortfall),over$changes$shortfall %in% unlist(over$warnings),
    any(grepl("No destination volume",unlist(over$warnings))))
  recorded <- commit(trial)
  adjust <- function(...) commit(correct(recorded,"destinations",
    destination_changes=list(list(group_id=child(recorded),...))))
  adjust(volume_per_vessel_ml=4)
  detail <- read_detail(db,recorded$event_id)
  revised <- detail$changes$allocations[[1]]
  indexed <- records(query(db,"SELECT * FROM allocations WHERE child_id=?",child(recorded)))[[1]]
  stopifnot(revised$dose==75,revised$mode=="live_cells_ml",revised$live_per_unit==300,revised$ml_per_unit==1,
    indexed$live_per_unit==300,indexed$mode=="live_cells",indexed$dose==300,
    detail$operation$outputs[[1]]$mode=="live_cells_ml")
  adjust(mode="live_cells",dose=400)
  revised <- read_detail(db,recorded$event_id)$changes$allocations[[1]]
  stopifnot(revised$live_per_ml==100,revised$live_per_unit==400)
  pool <- function(id,other) passage(id,list(out("Pooled")),
    additional_pooled_sources=list(list(group_id=other,harvested=1L)))
  warning <- "Mixed culture modes. Check destinations."
  one <- pool(primary,root)
  two <- pool(root,primary)
  stopifnot(sum(unlist(one$warnings)==warning)==1L,sum(unlist(two$warnings)==warning)==1L,
    one$changes$allocations[[1]]$volume_per_vessel_ml==6,two$changes$allocations[[1]]$culture_mode=="adherent",
    is.null(pool(empty,primary)$changes$allocations[[1]]$volume_per_vessel_ml),
    !warning %in% unlist(pool(primary,empty)$warnings))
  pooled <- commit(one)
  donor <- child(pooled)
  change_vessel <- function(vessel,...) commit(correct(pooled,"destinations",
    destination_changes=list(list(group_id=donor,vessel_id=vessel,...))))
  change_vessel(second)
  stopifnot(is.null(group(donor)$volume_per_vessel_ml))
  change_vessel(first)
  stopifnot(group(donor)$volume_per_vessel_ml==6)
  change_vessel(second,volume_per_vessel_ml=4)
  stopifnot(group(donor)$volume_per_vessel_ml==4)
  commit(correct(initial,"culture_mode",replacement_text="suspension"))
  commit(correct(initial,"volume_per_vessel_ml",replacement_volume_ml=2))
  stopifnot(group(root)$volume_per_vessel_ml==2,group(a)$culture_mode=="adherent",
            group(b)$volume_per_vessel_ml==12)

  # Form controls and a note-only History edit use the same saved settings.
  g <- group_snapshot(db,root)
  target <- edit_target(db,transfer$event_id,g)
  f <- list(kind="passage",event_id=target$id,group=g,target=target,
    destination_ids=c(a,b),version=change_version(db))
  inputs <- list(harvested=1L,note="Added context",
    dest_1_label="H02",dest_1_mode="ratio",dest_1_ratio=30,dest_1_quantity=5L,dest_1_vessel_id=first,
    dest_1_culture_mode=FALSE,dest_1_volume_per_vessel_ml=100,
    dest_2_label="H03",dest_2_mode="ratio",dest_2_ratio=30,dest_2_quantity=5L,dest_2_vessel_id=first,
    dest_2_culture_mode=TRUE,dest_2_volume_per_vessel_ml=12)
  before <- list(group(a),group(b))
  noted <- commit_edit(db,f,record_edit_values(f,inputs,"UTC",1:2,character()),ctx)
  stopifnot(length(noted$fields)==1L,noted$fields[[1]]$field=="note",identical(before,list(group(a),group(b))))
  g$quantity_unit <- "flask"
  vessels <- reference_vessels(db)
  no_volume <- list_cultures(db,list(group_id=empty))$cultures[[1]]
  html <- as.character(destination_editor(vessels,g,target$detail$operation$outputs,TRUE,selected=2L))
  stopifnot(grepl('class="tab-pane active" data-value="2"',html,fixed=TRUE),
    grepl("Suspension culture",html),grepl("Use source volume",html),
    !grepl("Use source volume",as.character(destination_editor(vessels,no_volume))),
    !grepl("Suspension culture",as.character(split_inputs(g))),
    !grepl("Suspension culture",as.character(split_inputs(g,list(list(label="Split",quantity=1L)),TRUE))),
    !nrow(query(db,"PRAGMA foreign_key_check")))
  # An active successor now holds the old label of the second destination.
  # Its original History edit must still lead to that destination's tab.
  path <- Sys.getenv("CULTR_BROWSER_FIXTURE")
  if (nzchar(path)) {
    commit(passage(b,list(out("H03")),retained_label="H03 kept"))
    source <- register("Choices",culture_mode="suspension",volume_per_vessel_ml=5,treatment="Fixture A")
    today <- as.character(as.Date(Sys.time(),tz=display_zone()))
    planned <- list(culture_mode="suspension",volume_per_vessel_ml=3,treatment="Fixture B")
    plan_write(db,list(op="save",mode="new",rows=list(
      list(kind="passage",group_id=source$entity_id,day=today,amounts=list(outputs=list(planned))))))
    transfer <- register("Transfer",culture_mode="suspension",volume_per_vessel_ml=5)
    vessels <- list(A=first,B=second,C=vessel("Flask C"))
    for (key in names(vessels)) plan_write(db,list(op="save",mode="new",name=paste("Plan",key),
      rows=list(list(kind="passage",group_id=transfer$entity_id,day=today,
        amounts=list(outputs=list(list(vessel_id=vessels[[key]])))))))
    plan_write(db,list(op="save",mode="new",name="Full transfer",rows=list(
      list(kind="passage",group_id=transfer$entity_id,day=today,amounts=list(harvested=15L)))))
    execute(db,"VACUUM INTO ?",path)
  }
  cat("PASS: independent culture defaults, pooled sources, stock snapshots, Thaw, splits and History edits.\n")
}

test_suspension_groups()
