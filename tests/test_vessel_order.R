source("src/load.R")

test_vessel_order <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  call <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="shiny",client="Vessel order test"))
  save <- function(kind,...) {
    draft <- call("preview_operation",operation=list(kind=kind,...))
    call("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  check <- function(...) {
    ids <- function(rows) vapply(rows,`[[`,"","id")
    planned <- plan_snapshot(db,"UTC")$vessels
    stopifnot(identical(ids(reference_vessels(db)),c(...)),identical(ids(planned),c(...)),
              identical(names(planned[[1]]),c("id","name","unit")),
              identical(ids(call("get_reference_data",limit=2L,offset=1L)$vessels),c(...)[2:3]))
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  plate <- save("register_vessel",name="Plate",unit="plate")$entity_id
  dish <- save("register_vessel",name="dish",unit="dish")$entity_id
  flask <- save("register_vessel",name="Flask",unit="flask")$entity_id
  check(dish,flask,plate)
  source <- save("register_group",label="A",cell_line_id=line,vessel_id=plate,quantity=3L,
                 started_on="2026-01-10")$entity_id
  check(plate,dish,flask)

  # Backdated work counts when entered. Neither inherited types nor edits to
  # Reference data represent a new choice.
  thaw <- save("thaw",label="B",cell_line_id=line,vessel_id=flask,quantity=1L,vials=1L,
               occurred_at="2026-01-02")
  save("split_group",group_id=source,occurred_at="2026-01-11",outputs=list(list(label="C",quantity=1L)))
  save("edit_vessel",reference_id=plate,name="Plate renamed",unit="plate")
  check(flask,plate,dish)

  # Destinations in one entry tie. Voiding the entry restores the previous order.
  dest <- function(label,id) list(label=label,vessel_id=id,quantity=1L,mode="ratio")
  passage <- save("passage",group_id=source,occurred_at="2026-01-12",harvested=1L,
                  outputs=list(dest("D",plate),dest("E",dish)))
  check(dish,plate,flask)
  commit_void(db,preview_void(db,passage$event_id))
  check(flask,plate,dish)
  commit_void(db,preview_void(db,thaw$event_id))
  check(plate,dish,flask)
}

test_vessel_order()
cat("PASS: Vessel choices follow recorded use across forms, plans and reference pages.\n")
