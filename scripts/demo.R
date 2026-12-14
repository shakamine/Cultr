source("scripts/library.R")
use_cultr_library()
source("src/load.R")

args <- commandArgs(trailingOnly=TRUE)
if (length(args)>1L) stop("Usage: Rscript --vanilla scripts/demo.R [new-file.sqlite]")
path <- if (length(args)) args[[1]] else ".local/demo.sqlite"
create_demo(path)
message("Created ",normalizePath(path,winslash="/"))
