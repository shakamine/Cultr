source("src/load.R")

test_archive <- function(path="") {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Archive test")
  add <- function(kind,...) {
    d <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=d$draft_id,request_id=new_id(db)),ctx)
  }
  a <- add("register_cell_line",name="Alpha (Demo)")$entity_id
  b <- add("register_cell_line",name="Beta (Demo)",clone="B4")$entity_id
  vessel <- add("register_vessel",name="Demo vessel",unit="dish")$entity_id
  register <- function(label,line=a) add("register_group",cell_line_id=line,label=label,vessel_id=vessel,
                                         quantity=1L,started_on="2026-11-01")$entity_id
  end <- function(id,day) add("end",group_id=id,occurred_at=day,quantity=1L)
  keep <- function(id,label) add("passage",group_id=id,occurred_at="2026-11-05",harvested=1L,
    outputs=list(list(label=label,vessel_id=vessel,quantity=1L,mode="ratio",dose=2)))$children[[1]]$group_id
  first <- register("H01")
  second <- keep(first,"H01")
  end(second,"2026-11-09")
  other <- register("B02",b)
  closed <- end(other,"2026-11-08T03:30Z")
  add("correct",group_id=other,event_id=closed$event_id,field="note",replacement_note="Added later")
  active <- register("H03")
  current <- keep(active,"H03")
  manual <- register("B04 [12345678]",b)
  end(manual,"2026-11-15")
  if (nzchar(path)) {
    stopifnot(!file.exists(path))
    execute(db,"VACUUM INTO ?",path)
    return(invisible(NULL))
  }

  zone <- "America/New_York"
  candidates <- function() archive_candidates(db,zone)
  commit <- function(rows,ids) commit_archive(db,rows,ids,"Test editor",zone)
  rejected <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  rows <- candidates()
  shared <- lapply(rows$reservations[rows$label %in% c("H01","H03")],decode)
  stopifnot(nrow(rows)==5L,manual %in% rows$id,!current %in% rows$id,
            length(shared)==3L,all(vapply(shared,function(x) length(x)==1L && x[[1]]$needed==2L,TRUE)),
            rows$ended[rows$id==other]=="2026-11-07",rows$ended[rows$id==first]=="2026-11-05")
  stopifnot(identical(archive_labels(c("A","a"),c("aabbccdd1","aabbccdd2"),"a [aabbccdd]"),
                      c("A [aabbccdd-2]","a [aabbccdd-3]")))
  rejected(commit(rows,c(first,current)))
  rejected(commit(rows,c(first,first)))
  # A later claim on a previewed name must invalidate the whole selection.
  register(rows$proposed[rows$id==other])
  rejected(commit(rows,c(first,other)))
  stopifnot(group_snapshot(db,first)$label=="H01")
  rows <- candidates()
  stopifnot(endsWith(rows$proposed[rows$id==other],"-2]"))
  version <- change_version(db)
  # Even a failure after the first rename must leave no partial changes.
  execute(db,"CREATE TEMP TRIGGER interrupt_archive BEFORE UPDATE OF label ON culture_groups
    WHEN OLD.label='B02' BEGIN SELECT RAISE(ABORT,'Simulated failure'); END")
  failure <- tryCatch(commit(rows,c(first,other)),error=conditionMessage)
  stopifnot(grepl("Simulated failure",failure),identical(rows,candidates()),
            change_version(db)==version,!nrow(query(db,"SELECT * FROM edit_batches")))
  execute(db,"DROP TRIGGER interrupt_archive")
  stopifnot(commit(rows,c(first,second,other,active))==4L,change_version(db)==version+1L)
  rejected(commit(rows,first))
  stopifnot(identical(candidates()$id,manual),group_label_status(db,"h01")=="available",
            group_label_status(db,"H03")=="taken",group_snapshot(db,current)$label=="H03")
  stopifnot(next_group_label(db,group_snapshot(db,first)$label)=="H02",
            next_group_label(db,group_snapshot(db,other)$label)=="B03",
            next_group_label(db,"B04 [12345678]")=="B04 [12345678]-1")
  stopifnot(nrow(query(db,"SELECT DISTINCT batch_id FROM edit_batches"))==1L,
            query(db,"SELECT count(*) AS n FROM events WHERE kind='correct' AND performed_by='Test editor'")$n==4L)
  ended <- list(status="ended")
  stopifnot(length(list_cultures(db,ended,show_archived=FALSE)$cultures)==1L,
            length(dispatch_tool(db,"list_cultures",ended,list(channel="mcp"))$cultures)==5L,
            length(list_cultures(db,list(status="ended",search="H01"))$cultures)==2L)
  register("H01")
  long <- strrep("Q",120L)
  last <- register(long)
  end(last,"2026-11-21")
  search <- list(status="ended",search=long)
  stopifnot(commit(candidates(),last)==1L,nchar(group_snapshot(db,last)$label)==120L,
            !length(list_cultures(db,search,show_archived=FALSE)$cultures),
            list_cultures(db,search,show_archived=TRUE)$cultures[[1]]$id==last,
            list_cultures(db,search)$cultures[[1]]$id==last,
            list_cultures(db,list(status="ended",search="B4"),show_archived=FALSE)$cultures[[1]]$id==manual)
  stopifnot(commit(candidates(),manual)==1L,!nrow(candidates()))
  cat("PASS: archive selection, local dates, labels, reservations, scope and change history.\n")
}

test_archive(if (Sys.getenv("CULTR_BROWSER_SCENARIO")=="archive") Sys.getenv("CULTR_DB") else "")
