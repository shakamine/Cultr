source("src/load.R")

test_suspension_readings <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Observation checks")
  call <- function(tool,...) dispatch_tool(db,tool,object(...),ctx)
  save <- function(kind,...) {
    draft <- call("preview_operation",operation=list(kind=kind,...))
    call("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  reject <- function(action) {
    result <- tryCatch(force(action),cultr_error=identity)
    stopifnot(inherits(result,"cultr_error"),result$code=="VALIDATION_ERROR")
  }
  line <- save("register_cell_line",name="Example")$entity_id
  flask <- save("register_vessel",name="Test",unit="flask",area_cm2=25)$entity_id
  day <- "2026-10-02"
  register <- function(label,...) save("register_group",cell_line_id=line,vessel_id=flask,
    quantity=4L,started_on=day,seed_live_per_unit=20,label=label,...)
  reg <- register("Floating",culture_mode="suspension",volume_per_vessel_ml=5)
  id <- reg$entity_id
  other <- register("Attached")$entity_id
  edit <- function(event,field,...) save("correct",group_id=id,event_id=event,field=field,...)
  enter <- function(kind,...) save(kind,group_id=id,occurred_at=day,...)
  current <- function() list_cultures(db,list(group_id=id))$cultures[[1]]
  reject(enter("observe",confluence_pct=0))
  reject(enter("observe",live_cells_ml=1,confluence_pct=2))
  reject(enter("observe",live_cells_ml=-1))
  reject(enter("observe",live_cells_ml=1,viability_pct=-1))
  reject(enter("observe",live_cells_ml=1,viability_pct=100.1))
  reject(enter("feed",viability_pct=80))
  reject(enter("treat",treatment="Example",viability_pct=80))
  reject(enter("feed",volume_per_vessel_ml=5))
  reject(enter("observe",live_cells_ml=1,volume_per_vessel_ml=0))
  reject(save("observe",group_id=other,occurred_at=day,live_cells_ml=0))
  reject(save("observe",group_id=other,occurred_at=day,confluence_pct=25,viability_pct=80))
  save("observe",group_id=other,occurred_at=day,confluence_pct=0)
  first <- enter("treat",treatment="Example",live_cells_ml=1250,volume_per_vessel_ml=2,
                 viability_pct=100,note="Primary",value_basis="measured")$observation_event_id
  viability <- function(event) read_history_record(db,event)$viability_pct
  stopifnot(isTRUE(viability(first)==100))
  reject(edit(first,"viability_pct",replacement_pct=101))
  edit(first,"viability_pct",replacement_pct=92.5)
  stopifnot(identical(viability(first),92.5),current()$last_total_live_cells==10000,current()$observation_volume_ml==2)
  reject(edit(first,"confluence_pct",replacement_pct=12))
  reject(edit(first,"live_cells_ml",clear_value=TRUE))
  edit(first,"volume_per_vessel_ml",clear_value=TRUE)
  stopifnot(is.null(current()$last_total_live_cells),is.null(current()$observation_volume_ml))
  edit(first,"volume_per_vessel_ml",replacement_volume_ml=3)
  edit(first,"live_cells_ml",replacement_value=0)
  stopifnot(identical(as.numeric(current()$last_total_live_cells),0))
  edit(first,"live_cells_ml",replacement_value=250)
  edit(reg$event_id,"volume_per_vessel_ml",replacement_volume_ml=7)
  stopifnot(current()$observation_volume_ml==3,current()$volume_per_vessel_ml==7)
  enter("end",quantity=1L)
  stopifnot(current()$last_total_live_cells==3000,current()$quantity==3L)
  edit(reg$event_id,"quantity",replacement_quantity=5L)
  stopifnot(current()$last_total_live_cells==3750,current()$quantity==4L)

  # Compare, file export, search and the model's read tools must agree.
  find <- function(rows) rows[[match(first,vapply(rows,`[[`,"","id"))]]
  fields <- list("id","confluence_pct","live_cells_ml","volume_per_vessel_ml","total_live_cells","viability_pct")
  args <- list(domain="events",kind="observe",group_id=id,fields=fields)
  chart <- compare_data(db,id,"UTC")
  file <- export_snapshot(db,id)
  series <- chart$groups[[match(id,vapply(chart$groups,`[[`,"","id"))]]
  stopifnot(!length(series$density),isTRUE(series$suspension_seed$live_cells_ml==20/7))
  model <- ai_tool_result(db,"search_records",args)
  readings <- list(group_history(db,id)$events,file$records,search_records(db,args)$records,decode(model$content)$records)
  for (rows in readings) stopifnot(identical(find(rows)$viability_pct,92.5))
  for (rows in c(list(chart$events),readings)) {
    r <- find(rows)
    stopifnot(is.null(r$confluence_pct),r$live_cells_ml==250,r$volume_per_vessel_ml==3,
              r$total_live_cells==3750,is.null(r$note))
  }
  # Entries made before viability was available have no event details.
  missing <- enter("observe",live_cells_ml=0)$event_id
  stopifnot(is.null(viability(missing)),is.null(current()$last_total_live_cells))
  edit(missing,"viability_pct",replacement_pct=0)
  stopifnot(isTRUE(viability(missing)==0),is.null(current()$last_total_live_cells))
  edit(missing,"viability_pct",clear_value=TRUE)
  stopifnot(is.null(viability(missing)))
  save("void",group_id=id,event_id=missing)
  stopifnot(current()$last_total_live_cells==3750)
  # The group filter follows its corrected mode even when past readings have different units.
  edit(reg$event_id,"culture_mode",replacement_text="adherent")
  stopifnot(!length(call("list_cultures",culture_mode="suspension")$cultures))
  edit(reg$event_id,"culture_mode",replacement_text="suspension")
  stopifnot(identical(call("list_cultures",culture_mode="suspension",fields=list("id"))$cultures,list(list(id=id))))
  stopifnot(is.null(current()$observation_volume_ml),current()$last_total_live_cells==3750)

  # The same vessel reference can be used by both modes.
  output <- function(label,mode) list(label=label,vessel_id=flask,quantity=1L,
    mode="live_cells",dose=1000,culture_mode=mode)
  transfer <- enter("passage",harvested=1L,outputs=list(output("S","suspension"),output("A","adherent")))
  save("edit_vessel",reference_id=flask,unit="flask",name="Test",area_cm2=20)
  amounts <- read_detail(db,transfer$event_id)$changes$allocations
  stopifnot(is.null(amounts[[1]]$live_per_cm2),amounts[[2]]$live_per_cm2==50)
  density <- query(db,"SELECT live_per_cm2 FROM allocations ORDER BY rowid")$live_per_cm2
  stopifnot(identical(density,c(NA_real_,50)))

  # Entry order defines the mode boundary. Within it the latest dated
  # suspension reading sets the prefill, even behind a newer percentage.
  backfill <- register("Backfill")
  id <- backfill$entity_id
  save("observe",group_id=id,occurred_at="2026-10-10",confluence_pct=50)
  switch_mode <- function(mode) edit(backfill$event_id,"culture_mode",replacement_text=mode)
  switch_mode("suspension")
  edit(backfill$event_id,"volume_per_vessel_ml",replacement_volume_ml=6)
  previous <- save("observe",group_id=id,occurred_at="2026-10-09",live_cells_ml=100,volume_per_vessel_ml=3)
  stopifnot(current()$last_confluence_pct==50,current()$observation_volume_ml==3)
  edit(previous$event_id,"volume_per_vessel_ml",clear_value=TRUE)
  stopifnot(is.null(current()$observation_volume_ml))
  switch_mode("adherent")
  switch_mode("suspension")
  edit(backfill$event_id,"volume_per_vessel_ml",replacement_volume_ml=6)
  split <- save("split_group",group_id=id,occurred_at="2026-10-11",outputs=list(list(label="New",quantity=1L)))
  child <- split$children[[1]]$group_id
  stopifnot(current()$observation_volume_ml==6,
            list_cultures(db,list(group_id=child))$cultures[[1]]$observation_volume_ml==6)

  # Whole-valued JSON corrections must not coerce later fractional readings
  # to integer64 when one total is larger than a 32-bit integer.
  id <- register("Large",culture_mode="suspension")$entity_id
  large <- enter("observe",live_cells_ml=1)$event_id
  edit(large,"live_cells_ml",replacement_value=30000000)
  edit(large,"volume_per_vessel_ml",replacement_volume_ml=100)
  small <- enter("observe",live_cells_ml=3000.5,volume_per_vessel_ml=1.75,viability_pct=95.5)$event_id
  points <- compare_data(db,id,"UTC")$events
  names(points) <- vapply(points,`[[`,"","id")
  stopifnot(identical(points[[large]]$total_live_cells,12e9),
            identical(points[[small]]$total_live_cells,21003.5))

  # Void search reads the snapshots newest first, with the large integer first.
  save("void",group_id=id,event_id=small)
  save("void",group_id=id,event_id=large)
  voids <- call("search_records",domain="voids",group_id=id,fields=fields)$records
  stopifnot(identical(vapply(voids,`[[`,"","id"),c(large,small)),
            is.null(voids[[1]]$viability_pct),identical(voids[[2]]$viability_pct,95.5),
            identical(vapply(voids,`[[`,0,"total_live_cells"),c(12e9,21003.5)))
}
test_suspension_readings()
cat("PASS: suspension corrections, historical quantities, missing and zero readings, comparison and data access.\n")
