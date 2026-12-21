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
  log$write(list(recorded_at="2026-12-31T01:00:00Z",question="One\nTwo",answer="10 µL"))
  log$write(list(recorded_at="2026-12-31T01:00:01Z",question="More?",answer="No"))
  lines <- readLines(files[3],encoding="UTF-8")
  stopifnot(length(lines)==2L,identical(decode(lines[1])$question,"One\nTwo"),
            identical(decode(lines[1])$answer,"10 µL"),identical(decode(lines[2])$answer,"No"))
  cat("PASS: opt-in server logs, UTC retention, unrelated files and multiline exchanges.\n")
}
test_ai_log()
