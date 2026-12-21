# Run from a full checkout, with the 5.7.0 commit in its Git history.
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
  stopifnot(startsWith(converter$cultr_version,"6."),converter$schema_version==3L,schema_version==3L)

  # This 5.7.0 revision still accepts all three retired fields and plan counts.
  base <- "034d66e6a1571a6c1391083844ab14de619f3175d386ec33247e87ef373b934d"
  zip <- file.path(root,"source.zip")
  if (system2("git",c("archive","--format=zip","-o",shQuote(zip),base,"src"))!=0L)
    stop("The upgrade test needs the Cultr 5.7.0 commit in the local Git history.")
  release <- file.path(root,"5.7.0")
  utils::unzip(zip,exdir=release)
  checkout <- setwd(release)
  on.exit(setwd(checkout),add=TRUE,after=FALSE)
  old <- new.env(parent=parent.env(globalenv()))
  sys.source("src/load.R",envir=old)
  stopifnot(old$cultr_version=="5.7.0",old$schema_version==2L)

  live <- file.path(root,"original.sqlite")
  input <- file.path(root,"backup 5.sqlite")
  output <- file.path(root,"converted 6.sqlite")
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
  culture <- save("register_group",label="Suspension",quantity=3L,cell_line_id=line,vessel_id=dish,
                  culture_mode="suspension",volume_per_vessel_ml=2,started_on="2026-01-01")$entity_id
  plans <- old$plan_write(db,list(op="save",mode="new",rows=list(
    list(kind="observe",day=at,group_id=culture),
    list(kind="observe",day="2026-01-03",group_id=culture,amounts=list(sampled_quantity=2L)))))$ids
  reading <- save("observe",group_id=culture,occurred_at=at,live_cells_ml=12500,volume_per_vessel_ml=2,
                  viability_pct=90,note="Original note",scope="group_estimate",sampled_quantity=2L)
  save("correct",group_id=culture,event_id=reading$event_id,field="value_basis",replacement_text="measured")
  save("correct",group_id=culture,event_id=reading$event_id,field="live_cells_ml",replacement_value=14000)
  old$plan_write(db,list(op="link",id=plans[[1]],revision=1L,event_id=reading$event_id))
  stopifnot(identical(old$plan_item(db,plans[[2]])$amounts$sampled_quantity,2L))
  execute(db,"INSERT INTO counter_presets VALUES ('Old',1,2,NULL)")
  execute(db,"UPDATE events SET rowid=1000 WHERE rowid=(SELECT max(rowid) FROM events)")
  receipt <- query(db,"SELECT draft_id FROM operation_results WHERE request_id=?",transfer$request_id)$draft_id

  # Compare all committed data including history, receipts, row IDs and plan links.
  tables <- query(db,"SELECT name FROM sqlite_schema WHERE type='table' ORDER BY name")$name
  expected <- setNames(lapply(tables,function(table)
    query(db,paste("SELECT rowid AS position_id,* FROM",table,"ORDER BY rowid"))),tables)
  retired <- c("scope","sampled_quantity","value_basis")
  stopifnot(all(retired %in% names(expected$observations)))
  expected$observations[retired] <- NULL
  pending <- draft("observe",group_id=transfer$entity_id,occurred_at=at,confluence_pct=3)
  old$backup_copy(db,input,old$backup_revision(db))
  DBI::dbDisconnect(db)
  setwd(checkout)

  fingerprint <- tools::sha256sum(input)
  reject <- function(expr,pattern) {
    error <- tryCatch(force(expr),error=identity)
    stopifnot(inherits(error,"error"),grepl(pattern,conditionMessage(error),fixed=TRUE))
  }

  # Invalid backups, journals and an interrupted import
  # must never publish a partial destination or change the input.
  bad <- file.path(root,"bad.sqlite")
  invalid <- function(sql,pattern,...) {
    stopifnot(file.copy(input,bad,overwrite=TRUE))
    edit <- DBI::dbConnect(RSQLite::SQLite(),bad)
    execute(edit,sql,...)
    DBI::dbDisconnect(edit)
    hash <- tools::sha256sum(bad)
    reject(converter$convert_backup(bad,output),pattern)
    stopifnot(!file.exists(output),identical(hash,tools::sha256sum(bad)))
  }
  invalid("PRAGMA application_id=0","Unsupported")
  invalid("PRAGMA user_version=1","Unsupported")
  invalid("PRAGMA user_version=88","Unsupported")
  invalid("DROP INDEX expiring_drafts","Incompatible")
  invalid("UPDATE event_details SET detail_json='{'","Invalid JSON")
  invalid("UPDATE events SET group_id='missing' WHERE id=?","missing data",transfer$event_id)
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
  stopifnot(identical(fingerprint,tools::sha256sum(input)))
  reject(converter$convert_backup(output,file.path(root,"again.sqlite")),"Unsupported")

  setwd(release)
  reject(old$open_database(output),"Unsupported")
  original <- old$open_database(live)
  stopifnot(old$backup_check(original),old$change_version(original)==expected$change_state$version,
            nrow(query(original,"SELECT 1 FROM operation_drafts WHERE id=?",pending))==1L)
  DBI::dbDisconnect(original)
  rollback <- file.path(root,"rollback.sqlite")
  stopifnot(file.copy(input,rollback))
  restored <- old$open_database(rollback)
  stopifnot(old$backup_check(restored),
            identical(old$plan_item(restored,plans[[2]])$amounts$sampled_quantity,2L),
            identical(query(restored,"SELECT sampled_quantity FROM observations WHERE event_id=?",reading$event_id)[[1]],2L))
  DBI::dbDisconnect(restored)

  setwd(checkout)
  reject(open_database(input),"scripts/upgrade-db.R")
  stopifnot(identical(fingerprint,tools::sha256sum(input)))
  db <- open_database(output)
  on.exit(DBI::dbDisconnect(db),add=TRUE,after=FALSE)
  fresh <- open_database(file.path(root,"fresh.sqlite"))
  on.exit(DBI::dbDisconnect(fresh),add=TRUE,after=FALSE)
  check_reading <- function(db) {
    record <- read_history_record(db,reading$event_id)
    linked <- plan_item(db,plans[[1]])
    stopifnot(identical(record$occurred_at,at),identical(record$target_quantity,3L),
              identical(record$note,"Original note"),isTRUE(record$live_cells_ml==14000),
              isTRUE(record$volume_per_vessel_ml==2),isTRUE(record$viability_pct==90),
              !any(retired %in% names(record)),identical(linked$event_id,reading$event_id),
              identical(linked$status,"completed"),is.null(plan_item(db,plans[[2]])$amounts))
  }
  stopifnot(identical(restore_schema(db),restore_schema(fresh)),backup_check(db),
            !any(retired %in% DBI::dbListFields(db,"observations")),
            nrow(query(db,"SELECT 1 FROM effective_observations
                          WHERE confluence_pct=0 AND effective_pct=24"))==2L)
  check_reading(db)
  for (table in tables) {
    actual <- query(db,paste("SELECT rowid AS position_id,* FROM",table,"ORDER BY rowid"))
    if (!identical(expected[[table]],actual)) stop("Changed rows in ",table)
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
  stopifnot(identical(fingerprint,tools::sha256sum(input)))
  backup_restore(target,backup_preview(target,snapshot))
  stopifnot(backup_check(fresh),identical(backup_revision(fresh),revision),
            identical(commit_operation(fresh,receipt,transfer$request_id,context),transfer),
            identical(query(fresh,"SELECT rowid AS position_id,* FROM events ORDER BY rowid"),expected$events))
  check_reading(fresh)
  edit <- preview_operation(fresh,list(kind="correct",group_id=culture,event_id=reading$event_id,
                                       field="note",replacement_note="Edited after upgrade"))
  commit_operation(fresh,edit$draft_id,new_id(fresh),context)
  stopifnot(identical(read_history_record(fresh,reading$event_id)$note,"Edited after upgrade"))
  commit_void(fresh,preview_void(fresh,reading$event_id))
  stopifnot(identical(plan_item(fresh,plans[[1]])$status,"pending"),backup_check(fresh),
            identical(fingerprint,tools::sha256sum(input)))
  cat("PASS: 5.7.0 to",converter$cultr_version,"conversion, refusal and rollback, exact rows, replay and restore.\n")
}

test_upgrade()
