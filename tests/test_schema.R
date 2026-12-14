source("src/load.R")

test_schema <- function() {
  directory <- tempfile("cultr-format-")
  stopifnot(dir.create(directory))
  on.exit(unlink(directory,recursive=TRUE))
  path <- file.path(directory,"new.sqlite")
  db <- open_database(path)
  on.exit(if (DBI::dbIsValid(db)) DBI::dbDisconnect(db),add=TRUE,after=FALSE)
  stopifnot(change_version(db)==0,plan_version(db)==0,
            identical(query(db,"PRAGMA application_id")[[1]],cultr_id),
            identical(query(db,"PRAGMA user_version")[[1]],schema_version),
            !nrow(query(db,"SELECT * FROM culture_groups")),
            !nrow(query(db,"SELECT * FROM events")),
            !nrow(query(db,"SELECT * FROM plan_items")))
  schema <- restore_schema(db)
  execute(db,"INSERT INTO cell_lines(id,name,created_at) VALUES (?,?,?)",new_id(db),"Test",utc_now())
  DBI::dbDisconnect(db)
  db <- open_database(path)
  stopifnot(identical(schema,restore_schema(db)),query(db,"SELECT name FROM cell_lines")$name=="Test")
  backup_check(db)
  DBI::dbDisconnect(db)

  # Unknown files must never acquire application tables or a new format ID.
  for (setting in c("PRAGMA application_id=0","PRAGMA user_version=999")) {
    db <- DBI::dbConnect(RSQLite::SQLite(),path)
    execute(db,setting)
    DBI::dbDisconnect(db)
    before <- tools::md5sum(path)
    failure <- tryCatch(open_database(path),error=identity)
    stopifnot(inherits(failure,"error"),grepl("Unsupported database format",conditionMessage(failure)),
              identical(before,tools::md5sum(path)))
    db <- DBI::dbConnect(RSQLite::SQLite(),path)
    execute(db,paste("PRAGMA application_id =",cultr_id))
    DBI::dbDisconnect(db)
  }
}

test_schema()
cat("PASS: fresh storage, restart and rejection of unsupported databases without rewriting them.\n")
