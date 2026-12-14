# Create an isolated, fictional display dataset using the current write paths.
source("scripts/library.R")
use_cultr_library()
source("src/load.R")

create_demo <- function(path) {
  if (any(file.exists(paste0(path,c("","-wal","-shm","-journal",".backups")))))
    stop("Choose a new demo path. Existing files will not be replaced.")
  if (!dir.exists(dirname(path))) dir.create(dirname(path),recursive=TRUE,mode="0700")
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  zone <- display_zone()
  today <- as.Date(Sys.time(),tz=zone)
  day <- function(offset) as.character(today+offset)
  at <- function(offset,hour) utc_now(as.POSIXct(sprintf("%s %02d:00:00",day(offset),hour),tz=zone))
  context <- list(channel="shiny",client="Cultr display demo")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),context)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),context)
  }
  line <- function(name) save("register_cell_line",name=name,source="Fictional demo")$entity_id
  vessel <- function(name,unit,...) save("register_vessel",name=name,unit=unit,...)$entity_id
  aster <- line("Aster")
  lumen <- line("Lumen")
  iris <- line("Iris")
  dish <- vessel("Display dish","dish",area_cm2=10,area_source="Fictional demo")
  plate <- vessel("Display plate","plate")
  flask <- vessel("Display flask","flask")
  group <- function(label,line,vessel,start,n,p)
    save("register_group",label=label,cell_line_id=line,vessel_id=vessel,started_on=day(start),
         quantity=n,passage=p,location=paste("Shelf",substr(label,1,1)))$entity_id
  event <- function(id,kind,when,...) save(kind,group_id=id,occurred_at=when,performed_by="Alex",...)
  observe <- function(id,when,pct) event(id,"observe",when,confluence_pct=pct)

  # Two related branches with a shared history and independent recent records.
  root <- group("A01",aster,dish,-12,3L,4L)
  observe(root,at(-10,10),33)
  observe(root,at(-8,14),72)
  branch <- event(root,"passage",at(-7,9),harvested=3L,outputs=list(
    list(label="A02",quantity=4L,vessel_id=dish,mode="live_cells",dose=1200),
    list(label="A03",quantity=3L,vessel_id=dish,mode="live_cells",dose=1600)))
  a2 <- branch$children[[1]]$group_id
  a3 <- branch$children[[2]]$group_id
  observe(a2,at(-5,11),24)
  observe(a3,at(-5,11),29)
  event(a2,"feed",at(-3,10),confluence_pct=48)
  event(a3,"treat",at(-3,11),treatment="Demo B",confluence_pct=54)
  a4 <- event(a2,"split_group",at(-2,14),outputs=list(list(label="A04",quantity=1L)))$children[[1]]$group_id

  # Two partial passages give Compare a second density point on each branch.
  # Only the original groups remain active in the demo inventory.
  partial <- function(id,when,label,count) {
    transfer <- event(id,"passage",when,harvested=1L,count_mode="live",volume_ml=1,concentration=count,
                      outputs=list(list(label=label,quantity=1L,vessel_id=dish,mode="ratio")))
    event(transfer$children[[1]]$group_id,"end",day(0),quantity=1L)
  }
  partial(a2,at(-2,15),"A05",3600)
  partial(a3,at(-1,9),"A06",5200)
  event(a4,"note",day(-1),note="See the shared history with A02.")
  observe(a3,at(-1,14),71)
  latest <- observe(a2,day(0),65)

  # A second family links the active and frozen inventories.
  l1 <- group("L01",lumen,flask,-16,2L,8L)
  observe(l1,day(-14),45)
  stock <- event(l1,"freeze",day(-11),quantity=2L,vials=4L,label="Lumen archive",storage_location="Box L")
  l2 <- save("thaw",stock_id=stock$stock_id,occurred_at=day(-6),vials=1L,
             label="L02",vessel_id=flask,quantity=2L)$entity_id
  observe(l2,day(-4),32)
  observe(l2,at(-1,9),57)
  l3 <- group("L03",lumen,flask,-5,1L,9L)
  observe(l3,day(-3),40)
  observe(l3,at(-1,15),62)
  i1 <- group("I01",iris,plate,-4,3L,2L)
  event(i1,"freeze",at(-2,9),quantity=1L,vials=2L)
  observe(i1,at(-2,13),36)
  event(i1,"note",day(0),note="Images filed under I01.")

  schedule <- function(name,...) plan_write(db,list(op="save",mode="new",name=name,rows=list(...)),zone)$ids
  item <- function(kind,id,offset,...) list(kind=kind,group_id=id,day=day(offset),...)
  ids <- schedule("Aster overview",item("observe",a2,0),item("observe",a3,0),
                  item("task",a4,1,title="Review shared history"),item("observe",a4,3))
  plan_write(db,list(op="link",id=ids[[1]],revision=plan_item(db,ids[[1]])$revision,event_id=latest$event_id),zone)
  schedule("Weekly review",item("observe",l2,1),item("observe",l3,1),
           item("task",i1,2,title="Check image labels"),item("task",l2,5,title="Compare L02 and L03"))
  backup_check(db)
  execute(db,"VACUUM INTO ?",path)
  message("Created ",normalizePath(path,winslash="/"))
}

args <- commandArgs(trailingOnly=TRUE)
if (length(args)>1L) stop("Usage: Rscript --vanilla scripts/demo.R [new-file.sqlite]")
create_demo(if (length(args)) args[[1]] else ".local/demo.sqlite")
