# Load into the caller's environment, including Shiny Server's per-app environment.
for (module in c("transport", "calculations", "storage", "contracts", "branching", "lifecycle", "service", "browser_session"))
  sys.source(file.path("src", paste0(module, ".R")), envir = environment())
