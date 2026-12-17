source("src/load.R")

test_split_location <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="mcp",client="Location corrections")
  preview <- function(kind,...) dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
  commit <- function(d) dispatch_tool(db,"commit_operation",list(draft_id=d$draft_id,request_id=new_id(db)),ctx)
  save <- function(...) commit(preview(...))
  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  day <- "2026-03-02"
  split <- function(id,label,n=1L) save("split_group",group_id=id,occurred_at=day,
    outputs=list(list(label=label,quantity=n)))$children[[1]]$group_id
  output <- function(label,n) list(label=label,vessel_id=vessel,quantity=n,mode="ratio")
  snapshot <- function(id) group_snapshot(db,id)
  revisions <- function(ids) vapply(ids,function(id) snapshot(id)$revision,0L)
  locations <- function(ids) lapply(ids,function(id) snapshot(id)$location)
  check <- function(impact,ids,before,after) {
    stopifnot(identical(vapply(impact,`[[`,"","group_id"),ids),
      all(vapply(impact,function(i) i$metric=="Culture location" &&
        identical(i$previous,before) && identical(i$replacement,after),TRUE)))
  }

  registration <- save("register_group",label="A",cell_line_id=line,vessel_id=vessel,
                       quantity=4L,location="Room A",medium="Original")
  root <- registration$entity_id
  first <- split(root,"B",3L)
  correct <- function() preview("correct",group_id=root,event_id=registration$event_id,
                                field="location",replacement_text="Room B")
  stale <- correct()
  nested <- split(first,"C")
  error <- tryCatch(commit(stale),cultr_error=identity)
  stopifnot(inherits(error,"cultr_error"),error$code=="CONFLICT")
  passage <- save("passage",group_id=first,occurred_at=day,harvested=1L,
                  outputs=list(output("D",3L),output("E",2L)))
  dest <- passage$children[[1]]$group_id
  sibling <- passage$children[[2]]$group_id
  child <- split(dest,"F",2L)
  grandchild <- split(child,"G")
  other <- split(sibling,"H")
  later <- save("passage",group_id=child,occurred_at=day,harvested=1L,
                outputs=list(output("I",1L)))$children[[1]]$group_id

  # The Shiny review and the public preview show the same inherited values.
  members <- c(root,first,nested)
  prior <- revisions(members)
  form <- function() {
    g <- snapshot(root)
    list(group=g,event_id=registration$event_id,version=change_version(db),
         target=edit_target(db,registration$event_id,g))
  }
  shiny <- list(channel="shiny",client="Location corrections")
  f <- form()
  values <- list(fields=list(list(field="location",replacement_text="Room B")))
  review <- review_edit(db,f,values)
  check(review$impact,members[-1],"Room A","Room B")
  stopifnot(review$required,identical(correct()$changes$impact,review$impact),
            identical(revisions(members),prior),identical(locations(members),rep(list("Room A"),3L)))
  saved <- commit_edit(db,f,values,shiny)
  stopifnot(identical(saved$impact,review$impact),identical(revisions(members),prior+1L),
            identical(locations(members),rep(list("Room B"),3L)),snapshot(first)$medium=="Original")

  # A single save can affect each Split child through several fields.
  prior <- revisions(members)
  values <- list(birth=list(initial_treatment="Recorded"),
                 fields=list(list(field="location",clear_value=TRUE),list(field="medium",replacement_text="New")))
  saved <- commit_edit(db,form(),values,shiny)
  stopifnot(length(saved$impact)==6L,identical(revisions(members),prior+1L),
            all(vapply(lapply(members,snapshot),function(g)
              is.null(g$location) && g$treatment=="Recorded" && g$medium=="New",TRUE)))

  # Clearing one destination reaches nested splits, including ended groups,
  # while a sibling and a later Passage keep their own recorded locations.
  branch <- c(dest,child,grandchild)
  prior <- revisions(branch)
  untouched <- lapply(c(other,later),snapshot)
  draft <- preview("correct",group_id=first,event_id=passage$event_id,field="destinations",
                   destination_changes=list(list(group_id=dest,clear_location=TRUE)))
  check(draft$changes$impact,branch[-1],"Room A",NULL)
  stopifnot(identical(revisions(branch),prior),identical(locations(branch),rep(list("Room A"),3L)))
  receipt <- commit(draft)
  stopifnot(identical(revisions(branch),prior+1L),all(vapply(locations(branch),is.null,TRUE)),
            identical(lapply(c(other,later),snapshot),untouched),snapshot(sibling)$location=="Room A",
            setequal(query(db,"SELECT group_id FROM correction_groups WHERE event_id=?",receipt$event_id)$group_id,
                     branch[-1]))

  thaw <- save("thaw",label="J",cell_line_id=line,vessel_id=vessel,quantity=2L,vials=1L,occurred_at=day)
  copy <- split(thaw$entity_id,"K")
  prior <- snapshot(copy)
  draft <- preview("correct",group_id=thaw$entity_id,event_id=thaw$event_id,field="location",replacement_text="Room C")
  check(draft$changes$impact,copy,NULL,"Room C")
  stopifnot(identical(snapshot(copy),prior))
  commit(draft)
  stopifnot(snapshot(copy)$revision==prior$revision+1L,snapshot(copy)$location=="Room C",
            read_detail(db,thaw$event_id)$operation$location=="Room C")
  cat("PASS: location corrections follow existing splits within the edited episode.\n")
}

test_split_location()
