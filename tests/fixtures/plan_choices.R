source("src/load.R")
source("tests/fixtures/record.R")

plan_choices_fixture <- function(path) {
  stopifnot(nzchar(path),!file.exists(path))
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Plan choices fixture")
  save <- function(...) record_fixture(db,ctx,...)$entity_id
  line <- save("register_cell_line",name="Example")
  vessel <- save("register_vessel",name="Fixture",unit="dish")
  today <- as.Date(Sys.time(),tz=display_zone())
  group <- function(label) save("register_group",label=label,cell_line_id=line,vessel_id=vessel,
                                quantity=5L,passage=3L,started_on=as.character(today-3L))
  rows <- lapply(c("G01","G02","G03"),function(label) {
    list(kind="passage",group_id=group(label),day=as.character(today),amounts=list(harvested=2L))
  })
  rows[[4]] <- list(kind="passage",day=as.character(today-1L))
  rows[[5]] <- list(kind="freeze",group_id=group("G04"),day=as.character(today-2L))
  rows[[6]] <- list(kind="freeze",group_id=rows[[1]]$group_id,day=as.character(today-2L))
  stock <- group("G05")
  for (n in 2:4) rows[[length(rows)+1L]] <- list(kind="freeze",group_id=stock,
    day=as.character(today-1L),amounts=list(quantity=n))
  plan_write(db,list(op="save",mode="new",name="Pooled",rows=rows))
  execute(db,"VACUUM INTO ?",path)
}

plan_choices_fixture(Sys.getenv("CULTR_BROWSER_FIXTURE"))
