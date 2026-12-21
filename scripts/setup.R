# Install into a project-specific library. This is a setup step, never a startup hook.
source("scripts/library.R")
lib <- cultr_library()
dir.create(lib, recursive = TRUE, showWarnings = FALSE, mode = "0700")
.libPaths(c(lib, .libPaths()))
repo <- "https://cran.r-project.org"
options(repos = c(CRAN = repo))
pin <- "1.3.0"
if (!requireNamespace("renv", quietly = TRUE) || as.character(utils::packageVersion("renv")) != pin) {
  if ("renv" %in% loadedNamespaces()) unloadNamespace("renv")
  index <- utils::available.packages(repos = repo)
  if (!"renv" %in% rownames(index))
    stop("Could not find renv in the CRAN package index at ", repo, ". Check the connection and rerun setup.")
  current <- index["renv", "Version"]
  subdir <- if (identical(unname(current), pin)) "" else "Archive/renv/"
  url <- sprintf("%s/src/contrib/%srenv_%s.tar.gz", repo, subdir, pin)
  utils::install.packages(url, repos = NULL, type = "source", lib = lib)
}
stopifnot(as.character(utils::packageVersion("renv")) == pin)
renv::restore(project = getwd(), library = lib, lockfile = "renv.lock", prompt = FALSE)
pins <- renv::lockfile_read("renv.lock")$Packages
for (p in names(pins)) {
  if (utils::packageVersion(p, lib.loc = lib) != package_version(pins[[p]]$Version))
    stop("Unexpected package version: ", p)
}
message("Cultr library is ready at ", normalizePath(lib))
