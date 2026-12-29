# Load into the caller's environment, including Shiny Server's per-app environment.
for (module in c("transport", "calculations", "storage", "destination_edits", "contracts", "event_dates", "branching", "inventory", "corrections", "lifecycle", "references", "service", "lineage", "ended", "compare", "plans", "plan_amounts", "plan_links", "plan_shift", "plan_batch", "browser_session",
                 "export_scope", "export_fields", "export", "review", "search_events", "search_inventory", "search_records",
                 "backup_store", "backup_restore", "ai_settings", "ai_http", "ai_client",
                 "mcp_plans","help_content", "ai_context", "ai_tools", "ai_log", "ai_loop",
                 "record_edits","service_edits","void","branch_edit","history_plan","archive_records","archive","demo"))
  sys.source(file.path("src", paste0(module, ".R")), envir = environment())
