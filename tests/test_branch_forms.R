source("src/load.R")
source("src/ui.R")

test_branch_forms <- function() {
  # Choose the display unit before rounding, keeping small positives distinct from zero.
  stopifnot(seed_volume(NULL,"dish")=="Unknown",seed_volume(0,"dish")=="0 μL / dish",
    seed_volume(0.000099,"plate")=="<0.1 μL / plate",seed_volume(0.0001,"plate")=="0.1 μL / plate",
    seed_volume(0.12346,"dish")=="123.5 μL / dish",seed_volume(0.9999,"dish")=="999.9 μL / dish",
    seed_volume(1,"flask")=="1 mL / flask",seed_volume(1.27,"flask")=="1.3 mL / flask")

  # Preview shows each target once. History keeps the requested dose and calculated columns.
  allocation <- function(mode,...) list(mode=mode,label="Example",unit="dish",vessel="Dish",quantity=1L,...)
  ratio <- allocation("ratio",dose=2,ml_per_unit=0.5)
  missing <- allocation("live_cells")
  area <- allocation("live_cells_cm2",dose=10,live_per_cm2=10,live_per_unit=100)
  suspension <- allocation("live_cells_ml",culture_mode="suspension",dose=20,volume_per_vessel_ml=5,live_per_unit=100)
  labels <- function(ui,selector) vapply(htmltools::tagQuery(div(ui))$find(selector)$selectedTags(),
    function(tag) tag$children[[1]],"",USE.NAMES=FALSE)
  card <- function(a) review_destination(a,3L,list(),"adherent")
  headings <- function(...) labels(branch_history("passage",list(allocations=list(...)),"UTC"),"th")
  stopifnot(identical(names(allocation_values(area)),c("dose","ml_per_unit","live_cells","live_cells_cm2")),
    identical(labels(card(ratio),"dt"),c("Split ratio","Volume to seed","Live cells","Live cells/cm²")),
    identical(labels(card(ratio),".flow-summary dd"),c("1:2","500 μL / dish")),
    identical(labels(card(missing),"dt"),c("Live cells","Live cells/cm²")),
    identical(labels(card(missing),".flow-summary dd"),"Unknown"),
    identical(labels(card(area),"dt"),c("Live cells/cm²","Live cells")),
    identical(labels(card(suspension),"dt"),c("Live cells/mL","Live cells")),
    identical(tail(headings(area),1),"Live cells/cm²"),identical(tail(headings(suspension),1),"Live cells/mL"),
    identical(headings(area,suspension),c("Destination","Quantity","Requested dose","Volume to seed",
      "Live cells","Live cell density")))

  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  call <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="shiny",client="Branch fixture"))
  draft <- function(...) call("preview_operation",operation=list(...))
  commit <- function(d) call("commit_operation",draft_id=d$draft_id,request_id=new_id(db))
  save <- function(...) commit(draft(...))
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  line <- save(kind="register_cell_line",name="Example")$entity_id
  vessel <- save(kind="register_vessel",name="Example",unit="dish")$entity_id
  register <- function(label,...) save(kind="register_group",label=label,cell_line_id=line,
    vessel_id=vessel,quantity=4L,passage=2L,...)$entity_id
  id <- register("A",medium="Original",location="Room 1")
  day <- "2026-12-11"
  save(kind="feed",group_id=id,occurred_at=day,medium="Current")
  source <- call("list_cultures")$cultures[[1]]
  register("a-1")
  scheduled <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="task",title="Review",planned_label="a-2"),
    list(kind="passage",group_id=id,destinations=list(list(planned_label="a-3"))))))
  checks <- function(labels,ended=TRUE) group_label_checks(db,"passage",seq_along(labels),
    labels,source$label,if (ended) list(source) else list(),stored_group_labels(db),
    planned_label_keys(db),reserved_plan_labels(db,id))
  first <- checks(c("",""))
  stopifnot(first[[1]]$suggestion=="A-4",first[[2]]$suggestion=="A-5",
    identical(first[[1]]$keep,list("A")),!length(checks("",FALSE)[[1]]$keep),
    checks("a",FALSE)[[1]]$conflict,!checks("a")[[1]]$conflict,
    !length(checks(c("A",""))[[2]]$keep),checks("a-2")[[1]]$conflict,
    !checks("a-3")[[1]]$conflict)
  html <- as.character(destination_editor(list(list(id=vessel,name="Example",unit="dish")),source))
  stopifnot(grepl('value="Current"',html),grepl('value="Room 1"',html),grepl('duplicate_output',html),
    !grepl('Physical label|value="500000"|value="10"',html),
    !grepl('split_mode|destination_tabs',as.character(split_inputs(source))))

  output <- function(label,mode="ratio",...) list(label=label,vessel_id=vessel,quantity=1L,mode=mode,...)
  passage <- function(...) draft(kind="passage",group_id=id,occurred_at=day,harvested=1L,
    volume_ml=10,outputs=list(...))
  reject(passage(output("a-2")))
  reject(passage(output("A-4",dose=0)))
  for (bad in list(output("B",dose=0),output("a-2"),output("B",location=strrep("X",121)))) {
    problem <- tryCatch(passage(output("A-4"),bad),cultr_error=identity)
    stopifnot(inherits(problem,"cultr_error"),problem$destination==2L,
              problem$field %in% c("dose","label","location"))
  }
  stopifnot(!is.null(passage(output("A-4",dose=0.5),output("A-5"))$changes$shortfall))
  stale <- passage(output("A-4"))
  plan_write(db,list(op="save",mode="new",rows=list(list(kind="feed",planned_label="a-4"))))
  reject(commit(stale))
  d <- passage(output("A-3"),output("B","live_cells"),output("C",dose=2,location="Room 2"))
  stopifnot(identical(missing_seeding_amounts(d$operation),c("A-3","B")),
    important_omission(d$operation)$title=="Missing seeding amount",
    is.null(d$changes$allocated_ml),
    d$changes$allocations[[3]]$ml_per_unit==5)
  fields <- list(list(field="note"),list(field="performed_by"))
  values <- list(branch=d$operation)
  stopifnot(is.null(edit_omission(values,fields)),
            !is.null(edit_omission(values,c(fields,list(list(field="destinations"))))))
  saved <- commit(d)
  stopifnot(group_snapshot(db,saved$children[[1]]$group_id)$medium=="Current",
    group_snapshot(db,saved$children[[1]]$group_id)$location=="Room 1",
    group_snapshot(db,saved$children[[3]]$group_id)$location=="Room 2",
    query(db,"SELECT count(*) AS n FROM allocations WHERE dose IS NULL")$n==2L,
    query(db,"SELECT parents FROM suspensions")$parents==1L)
  save(kind="correct",field="destination_quantities",group_id=id,event_id=saved$event_id,
    replacement_quantities=list(list(quantity=2L),list(quantity=1L),list(quantity=1L)))
  detail <- read_detail(db,saved$event_id)
  stopifnot(is.null(detail$changes$allocated_ml),
    detail$changes$allocations[[3]]$ml_per_unit==5)

  # A completed plan still displays its proposed name, but it cannot block
  # the actual group's next Keep. A pending follow-up reserves it again.
  child <- group_snapshot(db,saved$children[[1]]$group_id)
  keep <- function() draft(kind="passage",group_id=child$id,occurred_at=day,
    harvested=child$quantity,outputs=list(output(child$label)))
  action <- function() group_label_checks(db,"passage","dest_1_label","",child$label,
    list(child),stored_group_labels(db),planned_label_keys(db),reserved_plan_labels(db,child$id))[[1]]
  reject(keep())
  planned <- scheduled$ids[[2]]
  plan_write(db,list(op="link",id=planned,revision=plan_item(db,planned)$revision,event_id=saved$event_id))
  proposed <- plan_item(db,planned)$destinations[[1]]
  stopifnot(proposed$label=="a-3",identical(action()$keep,list("A-3")))
  task <- plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="task",title="Pending",planned_id=proposed$planned_id))))$ids[[1]]
  stopifnot(!length(action()$keep))
  reject(keep())
  plan_write(db,list(op="cancel",id=task,revision=1L))
  stopifnot(identical(action()$keep,list("A-3")))
  successor <- commit(keep())$children[[1]]
  stopifnot(successor$label=="A-3",successor$group_id!=child$id,
            plan_item(db,planned)$event_id==saved$event_id)

  # Clearing either prefilled field is independent of the other destinations.
  form <- list(kind="passage",group=source)
  input <- list(performed_mode="day",performed_day=as.Date(day),harvested=1L,
    dest_1_label="D",dest_1_vessel_id=vessel,dest_1_quantity=1L,dest_1_mode="ratio",
    dest_1_medium="",dest_1_location="  ",
    dest_2_label="E",dest_2_vessel_id=vessel,dest_2_quantity=1L,dest_2_mode="ratio",
    dest_2_medium="Current",dest_2_location="",
    dest_3_label="F",dest_3_vessel_id=vessel,dest_3_quantity=1L,dest_3_mode="ratio",
    dest_3_medium="",dest_3_location="Room 3")
  copied <- copy_destination(c(input,list(dest_2_cells=123,dest_2_ratio=4)),2L)
  stopifnot(is.null(copied$label),identical(copied$medium,"Current"),identical(copied$location,""),
            copied$mode=="ratio",copied$dose==4,copied$vessel_id==vessel,copied$quantity==1L)
  preview <- call("preview_operation",operation=form_operation(form,input,"UTC",1:3))
  check_conditions <- function(rows) stopifnot(
    is.null(rows[[1]]$medium),is.null(rows[[1]]$location),
    identical(rows[[2]]$medium,"Current"),is.null(rows[[2]]$location),
    is.null(rows[[3]]$medium),identical(rows[[3]]$location,"Room 3"))
  check_conditions(preview$changes$allocations)
  result <- commit(preview)
  check_conditions(lapply(result$children,function(child) group_snapshot(db,child$group_id)))
  record <- call("get_culture_history",group_id=result$children[[1]]$group_id)$events[[1]]$details
  check_conditions(record$operation$outputs)
  check_conditions(record$changes$allocations)
  form$target <- list(occurred_at=day)
  check_conditions(form_operation(form,input,"UTC",1:3)$outputs)
  # Service callers may still omit one field while explicitly clearing the other.
  mixed <- passage(output("G",medium=""),output("H",location=""))$changes$allocations
  stopifnot(is.null(mixed[[1]]$medium),identical(mixed[[1]]$location,"Room 1"),
    identical(mixed[[2]]$medium,"Current"),is.null(mixed[[2]]$location))
  cat("PASS: branch suggestions, plan reservations, destination amounts, cleared conditions and corrections.\n")
}
test_branch_forms()
