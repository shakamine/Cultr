# Shiny resets and the command-line demo use the same fictional records.
create_demo <- function(path) {
  zone <- display_zone()
  today <- as.Date(Sys.time(),tz=zone)
  if (any(file.exists(paste0(path,c("","-wal","-shm","-journal",".backups")))))
    stop("Choose a new demo path. Existing files will not be replaced.")
  if (!dir.exists(dirname(path))) dir.create(dirname(path),recursive=TRUE,mode="0700")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  day <- function(offset) as.character(today+offset)
  at <- function(offset,hour) utc_now(as.POSIXct(sprintf("%s %02d:00:00",day(offset),hour),tz=zone))
  context <- list(channel="shiny",client="Cultr display demo")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),context)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),context)
  }
  line <- function(name) save("register_cell_line",name=name,source="Fictional demo")$entity_id
  vessel <- function(name,unit,...) save("register_vessel",name=name,unit=unit,...)$entity_id
  hek <- line("HEK999 (Demo)")
  cho <- line("CHO-X (Demo)")
  u9 <- line("U9OS (Demo)")
  dish <- vessel("Dish A","dish",area_cm2=10,area_source="Fictional demo")
  plate <- vessel("Plate B","plate")
  flask <- vessel("Flask C","flask")
  operator <- "shakamine"
  group <- function(label,line,vessel,start,n,p,...)
    save("register_group",label=label,cell_line_id=line,vessel_id=vessel,started_on=day(start),
         quantity=n,passage=p,location=paste("Shelf",substr(label,1,1)),performed_by=operator,...)$entity_id
  event <- function(id,kind,when,...) save(kind,group_id=id,occurred_at=when,performed_by=operator,...)
  observe <- function(id,when,pct) event(id,"observe",when,confluence_pct=pct)

  # Independent ended groups for the read-only comparison in the MCP guide.
  # H03 has no day 4 entry, so a missing value is distinct from a zero.
  ended_group <- function(label,start,readings) {
    id <- save("register_group",label=label,cell_line_id=hek,vessel_id=dish,quantity=2L,
               started_at=at(start,9),passage=5L,performed_by=operator)$entity_id
    for (i in seq_along(readings)) {
      if (!is.na(readings[i])) observe(id,at(start+2*i,9),readings[i])
    }
    event(id,"end",day(start+7),quantity=2L)
  }
  ended_group("H01",-42,c(25,53,76))
  ended_group("H02",-35,c(23,50,72))
  ended_group("H03",-21,c(27,NA,74))

  # Two related branches with a shared history and independent recent records.
  root <- group("H10",hek,dish,-12,3L,4L)
  observe(root,at(-10,10),33)
  observe(root,at(-8,14),72)
  branch <- event(root,"passage",at(-7,9),harvested=3L,outputs=list(
    list(label="H11",quantity=4L,vessel_id=dish,mode="live_cells",dose=1200),
    list(label="H12",quantity=3L,vessel_id=dish,mode="live_cells",dose=1600)))
  h11 <- branch$children[[1]]$group_id
  h12 <- branch$children[[2]]$group_id
  observe(h11,at(-5,9),24)
  observe(h12,at(-5,11),29)
  event(h11,"feed",at(-3,9),washed=TRUE,confluence_pct=48)
  event(h12,"treat",at(-3,11),treatment="Demo B",confluence_pct=54)
  h13 <- event(h11,"split_group",at(-2,14),outputs=list(list(label="H13",quantity=1L)))$children[[1]]$group_id

  # Two partial passages give Compare a second density point on each branch.
  partial <- function(id,when,label,count) {
    transfer <- event(id,"passage",when,harvested=1L,count_mode="live",volume_ml=1,concentration=count,
                      outputs=list(list(label=label,quantity=1L,vessel_id=dish,mode="ratio")))
    event(transfer$children[[1]]$group_id,"end",day(0),quantity=1L)
  }
  partial(h11,at(-2,15),"H14",3600)
  partial(h12,at(-1,9),"H15",5200)
  observe(h12,at(-1,14),71)
  event(h12,"end",day(0),quantity=2L)
  event(h13,"treat",at(-1,8),treatment="Demo A",ongoing=TRUE,confluence_pct=59)
  latest <- observe(h11,at(-1,9),65)

  # Two fictional suspension runs share a stock, with independent volumes.
  suspension <- function(id,when,count,...) event(id,"observe",when,live_cells_ml=count,value_basis="measured",...)
  c01 <- group("C01",cho,flask,-16,2L,8L,culture_mode="suspension",volume_per_vessel_ml=10,
               seed_live_per_unit=800000)
  suspension(c01,day(-15),120000,volume_per_vessel_ml=10)
  suspension(c01,day(-14),185000,volume_per_vessel_ml=10)
  suspension(c01,day(-12),390000,volume_per_vessel_ml=10)
  stock <- event(c01,"freeze",day(-11),quantity=2L,vials=4L,label="CHO-X (Demo) archive",storage_location="Box C")
  c02 <- save("thaw",stock_id=stock$stock_id,occurred_at=day(-6),vials=1L,
              count_mode="live",concentration=1000000,volume_ml=1,
              label="C02",vessel_id=flask,quantity=2L,volume_per_vessel_ml=8,performed_by=operator)$entity_id
  suspension(c02,day(-5),110000,volume_per_vessel_ml=8)
  suspension(c02,day(-4),173000)
  suspension(c02,at(-2,13),365000,volume_per_vessel_ml=8)
  u01 <- group("U01",u9,plate,-4,3L,2L)
  event(u01,"freeze",at(-2,9),quantity=1L,vials=2L)
  observe(u01,at(-2,11),36)
  event(u01,"note",day(0),note="Images filed under U01.")

  schedule <- function(name,...) plan_write(db,list(op="save",mode="new",name=name,rows=list(...)),zone)$ids
  item <- function(kind,id,offset,...) list(kind=kind,group_id=id,day=day(offset),...)
  ids <- schedule("HEK999 review",item("observe",h11,-1),item("observe",h13,0),
                  item("task",h11,1,title="Compare past logs"),item("observe",h13,3))
  plan_write(db,list(op="link",id=ids[[1]],revision=plan_item(db,ids[[1]])$revision,event_id=latest$event_id),zone)
  schedule("Weekly review",item("observe",c02,1),item("observe",u01,3),
           item("task",u01,2,title="Check image labels"),item("task",c02,7,title="Review stock history"),
           item("task",h13,9,title="Review timeline"),item("task",u01,10,title="File images"))
  backup_check(db)
  execute(db,"VACUUM INTO ?",path)
  invisible(today)
}
