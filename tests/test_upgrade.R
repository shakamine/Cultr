# Run from a full checkout, with the 4.4.0 commit in its Git history.
source("scripts/library.R")
use_cultr_library()
source("src/load.R")

test_upgrade <- function() {
  root <- tempfile("cultr-upgrade-")
  stopifnot(dir.create(root,mode="0700"))
  on.exit(unlink(root,recursive=TRUE,expand=FALSE))
  previous_db <- Sys.getenv("CULTR_DB",unset=NA_character_)
  Sys.setenv(CULTR_DB=file.path(root,"unused.sqlite"))
  on.exit(if (is.na(previous_db)) Sys.unsetenv("CULTR_DB") else Sys.setenv(CULTR_DB=previous_db),add=TRUE)

  converter <- new.env(parent=parent.env(globalenv()))
  sys.source("scripts/upgrade-db.R",envir=converter)
  stopifnot(startsWith(converter$cultr_version,"5."),converter$schema_version==2L,schema_version==2L)

  # Only the fixture and rollback checks run against the original 4.4.0 code.
  base <- "b67bd47e46e315b2612ab2f9187f21369bdc1f022b37ee5fe71a2752b6bd1422"
  zip <- file.path(root,"source.zip")
  if (system2("git",c("archive","--format=zip","-o",shQuote(zip),base,"src"))!=0L)
    stop("The upgrade test needs the Cultr 4.4.0 commit in the local Git history.")
  release <- file.path(root,"4.4.0")
  utils::unzip(zip,exdir=release)
  checkout <- setwd(release)
  on.exit(setwd(checkout),add=TRUE,after=FALSE)
  old <- new.env(parent=parent.env(globalenv()))
  sys.source("src/load.R",envir=old)
  stopifnot(old$cultr_version=="4.4.0",old$schema_version==1L)

  live <- file.path(root,"original.sqlite")
  input <- file.path(root,"backup 4.sqlite")
  legacy <- file.path(root,"legacy.sqlite")
  output <- file.path(root,"converted 5.sqlite")
  old$create_demo(live)
  db <- old$open_database(live)
  context <- list(channel="mcp",client="Conversion test")
  draft <- function(kind,...) old$preview_operation(db,list(kind=kind,...))$draft_id
  save <- function(...) {
    id <- draft(...)
    old$commit_operation(db,id,old$new_id(db),context)
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  dish <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  at <- "2026-01-02"
  handoff <- function(label) {
    group <- save("register_group",label=label,quantity=3L,cell_line_id=line,
                  vessel_id=dish,started_on="2026-01-01")$entity_id
    obs <- save("observe",group_id=group,occurred_at=at,confluence_pct=0)
    save("correct",group_id=group,event_id=obs$event_id,field="confluence_pct",replacement_pct=24)
    save("passage",group_id=group,occurred_at=at,harvested=1L,retained_label=paste(label,"backup"),
         outputs=list(list(label=tolower(label),quantity=1L,vessel_id=dish,mode="ratio",dose=2)))
  }
  removed <- handoff("Voided")
  preview <- old$preview_void(db,removed$event_id)
  old$commit_void(db,preview)
  transfer <- handoff("Archived")
  child <- transfer$children[[1]]$group_id
  save("end",group_id=child,occurred_at=at,quantity=1L)
  old$commit_archive(db,old$archive_candidates(db),child)
  stopifnot(old$read_detail(db,transfer$event_id)$children[[1]]$label!="archived")
  execute(db,"INSERT INTO counter_presets VALUES ('Old',1,2,NULL)")
  execute(db,"UPDATE events SET rowid=1000 WHERE rowid=(SELECT max(rowid) FROM events)")
  receipt <- query(db,"SELECT draft_id FROM operation_results WHERE request_id=?",transfer$request_id)$draft_id

  # Both conversions must reproduce every committed row and drop the pending preview.
  tables <- query(db,"SELECT name FROM sqlite_schema WHERE type='table' ORDER BY name")$name
  expected <- setNames(lapply(tables,function(table)
    query(db,paste("SELECT rowid AS position_id,* FROM",table,"ORDER BY rowid"))),tables)
  pending <- draft("observe",group_id=transfer$entity_id,occurred_at=at,confluence_pct=3)
  old$backup_copy(db,input,old$backup_revision(db))
  DBI::dbDisconnect(db)
  setwd(checkout)

  # Simulate missing pre-release recipient IDs on a second copy only.
  stopifnot(file.copy(input,legacy))
  db <- DBI::dbConnect(RSQLite::SQLite(),legacy)
  execute(db,"UPDATE event_details SET detail_json=json_remove(detail_json,
    '$.changes.rename.recipient_id') WHERE event_id=?",transfer$event_id)
  execute(db,"UPDATE voided_records SET record_json=json_remove(record_json,
    '$.details.changes.rename.recipient_id') WHERE id=?",removed$event_id)
  DBI::dbDisconnect(db)
  fingerprint <- tools::sha256sum(c(input,legacy))
  reject <- function(expr,pattern) {
    error <- tryCatch(force(expr),error=identity)
    stopifnot(inherits(error,"error"),grepl(pattern,conditionMessage(error),fixed=TRUE))
  }

  # Invalid backups, ambiguous receipts, journals and an interrupted import
  # must never publish a partial destination or change the input.
  bad <- file.path(root,"bad.sqlite")
  invalid <- function(sql,pattern,...) {
    stopifnot(file.copy(legacy,bad,overwrite=TRUE))
    edit <- DBI::dbConnect(RSQLite::SQLite(),bad)
    execute(edit,sql,...)
    DBI::dbDisconnect(edit)
    hash <- tools::sha256sum(bad)
    reject(converter$convert_backup(bad,output),pattern)
    stopifnot(!file.exists(output),identical(hash,tools::sha256sum(bad)))
  }
  invalid("PRAGMA application_id=0","Unsupported")
  invalid("PRAGMA user_version=88","Unsupported")
  invalid("DROP INDEX expiring_drafts","Incompatible")
  invalid("UPDATE event_details SET detail_json='{'","Invalid JSON")
  invalid("UPDATE events SET group_id='missing' WHERE id=?","missing data",transfer$event_id)
  invalid("DELETE FROM operation_results WHERE request_id=?","original label recipient",transfer$request_id)
  invalid("UPDATE operation_results SET result_json=json_remove(result_json,'$.children[0].group_id')
    WHERE request_id=?","original label recipient",transfer$request_id)
  invalid("UPDATE operation_results SET result_json=json_insert(result_json,'$.children[#]',
    json_extract(result_json,'$.children[0]')) WHERE request_id=?","original label recipient",transfer$request_id)
  invalid("PRAGMA journal_mode=WAL","WAL")
  reject(converter$convert_backup(input,input),"new destination")
  journal <- paste0(input,"-journal")
  stopifnot(file.create(journal))
  reject(converter$convert_backup(input,output),"standalone")
  stopifnot(file.remove(journal))
  journal <- paste0(output,"-wal")
  stopifnot(file.create(journal))
  reject(converter$convert_backup(input,output),"new destination")
  stopifnot(file.remove(journal))
  previous <- converter$execute
  converter$execute <- function(db,sql,...) {
    if (startsWith(sql,"INSERT INTO main.") && grepl("observations",sql))
      stop("Interrupted import")
    previous(db,sql,...)
  }
  reject(converter$convert_backup(input,output),"Interrupted import")
  converter$execute <- previous
  stopifnot(!file.exists(output),!length(list.files(root,"^[.]cultr-upgrade-",all.files=TRUE)))

  rscript <- file.path(R.home("bin"),"Rscript")
  stopifnot(system2(rscript,c("--vanilla","scripts/upgrade-db.R",shQuote(input),shQuote(output)))==0L,
            system2(rscript,c("--vanilla","scripts/check-db.R",shQuote(output)))==0L)
  repaired <- file.path(root,"repaired.sqlite")
  converter$convert_backup(legacy,repaired)
  stopifnot(identical(fingerprint,tools::sha256sum(c(input,legacy))))
  reject(converter$convert_backup(output,file.path(root,"again.sqlite")),"Unsupported")

  setwd(release)
  reject(old$open_database(output),"Unsupported")
  original <- old$open_database(live)
  stopifnot(old$backup_check(original),old$change_version(original)==expected$change_state$version,
            nrow(query(original,"SELECT 1 FROM operation_drafts WHERE id=?",pending))==1L)
  DBI::dbDisconnect(original)

  setwd(checkout)
  reject(open_database(input),"scripts/upgrade-db.R")
  stopifnot(identical(fingerprint,tools::sha256sum(c(input,legacy))))
  db <- open_database(output)
  on.exit(DBI::dbDisconnect(db),add=TRUE,after=FALSE)
  fixed <- open_database(repaired)
  on.exit(DBI::dbDisconnect(fixed),add=TRUE,after=FALSE)
  fresh <- open_database(file.path(root,"fresh.sqlite"))
  on.exit(DBI::dbDisconnect(fresh),add=TRUE,after=FALSE)
  stopifnot(identical(restore_schema(db),restore_schema(fresh)),backup_check(db),
            !nrow(query(db,"SELECT 1 FROM culture_groups WHERE culture_mode!='adherent'
                              OR volume_per_vessel_ml IS NOT NULL")),
            !nrow(query(db,"SELECT 1 FROM frozen_stocks WHERE culture_mode!='adherent'")),
            !nrow(query(db,"SELECT 1 FROM observations WHERE confluence_pct IS NULL
                              OR volume_per_vessel_ml IS NOT NULL OR live_cells_ml IS NOT NULL")),
            nrow(query(db,"SELECT 1 FROM effective_observations
                          WHERE confluence_pct=0 AND effective_pct=24"))==2L)
  for (converted in list(db,fixed)) for (table in tables) {
    actual <- query(converted,paste("SELECT rowid AS position_id,* FROM",table,"ORDER BY rowid"))
    if (!identical(expected[[table]],actual[names(expected[[table]])]))
      stop("Changed rows in ",table)
  }
  revision <- backup_revision(db)
  stopifnot(identical(commit_operation(db,receipt,transfer$request_id,context),transfer),
            identical(backup_revision(db),revision))
  reject(commit_operation(db,pending,new_id(db),context),"Preview again")
  store <- backup_store(db)
  backup <- backup_create(store)
  snapshot <- backup_path(store,backup$id)
  target <- backup_store(fresh)
  reject(backup_preview(target,input),"scripts/upgrade-db.R")
  stopifnot(identical(fingerprint,tools::sha256sum(c(input,legacy))))
  backup_restore(target,backup_preview(target,snapshot))
  stopifnot(backup_check(fresh),identical(backup_revision(fresh),revision),
            identical(commit_operation(fresh,receipt,transfer$request_id,context),transfer),
            identical(query(fresh,"SELECT rowid AS position_id,* FROM events ORDER BY rowid"),expected$events))
  cat("PASS: 4.4.0 to",converter$cultr_version,"conversion, refusal and rollback, exact rows, replay and restore.\n")
}

test_upgrade()
