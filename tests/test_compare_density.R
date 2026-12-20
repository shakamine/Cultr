source("src/load.R")

test_compare_density <- function() {
  zone <- "America/New_York"
  Sys.setenv(CULTR_TZ=zone)
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Compare density fixture")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",object(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",object(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="A",unit="dish",area_cm2=10)$entity_id
  other <- save("register_vessel",name="B",unit="plate",area_cm2=20)$entity_id
  missing <- save("register_vessel",name="C",unit="flask")$entity_id
  register <- function(label,type=vessel,...) save("register_group",label=label,quantity=6L,
    passage=1L,vessel_id=type,cell_line_id=line,...)
  output <- function(label,mode="ratio",...) list(label=label,mode=mode,quantity=2L,vessel_id=other,...)
  child <- function(x,i=1L) x$children[[i]]$group_id
  ids <- function(rows) vapply(rows,`[[`,"","id")
  group <- function(id) view$groups[[match(id,ids(view$groups))]]
  points <- function(id) group(id)$density
  start <- "2026-12-08T01:00:00Z"
  day <- "2026-12-09"
  when <- "2026-12-09T14:00:00Z"
  entry <- register("Root",started_at=start,seed_live_per_unit=100)
  root <- entry$entity_id
  zero <- register("Zero",started_on=day,seed_live_per_unit=0)$entity_id
  undated <- register("Undated",seed_live_per_unit=100)$entity_id
  no_area <- register("No area",missing,started_on=day,seed_live_per_unit=100)$entity_id
  reading <- save("observe",group_id=root,occurred_at=when,confluence_pct=10)
  transfer <- save("passage",group_id=root,occurred_at=day,harvested=2L,
    count_mode="live",concentration=1000,volume_ml=2,
    outputs=list(output("First","live_cells",dose=200),output("Second",dose=10)))
  first <- child(transfer)
  second <- child(transfer,2L)
  split <- function(id,label) child(save("split_group",group_id=id,occurred_at=day,
    outputs=list(list(label=label,quantity=1L))))
  sibling <- split(root,"Sibling")
  branch <- split(first,"Branch")
  version <- change_version(db)
  view <- compare_data(db,branch,zone)
  seed <- points(root)[[1]]
  end <- points(root)[[2]]
  target <- points(first)[[1]]
  counted <- points(second)[[1]]
  stopifnot(version==change_version(db),is.null(names(points(root))),length(points(root))==2L,
    seed$id==entry$event_id,seed$event_kind=="register_group",seed$kind=="seeding",
    seed$group_id==root,seed$basis=="recorded",seed$quantity==6L,seed$live_cells==600,
    seed$density==10,seed$occurred_at==start,seed$time_label=="2026-12-07 20:00",
    identical(points(sibling),list(seed)),identical(points(branch),list(target)),
    !transfer$event_id %in% ids(view$events),reading$event_id %in% group(root)$event_ids,
    end$id==transfer$event_id,end$kind=="passage",end$group_id==root,end$group_label=="Root",
    end$quantity==2L,end$live_cells==2000,end$density==100,end$unit=="dish",end$area_cm2==10,
    end$occurred_at==day,end$time_label==day,end$sort_at==when,target$sort_at==end$sort_at,
    target$id==end$id,counted$id==end$id,!anyDuplicated(c(end$key,target$key,counted$key)),
    target$group_id==root,target$group_label=="First",target$event_kind=="passage",
    target$kind=="seeding",target$basis=="target",target$unit=="plate",target$area_cm2==20,
    target$quantity==2L,target$live_cells==400,target$density==10,
    counted$group_label=="Second",counted$basis=="from_count",counted$density==5,
    points(zero)[[1]]$density==0,points(zero)[[1]]$time_label==day,
    points(zero)[[1]]$sort_at=="2026-12-09T05:00:00Z",
    identical(points(undated),list()),identical(points(no_area),list()))

  # Source corrections and reference edits affect the original point and all
  # its split histories. The separate destination uses its own vessel area.
  save("correct",group_id=root,event_id=transfer$event_id,field="source_quantities",
    replacement_quantities=list(list(quantity=1L)))
  save("edit_vessel",reference_id=vessel,name="A",unit="dish",area_cm2=40)
  view <- compare_data(db,root,zone)
  stopifnot(points(root)[[2]]$key==end$key,points(root)[[2]]$quantity==1L,
    points(root)[[2]]$density==50,points(sibling)[[1]]$density==2.5,
    points(second)[[1]]$density==10,identical(points(branch),list(target)))

  # Keep a known endpoint without a start. Missing counts, total-only records,
  # and pools cannot supply an individual source measurement.
  record <- function(id,label,...) save("passage",group_id=id,occurred_at=when,harvested=1L,
    outputs=list(output(label)),...)
  record(undated,"Total",count_mode="total",concentration=200,volume_ml=2)
  record(undated,"No volume",count_mode="live",concentration=200)
  record(undated,"Pool",count_mode="live",concentration=200,volume_ml=2,
    additional_pooled_sources=list(list(group_id=zero,harvested=1L)))
  record(no_area,"No source area",count_mode="live",concentration=200,volume_ml=2)
  latest <- record(undated,"Known",count_mode="live",concentration=200,volume_ml=2)
  view <- compare_data(db,undated,zone)
  stopifnot(length(points(undated))==1L,points(undated)[[1]]$id==latest$event_id,
    points(undated)[[1]]$density==10,points(undated)[[1]]$time_label=="2026-12-09 09:00",
    !length(points(child(latest))),!length(points(no_area)),length(points(zero))==1L)
  # The corrected measurement replaces the existing point, including zero.
  owner <- group_snapshot(db,undated)
  target <- edit_target(db,latest$event_id,owner)
  form <- list(kind="passage",event_id=latest$event_id,group=owner,target=target,
    destination_ids=child(latest),version=change_version(db))
  op <- target$detail$operation
  op$concentration <- 0
  commit_edit(db,form,list(branch=op,dest_ids=1L,fields=list()),ctx)
  view <- compare_data(db,undated,zone)
  stopifnot(identical(ids(points(undated)),latest$event_id),points(undated)[[1]]$density==0)
  commit_void(db,preview_void(db,latest$event_id))
  view <- compare_data(db,undated,zone)
  stopifnot(identical(points(undated),list()),!child(latest) %in% ids(view$groups))

  # The whole thaw measurement takes precedence over a label, including zero.
  # A total without viability cannot replace a live count.
  thaw <- function(label,type=other,...) save("thaw",label=label,cell_line_id=line,
    vessel_id=type,occurred_at=day,vials=2L,quantity=3L,...)
  measured <- thaw("Measured thaw",cells_per_vial=450,count_mode="total",
    concentration=1200,volume_ml=2,viability_pct=50)
  empty <- thaw("Zero thaw",cells_per_vial=450,count_mode="live",concentration=0,volume_ml=2)
  label <- thaw("Label",cells_per_vial=450,count_mode="total",concentration=1200,volume_ml=2)
  unknown <- thaw("Total only",count_mode="total",concentration=1200,volume_ml=2)
  missing_area <- thaw("Label without area",missing,cells_per_vial=450)
  part <- split(child(label),"Thaw split")
  view <- compare_data(db,part,zone)
  live <- points(child(measured))[[1]]
  estimate <- points(part)[[1]]
  stopifnot(group(child(measured))$initial==400,live$live_cells==1200,is.null(live$estimated_cells),
    live$basis=="thaw_measured",live$basis_label=="Measured at thaw",live$density==20,
    group(child(empty))$initial==0,points(child(empty))[[1]]$live_cells==0,
    points(child(empty))[[1]]$density==0,group(child(empty))$basis=="thaw_measured",
    is.null(group(child(unknown))$initial),is.null(group(child(unknown))$basis),!length(points(child(unknown))),
    group(child(missing_area))$initial==300,!length(points(child(missing_area))),
    group(part)$initial==300,group(part)$basis_label=="Vial label (estimate)",
    estimate$id==label$event_id,estimate$event_kind=="thaw",estimate$group_id==child(label),
    estimate$time_label==day,estimate$sort_at=="2026-12-09T05:00:00Z",
    estimate$basis=="vial_label",estimate$estimated_cells==900,is.null(estimate$live_cells),
    estimate$quantity==3L,estimate$density==15,identical(points(child(label)),list(estimate)))
  # The denominator follows the corrected entry quantity, even after a split.
  save("correct",group_id=child(label),event_id=label$event_id,field="vials",replacement_quantity=3L)
  save("correct",group_id=child(label),event_id=label$event_id,field="quantity",replacement_quantity=4L)
  view <- compare_data(db,part,zone)
  revised <- points(part)[[1]]
  stopifnot(group(part)$initial==337.5,identical(points(part),points(child(label))),
    revised$key==estimate$key,revised$estimated_cells==1350,revised$quantity==4L,revised$density==16.875)
  # Day 0 uses the original destination, not an observation or the collection volume.
  floating <- register("Floating",missing,started_on=day,seed_live_per_unit=150,
                       culture_mode="suspension",volume_per_vessel_ml=3)$entity_id
  same_day <- save("observe",group_id=floating,occurred_at=day,live_cells_ml=42,volume_per_vessel_ml=4)
  flasks <- save("passage",group_id=floating,occurred_at=day,harvested=1L,
    count_mode="live",concentration=1000,volume_ml=10,outputs=list(
      output("Per mL","live_cells_ml",dose=75,clear_volume_per_vessel_ml=TRUE),
      output("Per vessel","live_cells",dose=200,volume_per_vessel_ml=2),
      output("By ratio",dose=10,volume_per_vessel_ml=5),
      output("Missing volume","live_cells",dose=50,clear_volume_per_vessel_ml=TRUE)))
  divided <- split(child(flasks),"Shared target")
  counted_thaw <- thaw("Measured suspension",missing,culture_mode="suspension",volume_per_vessel_ml=2,
                       count_mode="live",concentration=120,volume_ml=2)
  vial <- thaw("Label only",missing,culture_mode="suspension",volume_per_vessel_ml=2,cells_per_vial=450)
  view <- compare_data(db,floating,zone)
  seed_ml <- function(id) group(id)$suspension_seed
  has_density <- function(id,value) isTRUE(seed_ml(id)$live_cells_ml==value)
  stopifnot(has_density(floating,50),same_day$event_id %in% group(floating)$event_ids,
    !length(points(floating)),is.null(seed_ml(root)),has_density(divided,75),
    identical(seed_ml(divided)$basis,"target"),identical(seed_ml(divided),seed_ml(child(flasks))),
    isTRUE(seed_ml(divided)$key!=seed_ml(child(flasks,2L))$key),
    has_density(child(flasks,2L),100),has_density(child(flasks,3L),200),
    is.null(seed_ml(child(flasks,4L))),has_density(child(counted_thaw),40),
    is.null(seed_ml(child(vial))))
  save("correct",group_id=floating,event_id=flasks$event_id,field="destinations",
    destination_changes=list(list(group_id=child(flasks,2L),volume_per_vessel_ml=4)))
  view <- compare_data(db,divided,zone)
  stopifnot(has_density(child(flasks,2L),50),has_density(divided,75))
  save("correct",group_id=floating,event_id=flasks$event_id,field="destinations",
    destination_changes=list(list(group_id=child(flasks),culture_mode="adherent",mode="live_cells",dose=150)))
  view <- compare_data(db,divided,zone)
  stopifnot(is.null(seed_ml(divided)),!length(points(divided)),points(child(flasks))[[1]]$density==7.5)
  cat("PASS: adherent and suspension seeding, thaw counts, splits, date precision, corrections and voids.\n")
}
test_compare_density()
