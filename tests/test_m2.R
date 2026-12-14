source("src/load.R")
path <- tempfile(fileext = ".sqlite")
db <- open_database(path)
ctx <- list(channel = "shiny", client = "M2 service test")
api <- function(tool, ...) dispatch_tool(db, tool, object(...), ctx)
preview <- function(kind, ...) api("preview_operation", operation = list(kind = kind, ...))
commit <- function(d, key = new_id(db)) api("commit_operation", draft_id = d$draft_id, request_id = key)
save <- function(kind, ...) commit(preview(kind, ...))
at <- "2026-12-03T15:00:00Z"
line <- save("register_cell_line", name = "Example line")$entity_id
dish <- save("register_vessel", name = "Example dish", unit = "dish")$entity_id
accession <- preview("register_group", label = "G01", cell_line_id = line, vessel_id = dish, quantity = 5L,
          started_at = "2026-12-01T15:00:00Z", passage = 3L)
g <- commit(accession,"accession")$entity_id
save("observe",group_id=g,occurred_at=at,scope="representative",sampled_quantity=1L,confluence_pct=60)
DBI::dbDisconnect(db)
db <- open_database(path)
stopifnot(commit(accession,"accession")$entity_id==g)
row <- function(label) Filter(function(x) x$label == label, api("list_cultures")$cultures)[[1]]
plate <- save("register_vessel", name = "Example plate", unit = "plate", area_cm2 = 2, area_source = "Fixture")$entity_id
refs <- api("get_reference_data")
stopifnot(identical(unlist(refs$quantity_units),c("dish","plate","flask")),
          setequal(vapply(refs$vessels, `[[`, "", "id"),c(dish,plate)),
          setequal(vapply(plan_snapshot(db,"UTC")$vessels, `[[`, "", "id"),c(dish,plate)))
save("register_group",label="Plate group",cell_line_id=line,vessel_id=plate,quantity=2L)
stopifnot(row("Plate group")$quantity_unit=="plate",row("Plate group")$quantity==2L)
ep <- row("G01")$episode_id
dest <- list(label = "Child plates", vessel_id = plate, quantity = 3L, mode = "ratio", dose = 10)
more <- modifyList(dest,list(label="Second plate",quantity=1L,mode="live_cells",dose=6e5))
d <- preview("passage", group_id = g, harvested = 1L, occurred_at = at, volume_ml = 5,
             count_mode = "live", concentration = 1.2e6, viability_pct = 80, outputs = list(dest,more))
a <- d$changes$allocations[[1]]
stopifnot(a$unit == "plate", a$ml_per_unit == 0.5, a$live_per_unit == 6e5, a$live_per_cm2 == 3e5)
r <- commit(d, "passage-1")
stopifnot(identical(json(r), json(commit(d,"passage-1"))), row("G01")$quantity == 4,
          row("Child plates")$quantity == 3, row("Child plates")$passage == 4, row("Child plates")$episode_id != ep)
split <- save("split_group", group_id = g, occurred_at = at, outputs = list(list(label="G02",quantity=2L),list(label="G03",quantity=2L)))
stopifnot(row("G02")$episode_id == ep, row("G03")$started_at == "2026-12-01T15:00:00Z",
          row("G03")$quantity == 2, row("G02")$passage == 3, row("G02")$last_observed_at==at,
          row("G02")$last_observation_group_id==g,is.null(row("Child plates")$last_observed_at))
save("treat", group_id=row("G02")$id, occurred_at=at, treatment="Plasmid A")
save("treat", group_id=row("G03")$id, occurred_at=at, treatment="Plasmid B")
stopifnot(row("G02")$treatment=="Plasmid A", row("G03")$treatment=="Plasmid B")
save("split_group",group_id=row("G02")$id,occurred_at=at,outputs=list(list(label="Tracked dish",quantity=1L)))
stopifnot(row("Tracked dish")$quantity == 1, row("G02")$quantity == 1, row("Tracked dish")$episode_id == ep,
          row("Tracked dish")$last_observation_group_id==g,row("Tracked dish")$last_confluence_pct==60)
save("observe",group_id=row("Tracked dish")$id,occurred_at=at,scope="representative",confluence_pct=65)
stopifnot(query(db,"SELECT count(*) AS n FROM observations")$n == 2,
          row("Tracked dish")$last_confluence_pct==65,row("Tracked dish")$last_scope=="representative",
          row("G02")$last_confluence_pct==60)
later_feed <- save("feed",group_id=row("G02")$id,occurred_at=at,medium="After separation")
history <- function(group,...) api("get_culture_history",group_id=row(group)$id,...)$events
tracked <- history("Tracked dish")
ids <- function(events) vapply(events,function(event) event$id,"")
stopifnot(!anyDuplicated(ids(tracked)), !later_feed$event_id %in% ids(tracked),
  identical(ids(tracked),rev(ids(history("Tracked dish",order="desc")))),
  !is.unsorted(vapply(tracked,function(e) e$occurred_at,"")),
  !r$event_id %in% ids(tracked),
  identical(ids(tracked),c(ids(history("Tracked dish",limit=2L)),ids(history("Tracked dish",offset=2L)))),
  sum(vapply(tracked,function(e) e$kind=="observe",logical(1)))==2L,
  sum(vapply(tracked,function(e) e$kind=="split_group",logical(1)))==2L,
  any(vapply(tracked,function(e) e$kind=="observe" && e$history_group_id==g,logical(1))),
  identical(Filter(function(e) e$kind=="treat",tracked)[[1]]$details$changes$treatment,"Plasmid A"),
  length(Filter(function(e) e$kind=="treat",tracked))==1L,
  length(history("Child plates"))==1L)
stopifnot(next_group_label(db,"g00",c("G04","g05"))=="g06",
          next_group_label(db,"X0099")=="X0100", next_group_label(db,"H9",c("H10"))=="H11",
          next_group_label(db,"Sample",c("sample-1"))=="Sample-2")
stopifnot(d$changes$allocations[[2]]$ml_per_unit == 0.5)
DBI::dbDisconnect(db)
db <- open_database(path)
stopifnot(row("Second plate")$passage==4, nrow(query(db,"PRAGMA foreign_key_check"))==0,
          query(db,"PRAGMA integrity_check")[[1]]=="ok")
reject <- function(code, expr) {
  err <- tryCatch({force(expr);NULL},cultr_error=identity)
  stopifnot(inherits(err,"cultr_error"),err$code==code)
}
pool_parent <- function(label,n) save("register_group",label=label,cell_line_id=line,vessel_id=dish,quantity=n,passage=5L)$entity_id
p1 <- pool_parent("Pool A",3L)
p2 <- pool_parent("Pool B",2L)
outputs <- list(modifyList(dest,list(label="Pooled plates",quantity=6L)))
pool <- function() preview("passage",group_id=p1,harvested=3L,occurred_at=at,volume_ml=10,
  additional_pooled_sources=list(list(group_id=p2,harvested=2L)),count_mode="total",concentration=625000,viability_pct=80,
  consumed_ml=0.1, outputs=outputs)
first <- pool()
save("treat",group_id=p2,occurred_at=at,treatment="Fixture")
reject("CONFLICT",commit(first))
plan <- pool()
a <- plan$changes$allocations[[1]]
stopifnot(a$ml_per_unit==0.2,a$live_per_unit==1e5,isTRUE(all.equal(plan$changes$allocated_ml,1.2)))
outputs[[2]] <- modifyList(dest,list(label="Too much",quantity=44L))
reject("INSUFFICIENT_QUANTITY",pool())
before <- change_version(db)
execute(db,"CREATE TEMP TRIGGER interrupt_branch BEFORE INSERT ON allocations BEGIN SELECT RAISE(ABORT,'test failure'); END")
stopifnot(inherits(try(commit(plan,"pool-key"),silent=TRUE),"try-error"))
stopifnot(change_version(db)==before,row("Pool A")$quantity==3L,row("Pool B")$quantity==2L)
execute(db,"DROP TRIGGER interrupt_branch")
pooled <- commit(plan,"pool-key")
stopifnot(query(db,"SELECT COUNT(*) AS n FROM suspension_sources WHERE suspension_id=?",pooled$suspension_id)$n==2,
          query(db,"SELECT COUNT(*) AS n FROM group_relations WHERE event_id=?",pooled$event_id)$n==2)
missing <- new_id(db)
reject("VALIDATION_ERROR",preview("register_vessel",name="Invalid",unit="unknown"))
reject("VALIDATION_ERROR",preview("edit_vessel",reference_id=plate,name="Example plate",unit="unknown"))
reject("VALIDATION_ERROR",plan_amounts(db,"register_group",list(vessel_id=missing),0L))
reject("VALIDATION_ERROR",preview("register_group",label="Invalid",cell_line_id=line,vessel_id=missing,quantity=1L))
reject("VALIDATION_ERROR",preview("passage",group_id=row("G03")$id,harvested=1L,occurred_at=at,
  outputs=list(modifyList(dest,list(label="Invalid destination",vessel_id=missing)))))
reject("INSUFFICIENT_QUANTITY",preview("passage",group_id=row("Tracked dish")$id,harvested=2L,occurred_at=at,
  outputs=list(modifyList(dest,list(label="Excess source")))))
reject("VALIDATION_ERROR",preview("split_group",group_id=row("G03")$id,occurred_at=at,
  outputs=list(list(label="Too many",quantity=3L),list(label="More",quantity=1L))))
unknown <- preview("passage",group_id=row("Tracked dish")$id,harvested=1L,occurred_at=at,
  outputs=list(modifyList(dest,list(label="Uncounted"))))
stopifnot(length(unknown$warnings)>0,is.null(unknown$changes$allocations[[1]]$live_per_unit))
u <- commit(unknown)
stopifnot(query(db,"SELECT harvested FROM suspension_sources WHERE suspension_id=?",u$suspension_id)$harvested==1L)

# Label checks normalize surrounding Unicode space on new records.
parent <- pool_parent("Series 01\u3000",2L)
archived <- pool_parent("\u00a0Series 02\u3000",1L)
save("end",group_id=archived,occurred_at=at,quantity=1L)
stopifnot(group_label_status(db,"series 01")=="taken",group_label_status(db,"series 02")=="taken",
          next_group_label(db,"series 00")=="series 03")
for (label in c("series 01","series 02"))
  reject("CONFLICT",preview("register_group",label=label,cell_line_id=line,vessel_id=dish,quantity=1L))

reuse <- function(id,n) preview("passage",group_id=id,harvested=n,occurred_at=at,
  outputs=list(modifyList(dest,list(label="series 01",quantity=1L))))
reject("CONFLICT",reuse(parent,1L))
stopifnot(group_label_status(db,"series 01",parent)=="reusable")
child <- commit(reuse(parent,2L))$children[[1]]$group_id
stopifnot(group_snapshot(db,parent)$label=="Series 01",group_label_status(db,"series 01",child)=="reusable")
reject("CONFLICT",pool_parent(" SERIES 01\u3000",1L))

DBI::dbDisconnect(db)
cat("PASS: partial passage, plates, split, treatments, pooled records and restart.\n")
