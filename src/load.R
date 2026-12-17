# Load into the caller's environment, including Shiny Server's per-app environment.
for (module in c("transport", "calculations", "storage", "destination_edits", "contracts", "event_dates", "branching", "inventory", "corrections", "lifecycle", "references", "service", "lineage", "compare", "plans", "plan_amounts", "plan_links", "plan_shift", "browser_session",
                 "export_scope", "export_fields", "export", "review", "backup_store", "backup_restore",
                 "record_edits","service_edits","void","branch_edit","history_plan","archive_records","archive","demo"))
  sys.source(file.path("src", paste0(module, ".R")), envir = environment())
