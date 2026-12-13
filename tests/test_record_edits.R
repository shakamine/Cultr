source("src/load.R")

test_record_edits <- function() {
  root <- tempfile()
  dir.create(root)
  on.exit(unlink(root,recursive=TRUE))
  old <- file.path(root,"schema4")
  dir.create(old)
  stopifnot(all(file.copy(list.files("migrations","^00[1234]_",full.names=TRUE),old)))
  file <- file.path(root,"edits.sqlite")
  db <- open_database(file,old)
  on.exit(DBI::dbDisconnect(db),add=TRUE,after=FALSE)
  call <- function(name,...) dispatch_tool(db,name,object(...),list(channel="mcp",client="Edit test"))
  draft <- function(kind,...) call("preview_operation",operation=list(kind=kind,...))
  save <- function(d,key=new_id(db)) call("commit_operation",draft_id=d$draft_id,request_id=key)
  reject <- function(expr) stopifnot(inherits(tryCatch(force(expr),cultr_error=identity),"cultr_error"))
  line <- save(draft("register_cell_line",name="Test line"))$entity_id
  dish <- save(draft("register_vessel",name="Test vessel",unit="dish"))$entity_id
  start <- "2026-12-01T12:00:00Z"
  at <- "2026-12-02T12:00:00Z"
  registration <- save(draft("register_group",label="Group A",cell_line_id=line,vessel_id=dish,quantity=5L,started_at=start))
  id <- registration$entity_id
  edit <- function(record,field,...) draft("correct",group_id=id,event_id=record$event_id,
    field=field,reason="Checked the source record",...)
  obs <- save(draft("observe",group_id=id,occurred_at=start,scope="representative",confluence_pct=60,method="Original"))
  save(edit(obs,"confluence_pct",replacement_pct=65))
  # Preserve an existing schema-4 stock through the table rebuild.
  stock_id <- new_id(db)
  old_group <- save(draft("register_group",label="Old lot source",cell_line_id=line,vessel_id=dish,quantity=1L))
  freeze_event <- new_id(db)
  execute(db,"INSERT INTO events VALUES (?,?, 'freeze',?,?,'local_operator','mcp','Test',NULL,1,1,NULL,NULL)",
          freeze_event,old_group$entity_id,start,start)
  consume_parent(db,old_group$entity_id,1L)
  execute(db,"INSERT INTO frozen_stocks VALUES (?,?,?,?,?,?,?,?)",stock_id,freeze_event,"Original","Box",2,2,0,1)
  previous <- save(draft("harvest_supernatant",group_id=id,occurred_at=start,quantity=1L,label="Existing",volume_ml=1))
  DBI::dbDisconnect(db)
  db <- open_database(file)
  stopifnot(query(db,"SELECT max(version) AS version FROM schema_migrations")$version==16,
            query(db,"SELECT effective_pct FROM effective_observations")$effective_pct==65,
            query(db,"SELECT label FROM frozen_stocks WHERE id=?",stock_id)$label=="Original",
            query(db,"SELECT label FROM harvest_samples WHERE id=?",previous$sample_id)$label=="Existing",
            group_label_status(db,"group a")=="taken",group_label_status(db,"Group A",id)=="reusable")
  save_counter_preset(db,"Desk",12.5,1.5,"Instrument")
  reject(save_counter_preset(db,"desk",1,1,"Other"))
  reject(save_counter_preset(db,"Invalid",1,0,"Other"))
  feed <- save(draft("feed",group_id=id,occurred_at=start,medium="Old",note="Previous"))
  save(edit(feed,"note",clear_value=TRUE))
  stopifnot(length(edit(feed,"medium",clear_value=TRUE)$warnings)==1L)
  stale <- edit(feed,"medium",replacement_text="Stale")
  save(edit(feed,"medium",replacement_text="First"))
  reject(save(stale))
  second <- edit(feed,"medium",replacement_text="Second")
  stopifnot(second$changes$previous=="First")
  save(second,"second-edit")
  save(second,"second-edit")
  save(edit(registration,"location",replacement_text="Shelf"))
  save(edit(obs,"method",replacement_text="Revised"))
  save(edit(obs,"value_basis",replacement_text="measured"))
  save(edit(obs,"performed_by",replacement_text="Operator"))
  save(edit(obs,"occurred_at",replacement_at="2026-12-01T18:00:00Z"))
  reject(edit(obs,"occurred_at",replacement_at="2026-11-30T18:00:00Z"))
  reject(edit(obs,"value_basis",replacement_text="unknown"))
  reject(edit(obs,"medium",replacement_text="Other"))
  freeze <- function(...) draft("freeze",group_id=id,occurred_at=at,quantity=1L,vials=2L,...)
  reject(freeze(wells_per_vial=1))
  reject(freeze(confluence_pct=80))
  reject(freeze(cells_per_vial=5,wells_per_vial=1,confluence_pct=0))
  first <- freeze(label="",storage_location=" ",cells_per_vial=5000)
  stopifnot(any(grepl("Unlabeled",first$warnings)),any(grepl("storage location",first$warnings)))
  lot <- save(first)
  other <- save(freeze(wells_per_vial=0.5,confluence_pct=0))
  stopifnot(lot$stock_id!=other$stock_id,query(db,"SELECT count(*) AS n FROM frozen_stocks WHERE label IS NULL")$n==2)
  reject(edit(obs,"occurred_at",replacement_at="2026-12-03T12:00:00Z"))
  thaw <- function() draft("thaw",stock_id=lot$stock_id,occurred_at=at,label="Child",vials=1L,quantity=1L,vessel_id=dish)
  old_thaw <- thaw()
  reject(edit(lot,"stock_label",replacement_text="Original"))
  save(edit(lot,"storage_location",replacement_text="Box A"))
  reject(edit(lot,"storage_location",replacement_text="Box A"))
  save(edit(lot,"storage_location",replacement_text="Box B"))
  save(edit(lot,"storage_location",clear_value=TRUE))
  stopifnot(is.na(query(db,"SELECT storage_location FROM frozen_stocks WHERE id=?",lot$stock_id)$storage_location))
  audit <- query(db,"SELECT before_json,after_json FROM event_corrections
    WHERE field='storage_location' AND target_event_id=? ORDER BY seq",lot$event_id)
  stopifnot(identical(audit$before_json,c("null",json("Box A"),json("Box B"))),
            identical(audit$after_json,c(json("Box A"),json("Box B"),"null")))
  save(edit(lot,"storage_location",replacement_text="Box B"))
  save(edit(lot,"stock_label",replacement_text="Temporary"))
  cleared <- edit(lot,"stock_label",clear_value=TRUE)
  stopifnot(length(cleared$warnings)==1)
  save(cleared)
  reject(save(old_thaw))
  save(edit(lot,"vial_contents",wells_per_vial=2.5,confluence_pct=55))
  save(thaw())
  sample <- save(draft("harvest_supernatant",group_id=id,occurred_at=at,quantity=1L,label="Sample",volume_ml=1))
  save(edit(sample,"volume_ml",replacement_volume_ml=2))
  save(edit(sample,"sample_label",replacement_text="Sample A"))
  collect <- function(...) draft("harvest_supernatant",group_id=id,occurred_at=at,quantity=1L,...)
  stopifnot(any(grepl("collected volume",collect()$warnings)))
  reject(collect(volume_ml=0))
  reject(collect(volume_ml=1,label="sample a"))
  unnamed <- save(collect(volume_ml=0.025,display_volume_unit="uL"))
  unnamed2 <- save(collect(volume_ml=1,label="  "))
  stopifnot(unnamed$sample_id!=unnamed2$sample_id,group_snapshot(db,id)$quantity==3L)
  save(edit(unnamed,"sample_label",replacement_text="Named"))
  save(edit(unnamed,"sample_label",clear_value=TRUE))
  save(edit(unnamed,"volume_ml",replacement_volume_ml=0.05,replacement_volume_unit="uL"))
  stopifnot(length(edit(unnamed,"volume_ml",clear_value=TRUE)$warnings)==1L)
  harvest_source <- save(draft("register_group",label="Cells source",quantity=2L,vessel_id=dish,cell_line_id=line))
  cells <- save(draft("harvest_cells",group_id=harvest_source$entity_id,occurred_at=at,quantity=1L))
  stopifnot(group_snapshot(db,harvest_source$entity_id)$quantity==1L)
  end <- save(draft("end",group_id=id,occurred_at=at,quantity=3L,reason="Original",disposition="ended"))
  save(edit(end,"end_reason",replacement_text="Complete"))
  save(edit(end,"disposition",replacement_text="disposed"))
  DBI::dbDisconnect(db)
  db <- open_database(file)
  preset <- query(db,"SELECT * FROM counter_presets")
  stock <- query(db,"SELECT * FROM frozen_stocks WHERE id=?",lot$stock_id)
  history <- call("get_culture_history",group_id=id)$events
  record <- function(event) Filter(function(r) r$id==event$event_id,history)[[1]]
  stopifnot(query(db,"SELECT count(*) AS n FROM harvest_samples WHERE label IS NULL")$n==3L,
            query(db,"SELECT volume_ml FROM harvest_samples WHERE id=?",unnamed$sample_id)$volume_ml==0.05,
            record(unnamed)$details$changes$display_volume_unit=="uL",is.null(record(unnamed)$details$changes$sample),
            is.na(query(db,"SELECT volume_ml FROM harvest_samples WHERE id=?",cells$sample_id)$volume_ml))
  stopifnot(preset$consumed_ul==12.5, preset$uncorrected_dilution==1.5, preset$instrument=="Instrument",
            group_snapshot(db,id)$current_medium=="Second",group_snapshot(db,id)$location=="Shelf",
            is.null(record(feed)$note),record(feed)$original_note=="Previous",is.na(stock$label),
            record(obs)$method=="Revised",record(obs)$performed_by=="Operator",record(obs)$value_basis=="measured",
            record(obs)$confluence_pct==65,record(obs)$original_confluence_pct==60,
            query(db,"SELECT count(*) AS n FROM event_corrections WHERE field='medium'")$n==2,
            stock$storage_location=="Box B",stock$remaining_vials==1,stock$wells_per_vial==2.5,is.na(stock$cells_per_vial),
            record(lot)$details$changes$confluence_pct==55,record(sample)$details$changes$volume_ml==2,
            record(sample)$details$changes$sample=="Sample A",record(end)$details$operation$reason=="Complete",
            record(end)$details$operation$disposition=="disposed",!nrow(query(db,"PRAGMA foreign_key_check")))
  cat("PASS: schema 16 upgrade, presets, unnamed lots, audited edits, stale drafts and reopen.\n")
}
test_record_edits()
