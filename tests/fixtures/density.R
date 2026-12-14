# Start with the disposable G01 fixture, which has confluence but no density.
source("tests/fixtures/browser.R")

density_fixture <- function(path) {
  db <- open_database(path)
  on.exit(DBI::dbDisconnect(db))
  call <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="shiny",client="Density fixture"))
  save <- function(kind,...) {
    draft <- call("preview_operation",operation=list(kind=kind,...))
    call("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  line <- query(db,"SELECT id FROM cell_lines")$id
  vessel <- query(db,"SELECT id FROM vessels")$id
  # G02 has both endpoints. G03 has only a start, recorded in the same event
  # as G02's final reading. Their chart points must stay distinct.
  source_id <- save("register_group",label="G02",cell_line_id=line,vessel_id=vessel,
    quantity=1L,started_at="2026-12-02T15:00:00Z",seed_live_per_unit=1100)$entity_id
  save("passage",group_id=source_id,harvested=1L,occurred_at="2026-12-05T03:00:00Z",
    count_mode="live",concentration=2200,volume_ml=2,note="Stored reading",
    outputs=list(list(label="G03",quantity=1L,vessel_id=vessel,mode="live_cells",dose=2200)))

  # A timed split follows the start by 30 hours. The next entry on that
  # local date belongs to the new group and has no recorded time.
  parent <- save("register_group",label="G04",cell_line_id=line,vessel_id=vessel,
    quantity=2L,started_at="2026-12-01T14:00:00Z",seed_live_per_unit=1100)$entity_id
  split <- save("split_group",group_id=parent,occurred_at="2026-12-02T20:00:00Z",
    outputs=list(list(label="G05",quantity=1L)))
  save("passage",group_id=split$children[[1]]$group_id,occurred_at="2026-12-02",
    harvested=1L,count_mode="live",concentration=2200,volume_ml=2,
    outputs=list(list(label="G06",quantity=1L,vessel_id=vessel,mode="ratio")))
  invisible(NULL)
}

density_fixture(Sys.getenv("CULTR_DB"))
