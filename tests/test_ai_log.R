source("src/load.R")
source("src/ui.R")

test_ai_log <- function() {
  folder <- tempfile("ask-")
  dir.create(folder)
  on.exit(unlink(folder,recursive=TRUE))
  stopifnot(is.null(ai_log_runtime("")),
    !grepl("ask_recording|ask_log_banner",as.character(ai_chat_panel())),
    is.null(suppressMessages(ai_log_runtime("src/assets"))),
    is.null(suppressMessages(ai_log_runtime(folder,"0"))))
  log <- ai_log_runtime(folder,"30")
  today <- as.Date("2026-12-31")
  files <- file.path(folder,c("cultr-ask-2026-12-01.jsonl","cultr-ask-2026-12-02.jsonl",
                              "cultr-ask-2026-12-31.jsonl","other-2026-01-01.jsonl"))
  stopifnot(all(file.create(files)))
  log$expire(today)
  stopifnot(identical(file.exists(files),c(FALSE,TRUE,TRUE,TRUE)))
  ai_log_runtime(folder,"1")$expire(today)
  stopifnot(identical(file.exists(files),c(FALSE,FALSE,TRUE,TRUE)))
  page <- list(content='{"records":[{"note":"Private µL"}]}',count=1L,incomplete=FALSE,
               reduced=TRUE,next_offset=1L)
  bad <- list(content='{"error":"Unknown kind."}',incomplete=TRUE,error="Unknown kind.",
              error_type="validation",field="kind")
  calls <- list(list(name="search_records",args=list(domain="events",limit=5L)),
                list(name="search_records",args=list(domain="events",kind="bad")))
  searches <- Map(ai_log_search,calls,list(page,bad),"mock",2L,135L)
  log$write(list(recorded_at="2026-12-31T01:00:00Z",question="One\nTwo",answer="10 µL",searches=searches))
  log$write(list(recorded_at="2026-12-31T01:00:01Z",question="More?",answer="No"))
  lines <- readLines(files[3],encoding="UTF-8")
  entry <- decode(lines[1])
  stopifnot(length(lines)==2L,identical(entry$question,"One\nTwo"),
            identical(entry$answer,"10 µL"),identical(decode(lines[2])$answer,"No"),
            !grepl("Private|content",lines[1]))
  first <- entry$searches[[1]]
  second <- entry$searches[[2]]
  stopifnot(identical(first$round,2L),identical(second$round,2L),
            identical(first$remaining_chars,135L),identical(second$remaining_chars,135L),
            identical(first$chars,nchar(page$content)),identical(second$chars,nchar(bad$content)),
            isTRUE(first$reduced),identical(first$next_offset,1L),is.null(first$error_type),
            identical(second$error_type,"validation"),identical(second$field,"kind"),is.null(second$next_offset))
  cat("PASS: opt-in server logs, UTC retention, multiline exchanges and search diagnostics.\n")
}
test_ai_log()
