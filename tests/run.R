# Run from the checkout root. Pass test files to repeat just those suites.
source("scripts/library.R")
use_cultr_library()
options(warnPartialMatchDollar=TRUE)

files <- commandArgs(trailingOnly=TRUE)
if (!length(files)) files <- list.files("tests", "^test_.*[.]R$", full.names=TRUE)
stopifnot(length(files) > 0L, all(file.exists(files)))
run_test <- function(path) {
  zone <- Sys.getenv("CULTR_TZ", unset=NA_character_)
  on.exit(if (is.na(zone)) Sys.unsetenv("CULTR_TZ") else Sys.setenv(CULTR_TZ=zone))
  message("Testing ", path)
  source(path, local=new.env(parent=globalenv()))
}
for (file in files) run_test(file)
