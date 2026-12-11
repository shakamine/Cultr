cultr_library <- function() {
  version <- paste(R.version$major, sub("[.].*$", "", R.version$minor), sep = ".")
  Sys.getenv("CULTR_LIBRARY", file.path(getwd(), ".local", "library", R.version$platform, version))
}
use_cultr_library <- function() {
  lib <- cultr_library()
  if (!dir.exists(lib)) stop("Run Rscript --vanilla scripts/setup.R from the project directory first.")
  .libPaths(c(lib, .libPaths()))
}
