# Load into the caller's environment, including Shiny Server's per-app environment.
for (module in c("transport", "calculations", "storage", "contracts", "branching", "inventory", "corrections", "lifecycle", "references", "service", "lineage", "plans", "plan_links", "plan_shift", "plan_templates", "browser_session"))
  sys.source(file.path("src", paste0(module, ".R")), envir = environment())
