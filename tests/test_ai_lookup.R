source("src/load.R")

test_ai_lookup <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  save <- function(kind,...) {
    draft <- draft_operation(db,list(kind=kind,...))
    commit_operation(db,draft$draft_id,new_id(db),list(channel="shiny",client="Lookup test"))
  }
  line <- save("register_cell_line",name="Fixture")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  original <- save("register_group",cell_line_id=line,vessel_id=vessel,quantity=2L,
                   started_on="2026-01-01",label="A1")$entity_id
  first <- save("observe",group_id=original,occurred_at="2026-01-02",confluence_pct=35)
  split <- save("split_group",group_id=original,occurred_at="2026-01-03",
                outputs=list(list(label="B1",quantity=1L)))
  save("observe",group_id=original,occurred_at="2026-01-04",confluence_pct=0)
  save("correct",group_id=original,event_id=first$event_id,field="confluence_pct",replacement_pct=53)
  passage <- save("passage",group_id=original,occurred_at="2026-01-05",harvested=1L,
                  outputs=list(list(label="A1",vessel_id=vessel,quantity=1L,mode="ratio",dose=2)))
  execute(db,"PRAGMA query_only=ON")

  check <- function(id,label,status,day,pct) {
    fields <- list("id","label","status","last_observed_at","last_confluence_pct")
    args <- object(group_id=id,status="all",fields=fields,limit=1L)
    result <- ai_tool_result(db,"list_cultures",args)
    expected <- list(id=id,label=label,status=status,last_observed_at=day,last_confluence_pct=pct)
    content <- decode(result$content)
    stopifnot(!result$incomplete,identical(result$count,1L),identical(content$cultures,list(expected)),
              is.null(content$possible_next_offset),
              identical(result$references,list(list(group_id=id,label=label))))
  }
  # The split inherits the corrected reading. The later zero belongs only to the original A1.
  check(split$children[[1]]$group_id,"B1","active","2026-01-02",53L)
  check(original,"A1","ended","2026-01-04",0L)
  check(passage$children[[1]]$group_id,"A1","active",NULL,NULL)

  active <- ai_tool_result(db,"list_cultures",object(group_id=original))
  stopifnot(!active$incomplete,identical(active$count,0L),
            identical(decode(active$content)$cultures,list()),!length(active$references))
  cat("PASS: exact AI group lookups, corrected split readings and reused labels.\n")
}
test_ai_lookup()
