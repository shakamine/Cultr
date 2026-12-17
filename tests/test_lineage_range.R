source("src/load.R")

test_lineage_range <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Lineage range test")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  ids <- function(rows,key="id") vapply(rows,`[[`,"",key)
  child <- function(x,i=1L) x$children[[i]]$group_id
  line <- save("register_cell_line",name="Fixture")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  register <- function(label,n) save("register_group",label=label,cell_line_id=line,vessel_id=dish,
    passage=2L,quantity=n,started_on="2026-01-01")
  draw <- function(stock,label,day) save("thaw",stock_id=stock$stock_id,label=label,quantity=1L,
    vials=1L,vessel_id=dish,occurred_at=day)

  # Without a Thaw, both scopes keep the full branch back to registration.
  root <- register("Registered",2L)
  split <- save("split_group",group_id=root$entity_id,occurred_at="2026-01-02",
    outputs=list(list(label="Separate",quantity=1L)))
  for (scope in c("ancestors","family"))
    stopifnot(identical(lineage_data(db,child(split),scope),
                        lineage_data(db,child(split),scope,since_thaw=TRUE)))

  source <- register("Source",1L)
  save("observe",group_id=source$entity_id,occurred_at="2026-01-01",confluence_pct=55)
  frozen <- save("freeze",group_id=source$entity_id,quantity=1L,vials=2L,
    label="First lot",occurred_at="2026-01-02")
  early <- draw(frozen,"Early","2026-01-03")
  feed <- save("feed",group_id=early$entity_id,occurred_at="2026-01-04",medium="Fresh")
  external <- save("thaw",cell_line_id=line,external_source="Outside",label="External",passage=2L,
    quantity=1L,vials=1L,vessel_id=dish,occurred_at="2026-01-05")
  late <- draw(frozen,"Late","2026-01-06")
  reading <- save("observe",group_id=late$entity_id,occurred_at="2026-01-07",confluence_pct=75)

  # Each contributor keeps its own start, including records before the latest Thaw.
  others <- c(external$entity_id,late$entity_id,child(split))
  output <- function(label) list(label=label,vessel_id=dish,quantity=1L,mode="ratio",dose=2)
  pool <- save("passage",group_id=early$entity_id,harvested=1L,occurred_at="2026-01-08",
    additional_pooled_sources=lapply(others,function(id) list(group_id=id,harvested=1L)),
    outputs=list(output("Pooled"),output("Sibling")),freeze=list(label="Pooled lot",vials=1L))
  recent <- draw(pool,"Recent","2026-01-09")
  full <- lineage_data(db,child(pool),"family")
  stopifnot(all(c(source$entity_id,recent$entity_id) %in% ids(full$groups)),
            "thaw" %in% ids(full$edges,"relation"))
  for (scope in c("ancestors","family")) {
    view <- lineage_data(db,child(pool),scope,observe=TRUE,feed=TRUE,since_thaw=TRUE)
    parents <- c(early$entity_id,others)
    targets <- c(child(pool),if (scope=="family") child(pool,2L))
    stopifnot(setequal(ids(view$groups),c(root$entity_id,parents,targets)),
      length(view$edges)==1L+length(parents)*length(targets),
      !"thaw" %in% ids(view$edges,"relation"),
      setequal(ids(view$events),c(root$event_id,split$event_id,early$event_id,feed$event_id,
        external$event_id,late$event_id,reading$event_id,pool$event_id)),
      identical(ids(view$stocks,"label"),c("First lot","Pooled lot")))
    for (target in targets) {
      links <- Filter(function(e) e$child_id==target,view$edges)
      stopifnot(setequal(ids(links,"parent_id"),parents))
    }
    arrival <- function(x) view$events[[match(x$event_id,ids(view$events))]]
    for (drawn in list(early,late))
      stopifnot(identical(arrival(drawn)$stock_id,frozen$stock_id),is.null(arrival(drawn)$external_source))
    stopifnot(is.null(arrival(external)$stock_id),identical(arrival(external)$external_source,"Outside"))
    plain <- lineage_data(db,child(pool),scope,since_thaw=TRUE)
    stopifnot(identical(plain$groups,view$groups),identical(plain$edges,view$edges),
      setequal(ids(plain$events),setdiff(ids(view$events),c(feed$event_id,reading$event_id))))

    # Thawing the pooled stock starts over, with no dangling links or older records.
    recent_view <- lineage_data(db,recent$entity_id,scope,since_thaw=TRUE)
    stopifnot(identical(ids(recent_view$groups),recent$entity_id),!length(recent_view$edges),
      identical(ids(recent_view$events),recent$event_id),identical(ids(recent_view$stocks),pool$stock_id))
  }
  cat("PASS: lineage range at managed and external Thaws, pooled branches and registration.\n")
}

test_lineage_range()
