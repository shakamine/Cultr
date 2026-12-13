source("src/load.R")
# Upgrade a populated M1 database, including an observation and its durable receipt.
first <- tempfile()
dir.create(first)
stopifnot(file.copy("migrations/001_initial.sql", first))
path <- tempfile(fileext = ".sqlite")
db <- open_database(path, first)
ctx <- list(channel = "shiny", client = "M2 service test")
api <- function(tool, ...) dispatch_tool(db, tool, object(...), ctx)
preview <- function(kind, ...) api("preview_operation", operation = list(kind = kind, ...))
commit <- function(d, key = new_id(db)) api("commit_operation", draft_id = d$draft_id, request_id = key)
save <- function(kind, ...) commit(preview(kind, ...))
at <- "2026-12-03T15:00:00Z"
line <- save("register_cell_line", name = "Example line")$entity_id
dish <- save("register_vessel", name = "Example dish", unit = "dish")$entity_id
# The legacy unit belongs to the old schema. Its historical count is not a plate count.
legacy <- new_id(db)
execute(db,"INSERT INTO vessels VALUES (?,?, 'well',2,'Fixture',?)",legacy,"Legacy wells",at)
accession <- preview("register_group", label = "G01", cell_line_id = line, vessel_id = dish, quantity = 5L,
          started_at = "2026-12-01T15:00:00Z", passage = 3L)
g <- commit(accession,"m1-accession")$entity_id
# Populate an M1 observation with the original physical schema.
ev <- new_id(db)
execute(db,"INSERT INTO events VALUES (?,?, 'observe',?,?, 'local_operator','shiny','M1 fixture',NULL,5,1,NULL,NULL)",ev,g,at,at)
execute(db,"INSERT INTO observations VALUES (?,60,'representative',1,'Visual','estimate')",ev)
execute(db,"UPDATE culture_groups SET revision=2 WHERE id=?",g)
execute(db,"INSERT INTO culture_groups SELECT ?,episode_id,'Legacy group',?,8,medium,treatment,location,status,revision
  FROM culture_groups WHERE id=?",new_id(db),legacy,g)
DBI::dbDisconnect(db)
db <- open_database(path)
stopifnot(commit(accession,"m1-accession")$entity_id==g)
row <- function(label) Filter(function(x) x$label == label, api("list_cultures")$cultures)[[1]]
old <- row("Legacy group")
stopifnot(old$quantity_unit=="well", old$quantity==8L)
plate <- save("register_vessel", name = "Example plate", unit = "plate", area_cm2 = 2, area_source = "Fixture")$entity_id
refs <- api("get_reference_data")
stopifnot(identical(unlist(refs$quantity_units),c("dish","plate","flask")),
          setequal(vapply(refs$vessels, `[[`, "", "id"),c(dish,plate)),
          setequal(vapply(plan_snapshot(db,"UTC")$vessels, `[[`, "", "id"),c(dish,plate)))
save("register_group",label="Plate group",cell_line_id=line,vessel_id=plate,quantity=2L)
stopifnot(row("Plate group")$quantity_unit=="plate",row("Plate group")$quantity==2L)
ep <- row("G01")$episode_id
dest <- list(label = "Child plates", vessel_id = plate, quantity = 3L, mode = "ratio", dose = 10)
d <- preview("passage", group_id = g, harvested = 1L, occurred_at = at, volume_ml = 5,
             count_mode = "live", concentration = 1.2e6, viability_pct = 80, outputs = list(dest))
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
stopifnot(query(db,"SELECT count(*) AS n FROM identified_units")$n == 0)
save("identify", group_id=row("G02")$id, occurred_at=at, label="Tracked dish")
stopifnot(row("Tracked dish")$quantity == 1, row("G02")$quantity == 1, row("Tracked dish")$episode_id == ep,
          row("Tracked dish")$last_observation_group_id==g,row("Tracked dish")$last_confluence_pct==60)
save("observe", group_id=row("Tracked dish")$id, occurred_at=at, scope="individual", method="Visual", confluence_pct=65)
stopifnot(query(db,"SELECT count(*) AS n FROM observations")$n == 2,
          row("Tracked dish")$last_confluence_pct==65,row("Tracked dish")$last_scope=="individual",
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
  sum(vapply(tracked,function(e) e$kind=="identify",logical(1)))==1L,
  sum(vapply(tracked,function(e) e$kind=="split_group",logical(1)))==1L,
  any(vapply(tracked,function(e) e$kind=="observe" && e$history_group_id==g,logical(1))),
  identical(Filter(function(e) e$kind=="treat",tracked)[[1]]$details$changes$treatment,"Plasmid A"),
  length(Filter(function(e) e$kind=="treat",tracked))==1L,
  length(history("Child plates"))==1L)
stopifnot(next_group_label(db,"g00",c("G04","g05"))=="g06",
          next_group_label(db,"X0099")=="X0100", next_group_label(db,"H9",c("H10"))=="H11",
          next_group_label(db,"Sample",c("sample-1"))=="Sample-2")
more <- modifyList(dest,list(label="Later plate",quantity=1L,mode="live_cells",dose=6e5))
extra <- preview("seed_more", suspension_id=r$suspension_id, occurred_at=at, outputs=list(more))
stopifnot(extra$changes$allocations[[1]]$ml_per_unit == 0.5)
commit(extra)
DBI::dbDisconnect(db)
db <- open_database(path)
stopifnot(row("Later plate")$passage==4, nrow(query(db,"PRAGMA foreign_key_check"))==0,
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
stopifnot(a$ml_per_unit==0.2, a$live_per_unit==1e5, isTRUE(all.equal(plan$changes$available_ml,8.7)))
before <- change_version(db)
execute(db,"CREATE TEMP TRIGGER interrupt_branch BEFORE INSERT ON allocations BEGIN SELECT RAISE(ABORT,'test failure'); END")
stopifnot(inherits(try(commit(plan,"pool-key"),silent=TRUE),"try-error"))
stopifnot(change_version(db)==before,row("Pool A")$quantity==3L,row("Pool B")$quantity==2L)
execute(db,"DROP TRIGGER interrupt_branch")
pooled <- commit(plan,"pool-key")
stopifnot(query(db,"SELECT COUNT(*) AS n FROM suspension_sources WHERE suspension_id=?",pooled$suspension_id)$n==2,
          query(db,"SELECT COUNT(*) AS n FROM group_relations WHERE event_id=?",pooled$event_id)$n==2)
again <- function(label,n=1L) preview("seed_more",suspension_id=pooled$suspension_id,occurred_at=at,
  outputs=list(modifyList(dest,list(label=label,quantity=n))))
reject("INSUFFICIENT_QUANTITY",again("Too much",44L))
reject("VALIDATION_ERROR",preview("register_vessel",name="Retired unit",unit="well"))
reject("VALIDATION_ERROR",preview("edit_vessel",reference_id=plate,name="Example plate",unit="well"))
reject("VALIDATION_ERROR",plan_amounts(db,"register_group",list(vessel_id=legacy),0L))
reject("VALIDATION_ERROR",preview("register_group",label="Invalid",cell_line_id=line,vessel_id=legacy,quantity=1L))
reject("VALIDATION_ERROR",preview("passage",group_id=row("G03")$id,harvested=1L,occurred_at=at,
  outputs=list(modifyList(dest,list(label="Retired destination",vessel_id=legacy)))))
pending <- again("Stale plate")
draw <- again("Fixed basis")
stopifnot(draw$changes$allocations[[1]]$ml_per_unit==0.2)
commit(draw)
reject("CONFLICT",commit(pending))
reject("INSUFFICIENT_QUANTITY",preview("passage",group_id=row("Tracked dish")$id,harvested=2L,occurred_at=at,
  outputs=list(modifyList(dest,list(label="Excess source")))))
reject("VALIDATION_ERROR",preview("split_group",group_id=row("G03")$id,occurred_at=at,
  outputs=list(list(label="Too many",quantity=3L),list(label="More",quantity=1L))))
unknown <- preview("passage",group_id=row("Tracked dish")$id,harvested=1L,occurred_at=at,
  outputs=list(modifyList(dest,list(label="Uncounted"))))
stopifnot(length(unknown$warnings)>0,is.null(unknown$changes$allocations[[1]]$live_per_unit))
known_unit <- row("Tracked dish")$unit_id
u <- commit(unknown)
stopifnot(query(db,"SELECT unit_id FROM suspension_sources WHERE suspension_id=?",u$suspension_id)$unit_id == known_unit)

# Older records may retain whitespace that is stripped from new inputs.
parent <- pool_parent("Series 01",2L)
archived <- pool_parent("Series 02",1L)
execute(db,"UPDATE culture_groups SET label=? WHERE id=?","Series 01\u3000",parent)
execute(db,"UPDATE culture_groups SET label=? WHERE id=?","\u00a0Series 02\u3000",archived)
save("end",group_id=archived,occurred_at=at,quantity=1L,disposition="ended")
stopifnot(group_label_status(db,"series 01")=="taken",group_label_status(db,"series 02")=="taken",
          next_group_label(db,"series 00")=="series 03")
for (label in c("series 01","series 02"))
  reject("CONFLICT",preview("register_group",label=label,cell_line_id=line,vessel_id=dish,quantity=1L))

reuse <- function(id,n) preview("passage",group_id=id,harvested=n,occurred_at=at,
  outputs=list(modifyList(dest,list(label="series 01",quantity=1L))))
reject("CONFLICT",reuse(parent,1L))
stopifnot(group_label_status(db,"series 01",parent)=="reusable")
child <- commit(reuse(parent,2L))$children[[1]]$group_id
stopifnot(group_snapshot(db,parent)$label=="Series 01\u3000",group_label_status(db,"series 01",child)=="reusable")

# Another active match blocks reuse even when the exact match is fully replaced.
other <- pool_parent("Other series",1L)
execute(db,"UPDATE culture_groups SET label=? WHERE id=?","Series 01\u3000",other)
stopifnot(group_label_status(db,"series 01",child)=="taken")
reject("CONFLICT",reuse(child,1L))

DBI::dbDisconnect(db)
cat("PASS: M1 migration, partial passage, plates, split, treatments, tracking, repeat allocation and restart.\n")
