test_edit_batches <- function() {
  source("src/load.R",local=TRUE)
  source("src/ui.R",local=TRUE)
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Edit check")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",object(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",object(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  line <- save("register_cell_line",name="Test")$entity_id
  vessel <- save("register_vessel",name="Test",unit="dish")$entity_id
  registration <- save("register_group",label="A",cell_line_id=line,vessel_id=vessel,quantity=4L)
  id <- registration$entity_id
  record <- save("observe",group_id=id,scope="representative",sampled_quantity=3L,
                 confluence_pct=23,occurred_at="2026-02-01",performed_by="Original")
  draft <- function(receipt) {
    g <- group_snapshot(db,id)
    list(kind="correct",group=g,target=edit_target(db,receipt$event_id,g),
         event_id=receipt$event_id,version=change_version(db))
  }
  form <- draft(record)
  values <- list(performed_mode="day",performed_day="2026-02-01",edit_scope="group_estimate",
                 edit_value_basis="estimate",performed_by="Original",note="Added note",
                 editor_name="Editor",edit_sampled_quantity=NA)
  edited <- record_edit_values(form,values,"UTC",integer(),character())
  stopifnot(!review_edit(db,form,edited)$required,
            !length(record_changes(db,record$event_id)),draft(record)$target$sampled_quantity==3)
  commit_edit(db,form,edited,ctx)
  current <- draft(record)$target
  changes <- record_changes(db,record$event_id)
  stopifnot(current$confluence_pct==23,current$scope=="group_estimate",
            is.null(current$sampled_quantity),current$note=="Added note",current$performed_by=="Original",
            length(changes)==1,length(changes[[1]]$fields)==3,changes[[1]]$editor=="Editor")
  conflict <- tryCatch(commit_edit(db,form,edited,ctx),cultr_error=identity)
  stopifnot(inherits(conflict,"cultr_error"))
  registration_form <- draft(registration)
  quantity <- list(fields=list(list(field="quantity",replacement_quantity=6L)))
  # Count even the writes that a nested savepoint would discard.
  reconcile <- reconcile_inventory
  runs <- 0L
  reconcile_inventory <- function(...) {
    runs <<- runs+1L
    reconcile(...)
  }
  preview <- review_edit(db,registration_form,quantity)
  stopifnot(runs==1L,preview$required,length(preview$impact)>0L,
            draft(record)$target$target_quantity==4)
  saved <- commit_edit(db,registration_form,quantity,ctx)
  stopifnot(runs==2L,identical(preview$impact,saved$impact),draft(record)$target$target_quantity==6)
  bad_edit <- list(fields=list(list(field="performed_by",replacement_text="Changed"),
                               list(field="sampled_quantity",replacement_quantity=7L)))
  error <- tryCatch(commit_edit(db,draft(record),bad_edit,ctx),cultr_error=identity)
  stopifnot(inherits(error,"cultr_error"),draft(record)$target$performed_by=="Original",
            length(record_changes(db,record$event_id))==1L)
  # Only the medium at each split is inherited. Child feeds stay independent.
  save("feed",group_id=id,occurred_at="2026-02-01",medium="Earlier")
  feed <- save("feed",group_id=id,occurred_at="2026-02-02",medium="Old")
  split <- function(group,name,n) save("split_group",group_id=group,occurred_at="2026-02-05",
    outputs=list(list(label=name,quantity=n)))$children[[1]]$group_id
  first <- split(id,"B",3L)
  second <- split(first,"C",1L)
  save("feed",group_id=first,occurred_at="2026-02-06",medium="Local")
  third <- save("split_group",group_id=first,occurred_at="2026-02-07",
    outputs=list(list(label="D",quantity=1L)))$children[[1]]$group_id
  fix <- list(fields=list(list(field="medium",replacement_text="Revised")))
  proposal <- review_edit(db,draft(feed),fix)
  stopifnot(proposal$required,identical(vapply(proposal$impact,`[[`,"","group_id"),c(first,second)),
            group_snapshot(db,second)$medium=="Old")
  commit_edit(db,draft(feed),fix,ctx)
  stopifnot(group_snapshot(db,second)$medium=="Revised",group_snapshot(db,first)$current_medium=="Local",
            group_snapshot(db,third)$medium=="Local")
  commit_edit(db,draft(feed),list(fields=list(list(field="performed_by",replacement_text="A name"))),ctx)
  stopifnot(draft(feed)$target$performed_by=="A name")

  # Editing time and medium together must not propagate an intermediate value.
  revision <- group_snapshot(db,first)$revision
  together <- list(fields=list(list(field="medium",replacement_text="Other"),
                               list(field="occurred_at",replacement_at="2026-01-31")))
  proposal <- review_edit(db,draft(feed),together)
  stopifnot(length(proposal$impact)==2L,group_snapshot(db,first)$revision==revision,
            all(vapply(proposal$impact,function(i) i$previous=="Revised" && i$replacement=="Earlier",TRUE)))
  saved <- commit_edit(db,draft(feed),together,ctx)
  stopifnot(identical(proposal$impact,saved$impact),group_snapshot(db,first)$revision==revision+1L)
  # Moving it back with the same final medium should leave both children alone.
  together <- list(fields=list(list(field="occurred_at",replacement_at="2026-02-02"),
                               list(field="medium",replacement_text="Earlier")))
  stopifnot(!review_edit(db,draft(feed),together)$required)
  saved <- commit_edit(db,draft(feed),together,ctx)
  stopifnot(!length(saved$impact),group_snapshot(db,first)$revision==revision+1L)

  # Unit changes must be intelligible both before and after saving a batch.
  check_units <- function(receipt,values,before,after) {
    form <- draft(receipt)
    preview <- review_edit(db,form,values)
    saved <- commit_edit(db,form,values,ctx)
    history <- history_changes(list(edits=record_changes(db,receipt$event_id)),"UTC","test")
    stopifnot(identical(preview$impact,saved$impact))
    for (ui in list(review_edit_ui(preview,"UTC"),history)) {
      html <- as.character(ui)
      stopifnot(grepl(before,html,fixed=TRUE),grepl(after,html,fixed=TRUE))
    }
    preview
  }
  plate <- save("register_vessel",name="Other vessel",unit="plate")$entity_id
  registration <- save("register_group",label="E",cell_line_id=line,vessel_id=vessel,quantity=4L)
  id <- registration$entity_id
  save("feed",group_id=id,occurred_at="2026-03-01",medium="Test")
  save("end",group_id=id,occurred_at="2026-03-02",quantity=1L)
  change <- list(birth=list(vessel_id=plate),fields=list(list(field="note",replacement_note="Checked")))
  preview <- check_units(registration,change,"Test (dish)","Other vessel (plate)")
  stopifnot(preview$required,length(preview$impact)==2L,
            grepl("Feed",preview$impact[[1]]$metric),grepl("End",preview$impact[[2]]$metric))
  sample <- save("harvest_supernatant",group_id=id,quantity=1L,occurred_at="2026-03-03",volume_ml=0.5)
  change <- list(fields=list(list(field="sample_label",replacement_text="New label"),
                             list(field="volume_ml",replacement_volume_ml=0.5,replacement_volume_unit="uL")))
  preview <- check_units(sample,change,"0.5 mL","500 μL")
  stopifnot(draft(sample)$target$volume_ml==0.5,draft(sample)$target$display_volume_unit=="uL")
  cat("PASS: grouped changes, blank fields, inherited media, impact review, conflicts and rollback.\n")
}
test_edit_batches()
