source("src/load.R")
source("src/ui.R")

test_ai_navigation <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  save <- function(kind,...) {
    draft <- draft_operation(db,list(kind=kind,...))
    commit_operation(db,draft$draft_id,new_id(db),list(channel="shiny",client="History test"))
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  register <- function() save("register_group",cell_line_id=line,vessel_id=vessel,
                              label="H11",quantity=1L,started_on="2026-01-01")
  archived <- register()$entity_id
  save("end",group_id=archived,occurred_at="2026-01-02",quantity=1L)
  commit_archive(db,archive_candidates(db,"UTC"),archived,"Test","UTC")
  voided <- register()
  commit_void(db,preview_void(db,voided$event_id))
  current <- register()$entity_id

  server <- function(input,output,session) {
    session$userData$ai_enabled <- TRUE
    withCallingHandlers(mount_workspace(input,output,session,db,"UTC"),warning=function(w) {
      if (startsWith(conditionMessage(w),"session$request doesn't currently simulate"))
        invokeRestart("muffleWarning")
    })
  }
  testServer(server,{
    session$setInputs(inventory="active",search="H11")
    previously <- output$current_table$html
    stopifnot(grepl(current,previously,fixed=TRUE))
    opened <- FALSE
    session$sendModal <- function(type,message) if (type=="show") opened <<- TRUE
    notices <- character()
    session$sendNotification <- function(type,message) {
      if (type=="show") notices <<- c(notices,message$html)
    }
    # The old chat links still use their original IDs, even after two label reuses.
    session$setInputs(ai_history_id=voided$entity_id)
    session$setInputs(ai_history_id="H11")
    stopifnot(!opened,!session$isClosed(),length(notices)==2L,
              all(grepl("no longer available",notices,fixed=TRUE)))
    session$setInputs(ai_history_id=archived)
    stopifnot(opened,grepl(paste0('data-history-id="',archived,'"'),output$source_records$html,fixed=TRUE),
              identical(output$current_table$html,previously),output$group_view=="inventory")
    session$setInputs(source_back=1L)
    session$setInputs(open_compare=list(id=current))
    session$setInputs(ai_history_id=archived)
    stopifnot(output$group_view=="compare",grepl(archived,output$source_records$html,fixed=TRUE))
  })
  cat("PASS: Ask Cultr opens archived History by ID, rejects stale links and preserves the current view.\n")
}
test_ai_navigation()
