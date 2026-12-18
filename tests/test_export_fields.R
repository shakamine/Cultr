source("src/load.R")

test_export_fields <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  call <- function(name,...) dispatch_tool(db,name,object(...),list(channel="shiny",client="PrivateClient"))
  save <- function(kind,...) {
    draft <- call("preview_operation",operation=list(kind=kind,...))
    call("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  line <- save("register_cell_line",name="Example",clone="Test")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish",area_cm2=10)$entity_id
  date <- "2026-06-01"
  registration <- save("register_group",label="A",quantity=8L,cell_line_id=line,vessel_id=vessel,
    started_on=date,medium="Entry",treatment="DrugInitial",location="ShelfA",seed_live_per_unit=0)
  root <- registration$entity_id
  event <- function(kind,...) save(kind,group_id=root,occurred_at=date,...)
  edit <- function(record,field,reason="Checked",...) save("correct",group_id=root,
    event_id=record$event_id,field=field,reason=reason,performed_by="PersonEditor",...)
  obs <- event("observe",scope="representative",sampled_quantity=2L,
    confluence_pct=11,note="MemoOld",performed_by="PersonFirst")
  feed <- event("feed",medium="FeedOld",note="MemoClear")
  treat <- event("treat",treatment="DrugOld",note="MemoTreat")
  lot <- event("freeze",quantity=1L,vials=2L,label="OldLot",storage_location="ShelfOld",cells_per_vial=33,
               freezing_medium="Frozen A",volume_per_vial_ml=0.5,
               count_mode="live",concentration=28,volume_ml=3,consumed_ml=0.01)
  thaw <- save("thaw",stock_id=lot$stock_id,label="B",vessel_id=vessel,
    quantity=2L,vials=1L,occurred_at=date,location="ShelfB",treatment="DrugB",medium="ThawMedium",
    cells_per_vial=48,count_mode="total",concentration=20,volume_ml=2,viability_pct=75,instrument="Counter")
  sample <- event("harvest_supernatant",quantity=3L,volume_ml=0.1,display_volume_unit="uL")
  edit(registration,"location","ShelfReason",replacement_text="ShelfNew")
  note <- edit(obs,"note","MemoReason",replacement_note="MemoNew")
  perf <- edit(obs,"performed_by","PersonReason",replacement_text="PersonNew")
  cleared <- edit(feed,"note",clear_value=TRUE)
  edit(feed,"medium",replacement_text="FeedNew")
  edit(obs,"value_basis",replacement_text="measured")
  pct <- edit(obs,"confluence_pct",replacement_pct=0)
  drug <- edit(treat,"treatment","DrugReason",replacement_text="DrugNew")
  loc <- edit(lot,"storage_location","ShelfReason",replacement_text="ShelfStock")
  edit(lot,"stock_label",replacement_text="NewLot")
  medium <- edit(lot,"freezing_medium",replacement_text="Frozen B")
  volume <- edit(lot,"volume_per_vial_ml",replacement_volume_ml=0.75)
  edit(lot,"vial_contents",wells_per_vial=0.5,confluence_pct=25)
  edit(sample,"volume_ml",replacement_volume_ml=0.025,replacement_volume_unit="uL")

  # Use several statuses in the same plan, including an unrelated completed item.
  plan <- new_plan(db,"FixturePlan")
  pending <- function(kind,...) plan_write(db,list(op="save",mode="new",
    rows=list(list(plan_id=plan,kind=kind,...))))$ids[[1]]
  linked <- function(record,...) {
    id <- pending(record$kind,...)
    plan_write(db,list(op="link",id=id,revision=1L,event_id=record$event_id))
    id
  }
  observe_plan <- linked(obs,notes="MemoPlan",amounts=list(sampled_quantity=4L))
  linked(sample,amounts=list(quantity=1L,volume=70,volume_unit="uL"))
  linked(treat,notes="DrugPlanMemo")
  pending("feed",notes="HiddenPending")
  canceled <- pending("freeze",notes="HiddenCanceled")
  task <- pending("task",title="HiddenTask")
  plan_write(db,list(op="cancel",id=canceled,revision=1L))
  plan_write(db,list(op="task",id=task,revision=1L,checked=TRUE))
  outside <- save("register_group",label="Other",quantity=1L,cell_line_id=line,vessel_id=vessel)
  unrelated <- linked(outside,notes="HiddenOther")

  ids <- function(rows) vapply(rows,`[[`,"","id")
  find <- function(rows,record) rows[[match(record$event_id,ids(rows))]]
  flags <- export_defaults()
  all_on <- lapply(flags,function(x) TRUE)
  snapshot <- function(options=flags,selected=c(root,thaw$entity_id))
    export_snapshot(db,selected,fields=options)$records
  rows <- snapshot()
  actual <- find(rows,obs)
  frozen <- find(rows,lot)
  thawed <- find(rows,thaw)
  stopifnot(identical(actual$occurred_at,date),actual$scope=="representative",
    actual$confluence_pct==0,actual$value_basis=="measured",
    actual$sampled_quantity==2L,actual$target_quantity==8L,actual$quantity_unit=="dish",
    actual$note=="MemoNew",is.null(actual$performed_by),is.null(actual$linked_plan),
    find(rows,registration)$seed_live_per_unit==0,find(rows,registration)$live_basis=="recorded",
    find(rows,registration)$treatment=="DrugInitial",find(rows,registration)$medium=="Entry",
    find(rows,feed)$medium=="FeedNew",is.null(find(rows,feed)$note),find(rows,treat)$treatment=="DrugNew",
    frozen$stock_label=="NewLot",frozen$vials==2L,frozen$quantity==1L,frozen$quantity_after==7L,
    identical(frozen$freezing_medium,"Frozen B"),isTRUE(frozen$volume_per_vial_ml==0.75),
    isTRUE(frozen$measurement$volume_ml==3),is.null(thawed$freezing_medium),is.null(thawed$volume_per_vial_ml),
    frozen$wells_per_vial==0.5,frozen$confluence_pct==25,is.null(frozen$cells_per_vial),
    identical(frozen$measurement$count_mode,"live"),isTRUE(frozen$measurement$consumed_ml==0.01),
    isTRUE(frozen$measurement$counts$live_cells==84),isTRUE(frozen$measurement$counts$live_cells_ml==28),
    thawed$stock_label=="NewLot",thawed$medium=="ThawMedium",isTRUE(thawed$cells_per_vial==48),
    identical(thawed$measurement$count_mode,"total"),isTRUE(thawed$measurement$concentration==20),
    isTRUE(thawed$measurement$volume_ml==2),isTRUE(thawed$measurement$viability_pct==75),is.null(thawed$viability_pct),
    identical(thawed$measurement$instrument,"Counter"),isTRUE(thawed$measurement$counts$live_cells==30),
    isTRUE(thawed$measurement$counts$total_cells==40),isTRUE(thawed$measurement$counts$dead_cells_ml==5),
    find(rows,sample)$volume_ml==0.025,find(rows,sample)$display_volume_unit=="uL",
    !grepl("OldLot|MemoOld|MemoClear|DrugOld|FeedOld|Shelf|Person|FixturePlan|PrivateClient|original_",json(rows)))
  full <- snapshot(all_on)
  item <- find(full,obs)$linked_plan
  stopifnot(item$id==observe_plan,item$event_id==obs$event_id,item$amounts$sampled_quantity==4L,
    item$status=="completed",item$notes=="MemoPlan",find(full,sample)$linked_plan$amounts$volume==70,
    find(full,lot)$storage_location=="ShelfStock",find(full,registration)$location=="ShelfNew",
    identical(find(full,medium)$previous,"Frozen A"),identical(find(full,medium)$replacement,"Frozen B"),
    isTRUE(find(full,volume)$previous==0.5),isTRUE(find(full,volume)$replacement==0.75),
    find(full,thaw)$location=="ShelfB",find(full,obs)$performed_by=="PersonNew",
    find(full,pct)$previous==11,find(full,pct)$replacement==0,find(full,pct)$target_event_id==obs$event_id,
    find(full,pct)$performed_by=="PersonEditor",find(full,pct)$reason=="Checked",
    "replacement" %in% names(find(full,cleared)),is.null(find(full,cleared)$replacement),
    !grepl("Hidden|PrivateClient|operation|original_|revision|local_operator|detail_json",json(full)),
    !grepl(unrelated,json(full),fixed=TRUE))

  # Each disabled field also removes the corrective record itself, its reason
  # and its timestamps. Retain other edits and independent plan quantities.
  for (key in names(flags)) {
    opts <- all_on
    opts[[key]] <- FALSE
    rows <- snapshot(opts)
    pattern <- switch(key,notes="Memo|note",treatment="Drug|treatment",
      operator="Person|performed_by",storage="Shelf|location",plans="FixturePlan|linked_plan",
      corrections="Checked|replacement|correct|MemoOld|DrugOld|FeedOld|OldLot|PersonFirst|ShelfOld")
    stopifnot(!grepl(pattern,json(rows)),
      (pct$event_id %in% ids(rows))==opts$corrections,
      (note$event_id %in% ids(rows))==(opts$corrections && opts$notes),
      (perf$event_id %in% ids(rows))==(opts$corrections && opts$operator),
      (drug$event_id %in% ids(rows))==(opts$corrections && opts$treatment),
      (loc$event_id %in% ids(rows))==(opts$corrections && opts$storage),
      (!opts$plans || observe_plan==find(rows,obs)$linked_plan$id),
      treat$event_id %in% ids(rows),find(rows,obs)$confluence_pct==0)
  }

  # Non-selected sibling data must not leak through arrays or edits. Position
  # two remains paired with its own recorded amounts even if position one is hidden.
  destination <- function(label,mode,dose,...) list(label=label,vessel_id=vessel,
    quantity=1L,mode=mode,dose=dose,...)
  transfer <- event("passage",harvested=2L,count_mode="live",volume_ml=2,concentration=100,
    outputs=list(destination("HiddenSibling","live_cells",1,medium="HiddenMedium",
      treatment="HiddenDrug",location="HiddenShelf"),
      destination("Visible","ratio",5,medium="MediumB",treatment="DrugC",location="ShelfC")))
  branch <- transfer$children[[2]]$group_id
  qty <- function(a,b) list(list(quantity=a),list(quantity=b))
  hidden <- edit(transfer,"destination_quantities","HiddenEdit",replacement_quantities=qty(2L,1L))
  shown <- edit(transfer,"destination_quantities",replacement_quantities=qty(3L,2L))
  edit(transfer,"instrument",replacement_text="Counter")
  linked(transfer,destinations=list(list(planned_label="Plan A"),list(planned_label="Plan B")),
    amounts=list(harvested=5L,outputs=list(NULL,
    list(quantity=6L,vessel_id=vessel,mode="ratio",dose=4))))
  rows <- snapshot(all_on,c(root,branch))
  passage <- find(rows,transfer)
  allocation <- passage$destinations[[1]]
  intended <- passage$linked_plan$amounts
  stopifnot(!grepl("Hidden",json(rows)),!grepl(transfer$children[[1]]$group_id,json(rows),fixed=TRUE),
    !hidden$event_id %in% ids(rows),length(find(rows,shown)$previous)==1L,
    find(rows,shown)$previous[[1]]$group_id==branch,find(rows,shown)$replacement[[1]]$quantity==2L,
    length(passage$destinations)==1L,allocation$group_id==branch,allocation$medium=="MediumB",
    allocation$treatment=="DrugC",allocation$location=="ShelfC",allocation$live_basis=="from_count",
    allocation$live_per_unit==20,allocation$live_per_cm2==2,allocation$quantity==2L,
    passage$measurement$counts$live_cells==200,passage$measurement$instrument=="Counter",
    passage$measurement$concentration_unit=="cells/mL",passage$harvested==2L,
    passage$linked_plan$destinations[[2]]$label=="Plan B",intended$harvested==5L,
    is.null(intended$outputs[[1]]),intended$outputs[[2]]$quantity==6L,
    intended$outputs[[2]]$quantity_unit=="dish")
  opts <- all_on
  opts$storage <- opts$treatment <- FALSE
  stopifnot(!grepl("Shelf|Drug|Hidden|location|treatment",json(snapshot(opts,branch))))
  first <- find(snapshot(flags,transfer$children[[1]]$group_id),transfer)
  stopifnot(first$destinations[[1]]$live_basis=="target",first$destinations[[1]]$live_per_unit==1,
            first$suspension_id==passage$suspension_id)
  changed <- edit(transfer,"source_quantities",replacement_quantities=list(list(quantity=4L)))

  # Grouped edits at registration share the same exclusions as ordinary edits.
  birth <- save("register_group",label="Before",quantity=3L,cell_line_id=line,vessel_id=vessel,
                started_on=date,treatment="PrivateInitial")
  gid <- birth$entity_id
  entry <- function(record=birth) {
    g <- group_snapshot(db,record$entity_id)
    target <- edit_target(db,record$event_id,g)
    target["detail"] <- list(read_detail(db,record$event_id))
    list(group=g,event_id=record$event_id,target=target,version=change_version(db))
  }
  ctx <- list(channel="shiny",client="Entry edit test")
  commit_edit(db,entry(),list(birth=list(initial_treatment="PrivateNew"),
                             reason="PrivateReason",editor="PrivateEditor"),ctx)
  update <- list(group_label="After",culture_start="2026-05-31",seed_live_per_unit=16,
                 vessel_id=save("register_vessel",name="Alternate",unit="dish")$entity_id,
                 cell_line_id=save("register_cell_line",name="Alternate")$entity_id)
  commit_edit(db,entry(),list(birth=update),ctx)
  edits <- function(rows) Filter(function(e) e$kind=="correct",rows)
  full <- snapshot(all_on,gid)
  initial <- Filter(function(e) e$field=="initial_treatment",edits(full))
  stopifnot(length(initial)==1L,initial[[1]]$previous=="PrivateInitial",
            initial[[1]]$replacement=="PrivateNew",initial[[1]]$reason=="PrivateReason",
            find(full,birth)$treatment=="PrivateNew")
  restricted <- snapshot(opts,gid)
  stopifnot(!grepl("Private|initial_treatment",json(restricted)),
            setequal(vapply(edits(restricted),`[[`,"","field"),names(update)))
  ordinary <- export_snapshot(db,gid)
  current <- ordinary$groups[[1]]
  stopifnot(!length(edits(ordinary$records)),current$label=="After",
            current$started_on=="2026-05-31",current$vessel_id==update$vessel_id,
            current$cell_line_id==update$cell_line_id,
            find(ordinary$records,birth)$seed_live_per_unit==16)
  without_amount <- save("passage",group_id=gid,occurred_at=date,harvested=1L,
                         outputs=list(list(label="Blank",vessel_id=vessel,quantity=1L,mode="ratio")))
  row <- find(snapshot(flags,without_amount$children[[1]]$group_id),without_amount)$destinations[[1]]
  stopifnot(row$mode=="ratio",is.null(row$dose),is.null(row$live_basis))

  # A partial reading stays a concentration, independent of the vial label.
  external <- save("thaw",label="Outside",cell_line_id=line,vessel_id=vessel,quantity=1L,vials=2L,
                   occurred_at=date,cells_per_vial=100,count_mode="total",concentration=7,uncorrected_dilution=2)
  row <- find(snapshot(flags,external$entity_id),external)
  stopifnot(isTRUE(row$cells_per_vial==100),row$vials==2L,identical(row$measurement$count_mode,"total"),
    identical(row$measurement$concentration_unit,"cells/mL"),isTRUE(row$measurement$counts$total_cells_ml==14),
    is.null(row$measurement$counts$total_cells),is.null(row$measurement$counts$live_cells_ml))
  commit_edit(db,entry(external),list(birth=list(cells_per_vial=0),measurement=NULL),ctx)
  current <- snapshot(flags,external$entity_id)
  revised <- find(current,external)
  changes <- edits(snapshot(all_on,external$entity_id))
  names(changes) <- vapply(changes,`[[`,"","field")
  stopifnot(!length(edits(current)),isTRUE(revised$cells_per_vial==0),is.null(revised$measurement),
    isTRUE(changes$cells_per_vial$previous==100),isTRUE(changes$cells_per_vial$replacement==0),
    isTRUE(changes$measurement$previous$concentration==7),"replacement" %in% names(changes$measurement),
    is.null(changes$measurement$replacement))

  # Editing the measured suspension preserves both the vial contents and the later thaw.
  commit_edit(db,entry(lot),list(measurement=list(count_mode="total",concentration=15,volume_ml=2)),ctx)
  rows <- snapshot(all_on)
  revised <- find(rows,lot)
  corrected <- Filter(function(e) e$target_event_id==lot$event_id && e$field=="measurement",edits(rows))
  stopifnot(length(corrected)==1L,isTRUE(corrected[[1]]$previous$concentration==28),
    isTRUE(corrected[[1]]$replacement$concentration==15),isTRUE(revised$measurement$counts$total_cells==30),
    is.null(revised$measurement$counts$live_cells),isTRUE(revised$wells_per_vial==0.5),
    identical(find(rows,thaw)$measurement,thawed$measurement))

  # A draw follows the stock ID even after the original label is reused or
  # the corrected label is cleared. Its stored description stays untouched.
  event("freeze",quantity=1L,vials=1L,label="OldLot")
  draw <- function(group) find(call("get_culture_history",group_id=group)$events,thaw)$details
  stopifnot(draw(root)$changes$stock_label=="NewLot",draw(thaw$entity_id)$changes$stock_label=="NewLot")
  edit(lot,"stock_label",clear_value=TRUE)
  stopifnot(is.null(draw(thaw$entity_id)$changes$stock_label),
            is.null(find(snapshot(),thaw)$stock_label),
            read_detail(db,thaw$event_id)$changes$stock_label=="OldLot")
  commit_void(db,preview_void(db,thaw$event_id))
  archived <- find(group_history(db,root)$events,thaw)
  withdrawn <- call("search_records",domain="voids",ids=list(thaw$event_id),fields=list("viability_pct"))
  stopifnot(!is.null(archived$voided),archived$details$changes$stock_label=="OldLot",
            identical(withdrawn$records,list(list(viability_pct=NULL))))

  execute(db,"PRAGMA query_only=ON")
  boundary <- snapshot(all_on,branch)
  adjusted <- find(boundary,transfer)
  before <- find(boundary,changed)
  stopifnot(!length(adjusted$sources),adjusted$harvested==4,adjusted$destinations[[1]]$live_per_unit==10,
    !length(before$previous),before$previous_harvested==2,before$replacement_harvested==4)
  cat("PASS: export field choices, latest values, correction visibility, linked plans and scoped transfers.\n")
}
test_export_fields()
