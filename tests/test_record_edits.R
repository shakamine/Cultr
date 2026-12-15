source("src/load.R")

test_record_edits <- function() {
  root <- tempfile()
  dir.create(root)
  on.exit(unlink(root,recursive=TRUE))
  file <- file.path(root,"edits.sqlite")
  db <- open_database(file)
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
  obs <- save(draft("observe",group_id=id,occurred_at=start,confluence_pct=60,sampled_quantity=1L))
  save(edit(obs,"confluence_pct",replacement_pct=65))
  origin <- save(draft("register_group",label="Stock source",cell_line_id=line,vessel_id=dish,quantity=1L))
  stored <- save(draft("freeze",group_id=origin$entity_id,occurred_at=start,quantity=1L,vials=1L,
                       label="Original",storage_location="Box"))
  stock_id <- stored$stock_id
  original_thaw <- save(draft("thaw",stock_id=stock_id,occurred_at=start,label="Original thaw",
                              vessel_id=dish,quantity=1L,vials=1L))
  birth <- list(group=group_snapshot(db,origin$entity_id),target=list(kind="register_group"))
  blocked <- tryCatch(edit_birth(db,birth,list(cell_line_id=new_id(db))),cultr_error=identity)
  stopifnot(inherits(blocked,"cultr_error"),blocked$field=="cell_line_id",
            grepl('cell line for "Stock source". Thaw on .*created group "Original thaw"',blocked$message))
  previous <- save(draft("harvest_supernatant",group_id=id,occurred_at=start,quantity=1L,label="Existing",volume_ml=1))
  DBI::dbDisconnect(db)
  db <- open_database(file)
  stopifnot(query(db,"SELECT effective_pct FROM effective_observations")$effective_pct==65,
            query(db,"SELECT label FROM frozen_stocks WHERE id=?",stock_id)$label=="Original",
            query(db,"SELECT label FROM harvest_samples WHERE id=?",previous$sample_id)$label=="Existing",
            group_label_status(db,"group a")=="taken",group_label_status(db,"Group A",id)=="reusable")
  freeze_count <- function(n) draft("correct",group_id=origin$entity_id,event_id=stored$event_id,
    field="vials",replacement_quantity=n)
  save(freeze_count(3L))
  stopifnot(read_detail(db,original_thaw$event_id)$changes$vials_after==2L,
            query(db,"SELECT remaining_vials FROM frozen_stocks WHERE id=?",stock_id)$remaining_vials==2L,
            query(db,"SELECT child_id FROM thaw_draws WHERE stock_id=?",stock_id)$child_id==original_thaw$entity_id)
  save(draft("thaw",stock_id=stock_id,occurred_at=at,label="Second thaw",vessel_id=dish,quantity=1L,vials=1L))
  reject(freeze_count(1L))
  stopifnot(query(db,"SELECT remaining_vials FROM frozen_stocks WHERE id=?",stock_id)$remaining_vials==1L)
  save_counter_preset(db,"Desk",12.5,1.5,"Instrument")
  reject(save_counter_preset(db,"desk",1,1,"Other"))
  reject(save_counter_preset(db,"Invalid",1,0,"Other"))
  feed <- save(draft("feed",group_id=id,occurred_at=start,medium="Old",note="Previous"))
  save(edit(feed,"note",clear_value=TRUE))
  stopifnot(!length(edit(feed,"medium",clear_value=TRUE)$warnings))
  stale <- edit(feed,"medium",replacement_text="Stale")
  save(edit(feed,"medium",replacement_text="First"))
  reject(save(stale))
  second <- edit(feed,"medium",replacement_text="Second")
  stopifnot(second$changes$previous=="First")
  save(second,"second-edit")
  save(second,"second-edit")
  save(edit(registration,"location",replacement_text="Shelf"))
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
  stopifnot(identical(first$warnings,list("Missing stock label")))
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
  stopifnot(identical(cleared$warnings,list("Missing stock label")))
  save(cleared)
  reject(save(old_thaw))
  save(edit(lot,"vial_contents",wells_per_vial=2.5,confluence_pct=55))
  save(thaw())
  sample <- save(draft("harvest_supernatant",group_id=id,occurred_at=at,quantity=1L,label="Sample",volume_ml=1))
  save(edit(sample,"volume_ml",replacement_volume_ml=2))
  save(edit(sample,"sample_label",replacement_text="Sample A"))
  collect <- function(...) draft("harvest_supernatant",group_id=id,occurred_at=at,quantity=1L,...)
  stopifnot(!length(collect()$warnings))
  reject(collect(volume_ml=0))
  repeated <- save(collect(volume_ml=1,label="Sample A"))
  stopifnot(sample$sample_id!=repeated$sample_id)
  unnamed <- save(collect(volume_ml=0.025,display_volume_unit="uL"))
  unnamed2 <- save(collect(volume_ml=1,label="  "))
  stopifnot(unnamed$sample_id!=unnamed2$sample_id,group_snapshot(db,id)$quantity==3L)
  save(edit(unnamed,"sample_label",replacement_text="Sample A"))
  clear_label <- edit(unnamed,"sample_label",clear_value=TRUE)
  stopifnot(!length(clear_label$warnings))
  save(clear_label)
  save(edit(unnamed,"volume_ml",replacement_volume_ml=0.05,replacement_volume_unit="uL"))
  stopifnot(!length(edit(unnamed,"volume_ml",clear_value=TRUE)$warnings))
  harvest_source <- save(draft("register_group",label="Cells source",quantity=3L,vessel_id=dish,cell_line_id=line))
  harvested <- save(draft("harvest_cells",group_id=harvest_source$entity_id,occurred_at=at,quantity=1L,label="Sample A"))
  cells <- save(draft("harvest_cells",group_id=harvest_source$entity_id,occurred_at=at,quantity=1L))
  stopifnot(group_snapshot(db,harvest_source$entity_id)$quantity==1L,
            setequal(query(db,"SELECT id FROM harvest_samples WHERE label='Sample A'")$id,
                     c(sample$sample_id,repeated$sample_id,harvested$sample_id)))
  end <- save(draft("end",group_id=id,occurred_at=at,quantity=3L,note="Original note"))
  save(edit(end,"note",replacement_note="Complete"))
  save(edit(end,"performed_by",replacement_text="Reviewer"))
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
            record(obs)$performed_by=="Operator",record(obs)$value_basis=="measured",
            record(obs)$confluence_pct==65,record(obs)$original_confluence_pct==60,
            query(db,"SELECT count(*) AS n FROM event_corrections WHERE field='medium'")$n==2,
            stock$storage_location=="Box B",stock$remaining_vials==1,stock$wells_per_vial==2.5,is.na(stock$cells_per_vial),
            record(lot)$details$changes$confluence_pct==55,record(sample)$details$changes$volume_ml==2,
            record(sample)$details$changes$sample=="Sample A",record(end)$note=="Complete",
            record(end)$original_note=="Original note",record(end)$performed_by=="Reviewer",
            !nrow(query(db,"PRAGMA foreign_key_check")))
  cat("PASS: stock and thaw, repeated samples, audited edits, stale drafts and reopen.\n")
}
test_record_edits()
