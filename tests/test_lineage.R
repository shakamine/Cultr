source("src/load.R")
source("src/ui.R")

test_lineage <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  api <- function(tool, ...) dispatch_tool(db,tool,object(...),list(channel="shiny",client="Lineage test"))
  save <- function(kind, ...) {
    draft <- api("preview_operation",operation=list(kind=kind,...))
    api("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  at <- function(day) sprintf("2026-01-%02dT12:00:00Z",day)
  child <- function(x,i=1L) x$children[[i]]$group_id
  ids <- function(rows,key="id") vapply(rows,`[[`,"",key)
  # Two branches passaged on the same date must stay beside their own
  # descendants, even if an unrelated pooled family shares the window.
  same_day <- lapply(LETTERS[1:8],function(id) list(id=id,exit_position=at(20)))
  links <- Map(function(parent,child)
    list(parent_id=parent,child_id=child,source_position=at(12)),
    c("A","A","B","C","F","G"),c("B","C","D","E","H","H"),USE.NAMES=FALSE)
  stopifnot(identical(ids(ended_order(same_day,links)),c("A","B","D","C","E","F","G","H")))
  one <- function(rows,id) {
    found <- rows[ids(rows)==id]
    stopifnot(length(found)==1L)
    found[[1L]]
  }
  # A31. Both renderers must preserve the same group IDs, selection and
  # event owners. A shared ancestor has one node, even with multiple paths.
  render <- function(view,id,mode) {
    result <- lineage_view(view,id,"America/New_York",mode)
    find <- function(selector) htmltools::tagQuery(tags$div(result))$find(selector)$selectedTags()
    attrs <- function(tags,key) vapply(tags,function(tag) tag$attribs[[key]] %||% "","",USE.NAMES=FALSE)
    nodes <- find("button")
    nodes <- nodes[nzchar(attrs(nodes,"data-lineage-group"))]
    groups <- attrs(nodes,"data-lineage-group")
    passage <- find(if (mode=="tree") ".tree-passage" else ".lineage-passage")
    numbers <- vapply(passage,function(tag) tag$children[[1L]],"",USE.NAMES=FALSE)
    expected <- vapply(groups,function(key) one(view$groups,key)$passage %||% NA_integer_,0,USE.NAMES=FALSE)
    stopifnot(identical(numbers,ifelse(is.na(expected),"P?",paste0("P",expected))))
    stopifnot(!anyDuplicated(groups),setequal(groups,ids(view$groups)),
              identical(groups[attrs(nodes,"aria-current")=="true"],id),
              identical(attrs(find(".lineage-summary"),"data-selected-id"),id))
    focused <- one(view$groups,id)
    detail_ids <- c(focused$entry_event_id,focused$exit_event_id,
      ids(Filter(function(e) (e$group_id==id && e$kind %in% c("observe","feed","freeze")) ||
        id %in% e$freeze_sources,view$events)))
    edits <- find(".lineage-record button")
    edit_ids <- attrs(edits,"data-correct-id")
    stopifnot(!anyDuplicated(edit_ids),setequal(edit_ids,detail_ids),
              identical(attrs(find(".lineage-number button"),"data-passage-group"),id))
    for (i in seq_along(edits)) {
      linked <- one(view$events,edit_ids[i])$group_id!=id
      stopifnot(grepl(if (linked) "Edit linked record" else "Edit record",as.character(edits[[i]])))
    }
    for (kind in c("observe","feed")) {
      marker <- paste0('data-lineage-event="',kind,'"')
      marked <- vapply(nodes,function(node) grepl(marker,as.character(node),fixed=TRUE),TRUE)
      owners <- ids(Filter(function(e) e$kind==kind,view$events),"group_id")
      stopifnot(setequal(groups[marked],owners))
    }
    if (mode=="tree") {
      paths <- find("path")
      paths <- paths[nzchar(attrs(paths,"data-parent-id"))]
      stopifnot(length(find(".lineage-tree"))==1L,
                all(nzchar(attrs(paths,"d"))),!any(grepl("NaN|NA|Inf",attrs(paths,"d"))))
    } else {
      stopifnot(length(find(".lineage-plot"))==1L)
      paths <- find(".lineage-link")
    }
    parents <- attrs(paths,"data-parent-id")
    children <- attrs(paths,"data-child-id")
    stopifnot(length(paths)==length(view$edges))
    for (edge in view$edges) {
      link <- paths[parents==edge$parent_id & children==edge$child_id]
      kind <- if (edge$relation=="passage" && edge$pooled) "pool" else edge$relation
      stopifnot(length(link)==1L,kind %in% strsplit(attrs(link,"class")," ")[[1L]])
      if (edge$relation!="thaw") next
      node <- nodes[[match(edge$parent_id,groups)]]
      points <- htmltools::tagQuery(node)$find(if (mode=="tree") ".tree-stock" else ".lineage-point")$selectedTags()
      mark <- points[attrs(points,"data-stock-id")==edge$stock_id]
      stopifnot(length(mark)==1L,identical(attrs(mark,"data-lineage-event"),"freeze"),
        identical(attrs(link,"data-stock-id"),edge$stock_id),
        identical(one(view$stocks,edge$stock_id)$freeze_event_id,edge$source_event_id))
      if (mode=="timeline") stopifnot(grepl(attrs(mark,"style"),attrs(link,"style"),fixed=TRUE))
    }
    stopifnot(length(find(".lineage-key .pool"))==any(vapply(view$edges,function(e)
      e$relation=="passage" && e$pooled,TRUE)))
    as.character(result)
  }
  line <- save("register_cell_line",name="Test")$entity_id
  dish <- save("register_vessel",name="Example",unit="dish")$entity_id
  output <- function(label,n=1L) list(label=label,vessel_id=dish,quantity=n,mode="ratio",dose=10)
  reading <- function(id,day,pct) save("observe",group_id=id,occurred_at=at(day),
                                       scope="representative",confluence_pct=pct)
  root <- save("register_group",label="Root",quantity=7L,vessel_id=dish,cell_line_id=line,
               started_on="2026-01-01",passage=2L)$entity_id
  # Same-second events straddle both membership changes. Only the original
  # insertion order distinguishes eligible readings from later ones.
  early <- reading(root,3,40)
  medium <- save("feed",group_id=root,occurred_at=at(3),medium="Initial")
  save("treat",group_id=root,occurred_at=at(3),treatment="Fixture")
  sibling <- save("split_group",group_id=root,occurred_at=at(3),outputs=list(list(label="Other",quantity=1L)))
  split <- save("split_group",group_id=root,occurred_at=at(3),
                outputs=list(list(label="Left",quantity=3L),list(label="Right",quantity=2L)))
  left <- child(split)
  right <- child(split,2L)
  nested <- save("split_group",group_id=left,occurred_at=at(3),outputs=list(list(label="Tracked",quantity=1L)))
  tracked <- child(nested)
  late <- reading(root,3,90)
  late_feed <- save("feed",group_id=left,occurred_at=at(3),medium="After split")
  # Grid timestamps follow actual membership, even if a later feed is logged
  # in the same second as the transfer and the group has a newer observation.
  cards <- function() api("list_cultures")$cultures
  before <- cards()
  stopifnot(identical(one(before,tracked)$medium_at,at(3)),
            identical(one(before,tracked)$treatment_at,at(3)),
            identical(one(before,left)$medium,"After split"))
  save("correct",group_id=root,event_id=early$event_id,field="confluence_pct",replacement_pct=45)
  save("correct",group_id=root,event_id=medium$event_id,field="medium",replacement_text="Revised")
  save("correct",group_id=root,event_id=medium$event_id,field="occurred_at",replacement_at=at(2))
  save("correct",group_id=tracked,event_id=nested$event_id,field="passage",replacement_passage=5L)
  after <- cards()
  stopifnot(identical(one(after,root)$medium_at,at(2)),
            identical(one(after,right)$medium,"Revised"),
            identical(one(after,right)$medium_at,at(2)),
            identical(one(after,left)$medium_at,at(3)),
            identical(one(after,tracked)$medium,"Revised"),
            identical(one(after,tracked)$medium_at,at(2)),
            identical(one(after,tracked)$treatment_at,at(3)))

  # A27-A29. Switching overlays must leave the path and stored history intact.
  version <- change_version(db)
  history <- culture_history(db,list(group_id=tracked))
  base <- lineage_data(db,tracked)
  stopifnot(identical(ids(base$groups),c(root,left,tracked)),
            identical(ids(base$edges,"relation"),c("split","split")),
            setequal(ids(base$events,"kind"),c("register_group","split_group")),
            !sibling$event_id %in% ids(base$events),
            length(unique(ids(base$groups,"episode_id")))==1L,
            identical(one(base$groups,root)$started_on,"2026-01-01"),
            is.null(one(base$groups,root)$started_at),one(base$groups,root)$start_precision=="date",
            one(base$groups,left)$entry_quantity==3L,one(base$groups,left)$truncated,
            one(base$groups,left)$passage==2L,one(base$groups,tracked)$passage==5L)
  for (observe in c(FALSE,TRUE)) for (feed in c(FALSE,TRUE)) {
    view <- lineage_data(db,tracked,observe=observe,feed=feed)
    expected <- c(ids(base$events),if(observe) early$event_id,if(feed) medium$event_id)
    stopifnot(identical(base$edges,view$edges),identical(base$groups,view$groups),
              !anyDuplicated(ids(view$events)),setequal(ids(view$events),expected))
    for (mode in c("timeline","tree")) render(view,tracked,mode)
    if (observe) {
      o <- one(view$events,early$event_id)
      stopifnot(o$group_id==root,o$confluence_pct==45,o$scope=="representative",is.null(o$sampled_quantity))
    }
    if (feed) {
      f <- one(view$events,medium$event_id)
      stopifnot(f$group_id==root,f$medium=="Revised",f$occurred_at==at(2))
    }
  }
  family <- lineage_data(db,tracked,"family",TRUE,TRUE)
  for (mode in c("timeline","tree")) {
    chart <- htmltools::tagQuery(tags$div(lineage_view(family,tracked,"UTC",mode)))
    highlighted <- chart$find(".is-ancestor")$selectedTags()
    attr_ids <- function(key) unlist(lapply(highlighted,function(tag) tag$attribs[[key]]))
    stopifnot(setequal(attr_ids("data-lineage-group"),c(root,left)),
              setequal(attr_ids("data-child-id"),c(left,tracked)))
  }
  stopifnot(setequal(ids(family$groups),c(root,child(sibling),left,right,tracked)),
            all(c(late$event_id,late_feed$event_id,sibling$event_id) %in% ids(family$events)),
            sum(ids(family$events)==early$event_id)==1L,identical(base,lineage_data(db,tracked)),
            identical(history,culture_history(db,list(group_id=tracked))),change_version(db)==version)

  # A30. The label is reused across two different episodes.
  reused <- child(save("passage",group_id=tracked,harvested=1L,occurred_at=at(4),
                       outputs=list(output("Tracked"))))
  stopifnot(is.null(one(cards(),reused)$treatment),one(cards(),reused)$treatment_count==0L)
  path <- lineage_data(db,reused)
  before <- one(path$groups,tracked)
  after <- one(path$groups,reused)
  stopifnot(identical(ids(path$groups),c(root,left,tracked,reused)),before$label==after$label,
            before$episode_id!=after$episode_id,before$passage==5L,after$passage==6L,
            before$status=="ended",before$exit_at==at(4),!before$truncated)
  render(path,reused,"tree")

  # Both pooled destinations share the original transfer. Their shared
  # ancestor, split and pre-split reading must each appear only once.
  pool <- save("passage",group_id=left,harvested=1L,occurred_at=at(5),
               additional_pooled_sources=list(list(group_id=right,harvested=1L)),outputs=list(output("First"),output("More",2L)))
  post_pool <- reading(right,6,80)
  added <- child(pool,2L)
  # Every source forks independently. Only the arms into the selected child light up.
  pooled <- lineage_data(db,added,"family")
  chart <- htmltools::tagQuery(tags$div(lineage_view(pooled,added,"UTC")))
  stopifnot(length(chart$find(".lineage-stem.pool")$selectedTags())==2L,
            length(chart$find(".lineage-link.pool.arm")$selectedTags())==4L,
            length(chart$find(".lineage-link.pool.arm.is-ancestor")$selectedTags())==2L)
  stopifnot(is.null(one(cards(),added)$treatment),one(cards(),added)$treatment_count==0L)
  path <- lineage_data(db,added,observe=TRUE,feed=TRUE)
  inputs <- Filter(function(e) e$child_id==added,path$edges)
  stopifnot(setequal(ids(path$groups),c(root,left,right,added)),!anyDuplicated(ids(path$groups)),
            setequal(ids(inputs,"parent_id"),c(left,right)),length(inputs)==2L,
            sum(ids(path$events)==early$event_id)==1L,sum(ids(path$events)==split$event_id)==1L,
            !post_pool$event_id %in% ids(path$events),late_feed$event_id %in% ids(path$events))
  for (e in inputs) stopifnot(e$pooled,e$kind=="passage",e$relation=="passage",
      e$source_event_id==pool$event_id,e$suspension_id==pool$suspension_id,e$source_at==at(5),
      e$occurred_at==at(5),one(path$groups,e$parent_id)$exit_at==at(5))

  # A thaw inherits the source only through freezing, even if it continues.
  frozen <- save("freeze",group_id=added,quantity=1L,vials=3L,occurred_at=at(8))
  post_freeze <- reading(added,9,75)
  thaw <- function(label) save("thaw",stock_id=frozen$stock_id,vials=1L,label=label,
                               quantity=1L,vessel_id=dish,occurred_at=at(10))$entity_id
  first <- thaw("First thaw")
  second <- thaw("Second thaw")
  external <- save("thaw",cell_line_id=line,vials=1L,label="External",vessel_id=dish,
                   quantity=1L,occurred_at=at(9))$entity_id
  path <- lineage_data(db,second,observe=TRUE)
  stock <- one(path$stocks,frozen$stock_id)
  edge <- Filter(function(e) e$child_id==second,path$edges)[[1L]]
  stopifnot(edge$relation=="thaw",edge$parent_id==added,edge$stock_id==stock$id,
            edge$source_at==at(8),edge$occurred_at==at(10),one(path$groups,added)$exit_at==at(8),
            stock$freeze_event_id==frozen$event_id,stock$remaining_vials==1L,
            !post_freeze$event_id %in% ids(path$events),!first %in% ids(path$groups))
  family <- lineage_data(db,second,"family",observe=TRUE)
  stopifnot(all(c(first,second,child(pool),reused) %in% ids(family$groups)),
            post_freeze$event_id %in% ids(family$events),!external %in% ids(family$groups))
  alone <- lineage_data(db,external,"family")
  stopifnot(identical(ids(alone$groups),external),!length(alone$edges),!length(alone$stocks),
            is.null(one(alone$groups,external)$passage))
  unknown <- save("register_group",label="Unknown",quantity=1L,vessel_id=dish,cell_line_id=line)$entity_id
  save("end",group_id=unknown,occurred_at=at(11),quantity=1L)
  ended <- lineage_data(db,unknown)
  g <- one(ended$groups,unknown)
  stopifnot(g$start_precision=="unknown",is.null(g$started_on),is.null(g$started_at),
            g$exit_at==at(11),"end" %in% ids(ended$events,"kind"))
  for (mode in c("timeline","tree")) {
    stopifnot(grepl("External thaw",render(alone,external,mode),fixed=TRUE),
              grepl("Episode start Unknown",render(ended,unknown,mode),fixed=TRUE),
              grepl("Pooled from",render(family,added,mode),fixed=TRUE),
              grepl("Unlabeled 2026-01-08 07:00",render(path,second,mode),fixed=TRUE),
              grepl("Episode start 2026-01-01",render(base,tracked,mode),fixed=TRUE))
  }

  # A pooled child can join a root and a descendant at different depths.
  other <- save("register_group",label="Separate",quantity=1L,vessel_id=dish,cell_line_id=line,
                started_on="2026-01-01",passage=2L)$entity_id
  joined <- child(save("passage",group_id=right,harvested=1L,occurred_at=at(12),
                       additional_pooled_sources=list(list(group_id=other,harvested=1L)),
                       outputs=list(output("Joined"))))
  uneven <- lineage_data(db,joined)
  stopifnot(setequal(ids(uneven$groups),c(root,right,other,joined)),length(uneven$edges)==3L)
  render(uneven,joined,"tree")
  # A pooled exit can be owned by a group outside the selected ancestry.
  source <- lineage_data(db,other)
  stopifnot(identical(ids(source$groups),other),one(source$events,one(source$groups,other)$exit_event_id)$group_id==right)
  render(source,other,"timeline")
  save("freeze",group_id=joined,quantity=1L,vials=1L,occurred_at=at(13))
  # The final freeze serves as both a marker and the group's exit.
  render(lineage_data(db,joined),joined,"tree")

  # A stock produced at passage has one event even for a pooled harvest.
  parent <- function(label,n) save("register_group",label=label,quantity=n,vessel_id=dish,
    cell_line_id=line,started_on="2026-01-01",passage=2L)$entity_id
  a <- parent("Input A",3L)
  b <- parent("Input B",1L)
  combined <- save("passage",group_id=a,occurred_at=at(14),harvested=1L,
    additional_pooled_sources=list(list(group_id=b,harvested=1L)),
    freeze=list(label="Joint stock",vials=2L),outputs=list(output("Seeded")))
  for (id in c(a,b)) {
    view <- lineage_data(db,id)
    stopifnot(identical(ids(view$groups),id),identical(ids(view$stocks),combined$stock_id),
      identical(one(view$events,combined$event_id)$group_id,a))
    for (mode in c("timeline","tree")) {
      html <- render(view,id,mode)
      stopifnot(grepl("Joint stock",html,fixed=TRUE),grepl('data-lineage-event="freeze"',html,fixed=TRUE))
    }
  }
  seeded <- child(combined)
  after <- reading(a,15,30)
  drawn <- save("thaw",stock_id=combined$stock_id,vials=1L,quantity=1L,vessel_id=dish,
    label="From joint stock",occurred_at=at(16))$entity_id
  path <- lineage_data(db,drawn,observe=TRUE)
  stopifnot(setequal(ids(path$groups),c(a,b,drawn)),length(path$edges)==2L,
    identical(ids(path$stocks),combined$stock_id),!after$event_id %in% ids(path$events),
    setequal(unlist(one(path$events,combined$event_id)$freeze_sources),c(a,b)),
    setequal(ids(lineage_data(db,drawn,"family")$groups),c(a,b,drawn,seeded)))
  for (e in path$edges) stopifnot(e$relation=="thaw",e$pooled,e$source_at==at(14),
    identical(e$source_event_id,combined$event_id),identical(e$suspension_id,combined$suspension_id))
  for (mode in c("timeline","tree")) {
    html <- render(path,drawn,mode)
    stopifnot(grepl("Pooled from",html,fixed=TRUE),grepl("via Joint stock",html,fixed=TRUE),
      !grepl("Seeded",html,fixed=TRUE),
      grepl("Frozen stock · Joint stock",render(lineage_data(db,seeded),seeded,mode),fixed=TRUE))
  }

  # Two vessels from one group are a single source for both Passage and Thaw.
  single <- save("passage",group_id=a,occurred_at=at(17),harvested=2L,
    freeze=list(label="Single stock",vials=1L),outputs=list(output("Single branch")))
  thawed <- save("thaw",stock_id=single$stock_id,vials=1L,quantity=1L,vessel_id=dish,
    label="From single stock",occurred_at=at(18))$entity_id
  branch <- lineage_data(db,child(single))
  path <- lineage_data(db,thawed)
  family <- lineage_data(db,thawed,"family")
  stopifnot(!branch$edges[[1]]$pooled,
    !export_snapshot(db,child(single),"ancestors")$links[[1]]$pooled,
    all(vapply(export_snapshot(db,seeded,"ancestors")$links,`[[`,TRUE,"pooled")),
    identical(ids(path$groups),c(a,thawed)),length(path$edges)==1L,
    !path$edges[[1]]$pooled,identical(path$edges[[1]]$stock_id,single$stock_id),
    setequal(ids(family$stocks),c(combined$stock_id,single$stock_id)),
    setequal(ids(family$groups),c(a,b,seeded,drawn,child(single),thawed)))
  for (mode in c("timeline","tree")) {
    html <- render(path,thawed,mode)
    stopifnot(grepl("via Single stock",html,fixed=TRUE),!grepl("Single branch",html,fixed=TRUE),
      !grepl("Pooled",html,fixed=TRUE),!grepl("Pooled",render(branch,child(single),mode),fixed=TRUE))
    render(family,thawed,mode)
  }
  cat("PASS: timeline and tree selection, scopes, event filters, corrections, pooled paths and stock links.\n")
}
test_lineage()
