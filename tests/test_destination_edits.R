source("src/load.R")

test_destination_edits <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Destination edits")
  preview <- function(kind,...) dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
  commit <- function(draft,key=new_id(db))
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=key),ctx)
  save <- function(...) commit(preview(...))
  edit <- function(event,changes) preview("correct",group_id=event$entity_id,event_id=event$event_id,
                                         field="destinations",destination_changes=changes)
  child_ids <- function(rows) vapply(rows,`[[`,"","group_id")
  reject <- function(event,...,field) {
    err <- tryCatch(edit(event,list(...)),cultr_error=identity)
    stopifnot(inherits(err,"cultr_error"),identical(err$field,field))
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="First",unit="dish")$entity_id
  other <- save("register_vessel",name="Second",unit="plate")$entity_id
  parent <- save("register_group",label="Source",cell_line_id=line,vessel_id=vessel,
                 quantity=8L,medium="Original",location="Room A")$entity_id
  day <- "2026-01-02"
  split <- save("split_group",group_id=parent,occurred_at=day,
                outputs=list(list(label="A",quantity=1L),list(label="B",quantity=2L),list(label="C",quantity=1L)))
  ids <- child_ids(split$children)
  a <- ids[1]
  b <- ids[2]
  reject(split,list(group_id=parent,quantity=2L),field="group_id")
  reject(split,list(group_id=a,quantity=2L),list(group_id=a,remove=TRUE),field="group_id")
  reject(split,list(remove=TRUE),field="remove")
  reject(split,list(group_id=b,remove=TRUE,label="D"),field="remove")
  reject(split,list(group_id=b,remove=FALSE),field="remove")
  reject(split,list(group_id=a,mode="ratio"),field="destination_changes")
  reject(split,list(group_id=a,clear_medium=TRUE),field="destination_changes")
  reject(split,list(group_id=b,quantity=2L),field="destination_changes")
  reject(split,list(group_id=b),list(group_id=a,quantity=2L),field="destination_changes")
  reject(split,list(group_id=b,quantity=8L),field="outputs")
  reject(split,list(label="Missing quantity"),field="quantity")
  reject(split,list(label="D",quantity=1L,draft_id=new_id(db)),field="draft_id")

  # Patches can arrive out of order. Omitted siblings keep their original IDs.
  changes <- list(list(label="D",quantity=1L),list(group_id=b,quantity=3L),list(group_id=a,remove=TRUE))
  draft <- edit(split,changes)
  added <- child_ids(draft$changes$added)
  stopifnot(identical(child_ids(draft$changes$replacement),c(ids[2:3],added)),
            identical(child_ids(draft$changes$removed),a),is.null(draft$edit),
            group_snapshot(db,a)$label=="A",group_snapshot(db,b)$quantity==2L,
            !nrow(query(db,"SELECT 1 FROM culture_groups WHERE id=?",added)))
  receipt <- commit(draft,"split-correction")
  children <- read_detail(db,split$event_id)$children
  stopifnot(identical(receipt,commit(draft,"split-correction")),
            identical(child_ids(receipt$added),added),identical(child_ids(receipt$removed),a),
            identical(child_ids(children),c(ids[2:3],added)),
            group_snapshot(db,b)$quantity==3L,group_snapshot(db,b)$label=="B",
            group_snapshot(db,parent)$quantity==3L)

  # A note on a child can arrive after preview without changing the source.
  removal <- edit(split,list(list(group_id=b,remove=TRUE)))
  save("note",group_id=b,occurred_at=day,note="Later entry")
  err <- tryCatch(commit(removal),cultr_error=identity)
  stopifnot(inherits(err,"cultr_error"),err$code=="CONFLICT",
            identical(read_detail(db,split$event_id)$children,children),
            length(record_changes(db,split$event_id))==1L)
  reject(split,list(group_id=b,remove=TRUE),field="record")

  row <- function(label) list(label=label,vessel_id=vessel,quantity=1L,mode="ratio")
  passage <- save("passage",group_id=parent,occurred_at=day,harvested=1L,note="Original record",
    outputs=list(c(row("E"),list(dose=5,treatment="Initial")),row("F")))
  e <- passage$children[[1]]$group_id
  f <- passage$children[[2]]$group_id
  save("feed",group_id=parent,occurred_at=day,medium="Later")
  reject(passage,list(group_id=b,label="Foreign"),field="group_id")
  reject(passage,list(group_id=e,medium=""),field="medium")
  reject(passage,list(group_id=e,clear_location=FALSE),field="clear_location")
  reject(passage,list(group_id=e,mode="live_cells"),field="dose")
  reject(passage,list(group_id=e,clear_dose=TRUE,dose=2),field="destination_changes")
  reject(passage,c(row("G"),list(clear_treatment=TRUE)),field="destination_changes")
  reject(passage,list(group_id=e,remove=TRUE),list(group_id=f,remove=TRUE),field="outputs")
  reject(passage,list(group_id=e,label="F"),field="label")
  reject(passage,list(label="G",quantity=1L),field="vessel_id")

  # New rows inherit conditions at the original event. Existing rows only
  # change the values explicitly replaced or cleared.
  changes <- list(list(group_id=f,vessel_id=other,mode="live_cells",dose=1,medium="Edited"),
                  row("G"),list(group_id=e,label="Renamed",clear_medium=TRUE,
                    clear_location=TRUE,clear_treatment=TRUE,clear_dose=TRUE),
                  c(row("H"),list(clear_location=TRUE)))
  draft <- edit(passage,changes)
  added <- child_ids(draft$changes$added)
  stopifnot(length(added)==2L,!anyDuplicated(added),
            !any(added %in% child_ids(edit(passage,changes)$changes$added)))
  receipt <- commit(draft)
  detail <- read_detail(db,passage$event_id)
  stopifnot(identical(child_ids(receipt$added),added),identical(child_ids(detail$children),c(e,f,added)),
            identical(detail$operation$outputs[[1]],c(row("Renamed"),list(culture_mode="adherent"))),
            detail$operation$note=="Original record",group_snapshot(db,parent)$quantity==2L,
            group_snapshot(db,f)$medium=="Edited",group_snapshot(db,f)$location=="Room A",
            group_snapshot(db,f)$vessel_id==other,detail$operation$outputs[[2]]$mode=="live_cells",
            detail$operation$outputs[[2]]$dose==1L,group_snapshot(db,added[1])$medium=="Original",
            group_snapshot(db,added[1])$location=="Room A",is.null(group_snapshot(db,added[2])$location),
            !nrow(query(db,"PRAGMA foreign_key_check")))
  cat("PASS: destination patches preserve child IDs, omitted values and original conditions.\n")
}

test_destination_edits()
