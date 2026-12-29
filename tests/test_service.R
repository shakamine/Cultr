source("src/load.R")
path <- tempfile(fileext = ".sqlite")
db <- open_database(path)
fixture <- decode(paste(readLines("tests/fixtures/culture.json"), collapse = ""))
ctx <- list(channel = "shiny", client = "Service test")
mcp <- list(channel = "mcp", client = "MCP test")
call_tool <- function(name, args = object(), context = ctx) dispatch_tool(db, name, args, context)
pre <- function(kind, fields) call_tool("preview_operation", list(operation = c(list(kind = kind), fields)))
save <- function(draft, key = new_id(db), context = ctx)
  call_tool("commit_operation", list(draft_id = draft$draft_id, request_id = key), context)
code_is <- function(code, expr) {
  err <- tryCatch({ force(expr); NULL }, cultr_error = identity)
  stopifnot(inherits(err, "cultr_error"), identical(err$code, code))
}
stopifnot(identical(mcp_catalog("read"),read_catalog),identical(mcp_catalog("full"),catalog),
          is.null(mcp_catalog("off")),inherits(try(mcp_catalog("typo"),silent=TRUE),"try-error"))
line_draft <- pre("register_cell_line", fixture$cell_line)
stopifnot(query(db,"SELECT unixepoch(expires_at)-unixepoch(created_at) AS ttl FROM operation_drafts")$ttl==1800L)
lines <- save(line_draft)
vessel <- save(pre("register_vessel", fixture$vessel))
for (source_only in c("1234567", "memo"))
  code_is("VALIDATION_ERROR", pre("register_group", c(fixture$group,
    list(cell_line_id=lines$entity_id, vessel_id=vessel$entity_id, passage_source=source_only))))
for (bad_name in c("\u3000", "\u00a0", "Two\nlines", "Two\tcolumns"))
  code_is("VALIDATION_ERROR", pre("register_cell_line", list(name=bad_name)))
text <- pre("register_cell_line", list(name="\u3000Example\u00a0", source="\u00a0",
                                       note=" One\r\nTwo\rThree "))$operation
stopifnot(text$name=="Example", is.null(text$source), text$note=="One\nTwo\nThree")
group <- save(pre("register_group", c(fixture$group, list(cell_line_id = lines$entity_id,
                                                          vessel_id = vessel$entity_id))))
code_is("CONFLICT", pre("register_group", list(label=paste0(fixture$group$label,"\u3000"),
  cell_line_id=lines$entity_id,vessel_id=vessel$entity_id,quantity=1L)))
id <- group$entity_id
# Messages use form labels while callers can still identify the original input.
check_input <- function(op,key,pattern) {
  err <- tryCatch(call_tool("preview_operation",list(operation=op),mcp),cultr_error=identity)
  stopifnot(inherits(err,"cultr_error"),err$code=="VALIDATION_ERROR",identical(err$field,key),
            grepl(pattern,err$message),!grepl(paste0("\\b",key,"\\b"),err$message))
}
output <- list(label="North",vessel_id=vessel$entity_id,quantity=1L,mode="live_cells",dose=0)
passage <- list(kind="passage",group_id=id,occurred_at="2026-12-01",harvested=1L,outputs=list(output))
check_input(passage,"dose",'Destination "North".*Live cells per vessel.*greater than 0')
passage$outputs[[1]]$mode <- "ratio"
check_input(passage,"dose",'Destination "North".*Split ratio.*greater than 0')
check_input(list(kind="correct",group_id=id,event_id=group$event_id,field="quantity",
                 replacement_quantity=-1L),"replacement_quantity","Vessel quantity.*whole number from 1 to 1,000,000")
check_input(list(kind="register_vessel",name="Example",unit="dish",area_cm2=-1),
            "area_cm2","Culture area.*greater than 0")
criteria <- list(group_id = id)
group_inputs <- c(fixture$observation, criteria)
obs <- pre("observe", group_inputs)
stale <- pre("feed", c(fixture$feed, criteria))
saved <- save(obs, "observation-1", mcp)
stopifnot(identical(saved, save(obs, "observation-1", mcp)))
code_is("CONFLICT", save(stale))
code_is("CONFLICT", save(stale, "observation-1"))
code_is("CONFLICT", save(obs, "another-key"))
save(pre("feed", c(fixture$feed, criteria)))
code_is("VALIDATION_ERROR", pre("observe", modifyList(group_inputs, list(sampled_quantity = 6))))
code_is("VALIDATION_ERROR", pre("observe", modifyList(group_inputs, list(scope = "unknown"))))
code_is("VALIDATION_ERROR", pre("observe", modifyList(group_inputs, list(confluence_pct = 101))))
code_is("VALIDATION_ERROR", pre("observe", c(group_inputs, list(sql = "unknown"))))
code_is("VALIDATION_ERROR", pre("feed", c(criteria, list(medium = "X", occurred_at = "2026-02-30T18:00:00Z"))))
code_is("VALIDATION_ERROR", call_tool("list_cultures", list(limit = 101)))
code_is("VALIDATION_ERROR", call_tool("get_reference_data", list(unknown = "X")))
code_is("CONFLICT", pre("register_cell_line", fixture$cell_line))
rows <- call_tool("list_cultures", list(search = "example"))$cultures
stopifnot(length(rows) == 1L, rows[[1]]$quantity == 5L, rows[[1]]$revision == 3L,
          is.null(rows[[1]]$last_scope), rows[[1]]$last_confluence_pct == 60,
          rows[[1]]$start_precision == "date", is.null(rows[[1]]$started_at), is.null(rows[[1]]$passage))
events <- call_tool("get_culture_history", criteria)$events
stopifnot(length(events) == 3L)
ob <- Filter(function(e) e$kind == "observe", events)[[1]]
stopifnot(!any(c("sampled_quantity","scope","value_basis") %in% names(ob)), ob$target_quantity == 5L, ob$channel == "mcp",
          ob$confluence_pct == 60, ob$revision_before == 1L)
# Simulate a failure after mutating the group. Everything, including the audit receipt, must roll back.
before <- change_version(db)
bad <- pre("feed", c(fixture$feed, criteria))
DBI::dbExecute(db, "CREATE TEMP TRIGGER fail_result BEFORE INSERT ON operation_results BEGIN SELECT RAISE(ABORT, 'test failure'); END")
stopifnot(inherits(try(save(bad, "retry-after-failure"), silent = TRUE), "try-error"))
stopifnot(change_version(db) == before, length(call_tool("get_culture_history", criteria)$events) == 3)
DBI::dbExecute(db, "DROP TRIGGER fail_result")
save(bad, "retry-after-failure")
DBI::dbDisconnect(db)
db <- open_database(path)
stopifnot(length(call_tool("list_cultures")$cultures) == 1L,
          call_tool("get_operation_result", list(request_id = "observation-1"))$result$event_id == saved$event_id,
          nrow(DBI::dbGetQuery(db, "PRAGMA foreign_key_check")) == 0)
DBI::dbDisconnect(db)
cat("PASS: masters, five dishes, observation scope, feed, history, replay, conflict, rollback and reopen.\n")
