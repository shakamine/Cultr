source("src/load.R")

test_medium_order <- function() {
  zone <- "America/New_York"
  old_zone <- Sys.getenv("CULTR_TZ",unset=NA_character_)
  Sys.setenv(CULTR_TZ=zone)
  on.exit(if (is.na(old_zone)) Sys.unsetenv("CULTR_TZ") else Sys.setenv(CULTR_TZ=old_zone))
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db),add=TRUE)
  ctx <- list(channel="shiny",client="Medium order test")
  save <- function(kind,...) {
    draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
    dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
  }
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish")$entity_id
  stopifnot(identical(recent_media(db),character()))
  parent <- save("register_group",label="A",cell_line_id=line,vessel_id=vessel,quantity=2L,medium="Initial")$entity_id

  # Local times are 08:00, date only, 10:00 and 15:00. Feed X follows the
  # observation in entry order, so moving the observation to noon moves X past Y.
  observation <- save("observe",group_id=parent,occurred_at="2025-01-10T13:00Z",confluence_pct=90)$event_id
  save("feed",group_id=parent,occurred_at="2025-01-10",medium="X")
  feed <- save("feed",group_id=parent,occurred_at="2025-01-10T15:00Z",medium="Y")
  split <- save("split_group",group_id=parent,occurred_at="2025-01-10T20:00Z",
                outputs=list(list(label="B",quantity=1L)))
  child <- split$children[[1]]$group_id

  find <- function(rows,id) rows[[match(id,vapply(rows,`[[`,"","id"))]]
  check_state <- function(feed_order) {
    latest <- tail(feed_order,1L)
    inventory <- list_cultures(db,list())$cultures
    comparison <- compare_data(db,child,zone)$groups
    export <- export_snapshot(db,child,zone=zone)
    feeds <- Filter(function(e) e$kind=="feed",export$records)
    stopifnot(identical(recent_media(db),c("Y","X","Initial")),
              identical(vapply(feeds,`[[`,"","medium"),feed_order),
              identical(find(inventory,parent)$medium,latest),
              identical(find(inventory,child)$medium,latest),
              identical(find(comparison,child)$medium,latest),
              identical(find(export$groups,child)$entry_medium,latest))
  }
  check_impact <- function(preview,before,after) {
    changes <- Filter(function(i) i$group_id==child && i$metric=="Initial medium",preview$impact)
    stopifnot(length(changes)==1L,identical(changes[[1]]$previous,before),
              identical(changes[[1]]$replacement,after))
  }

  check_state(c("X","Y"))
  group <- group_snapshot(db,parent)
  form <- list(group=group,event_id=observation,version=change_version(db),
               target=edit_target(db,observation,group))
  values <- list(fields=list(list(field="occurred_at",replacement_at="2025-01-10T17:00Z")))
  preview <- review_edit(db,form,values)
  check_impact(preview,"Y","X")
  stopifnot(isTRUE(preview$required),change_version(db)==form$version)
  check_state(c("X","Y"))
  commit_edit(db,form,values,ctx)
  check_state(c("Y","X"))

  # Voiding the observation removes the time that placed X after Y.
  undo <- preview_void(db,observation)
  check_impact(undo,"X","Y")
  check_state(c("Y","X"))
  commit_void(db,undo)
  check_state(c("X","Y"))

  # Backdated entries count when saved. A correction replaces the old value
  # without promoting the edited event or its split descendants.
  thaw <- save("thaw",label="C",cell_line_id=line,vessel_id=vessel,quantity=1L,vials=1L,
               occurred_at="2025-01-02",medium="x")
  save("feed",group_id=thaw$entity_id,occurred_at="2025-01-03",medium="   ")
  stopifnot(identical(recent_media(db),c("x","Y","Initial")))
  save("correct",group_id=parent,event_id=feed$event_id,field="medium",replacement_text="Revised")
  stopifnot(identical(recent_media(db),c("x","Revised","Initial")))

  dest <- function(label,medium) list(label=label,vessel_id=vessel,quantity=1L,mode="ratio",medium=medium)
  passage <- save("passage",group_id=child,occurred_at="2025-01-11",harvested=1L,
                  outputs=list(dest("D","First"),dest("E","Second"),dest("F","")))
  stopifnot(identical(recent_media(db),c("Second","First","x")))
  commit_void(db,preview_void(db,passage$event_id))
  stopifnot(identical(recent_media(db),c("x","Revised","Initial")))

  # The two kinds of frozen stock share their own entry-ordered suggestions.
  source <- save("register_group",label="Stock source",cell_line_id=line,vessel_id=vessel,quantity=6L)$entity_id
  freeze <- function(name) save("freeze",group_id=source,quantity=1L,vials=1L,
                                occurred_at="2025-01-20",freezing_medium=name)
  stopifnot(!length(recent_freezing_media(db)))
  freeze("One")
  two <- freeze("Two")
  freeze("Three")
  freeze("Four")
  freeze("  ")
  stopifnot(identical(recent_freezing_media(db),c("Four","Three","Two")))
  earlier <- save("passage",group_id=child,occurred_at="2025-01-11",harvested=1L,
                  outputs=list(dest("D","")),freeze=list(vials=1L,freezing_medium=" three "))
  stopifnot(identical(recent_freezing_media(db),c("three","Four","Two")))
  save("correct",group_id=source,event_id=two$event_id,field="freezing_medium",replacement_text="Second")
  stopifnot(identical(recent_freezing_media(db),c("three","Four","Second")))
  save("correct",group_id=source,event_id=two$event_id,field="freezing_medium",clear_value=TRUE)
  stopifnot(identical(recent_freezing_media(db),c("three","Four","One")),
            identical(recent_media(db),c("x","Revised","Initial")))
  commit_void(db,preview_void(db,earlier$event_id))
  stopifnot(identical(recent_freezing_media(db),c("Four","Three","One")))

  # Prefer the selected line, fill unused slots from other lines, and keep
  # the most recent spelling within each line when the same name is reused.
  other <- save("register_cell_line",name="Example",clone="B")$entity_id
  x <- save("register_group",label="Other",cell_line_id=other,vessel_id=vessel,
            quantity=3L,medium="Different")$entity_id
  save("feed",group_id=x,occurred_at="2026-01-10",medium="REVISED")
  save("freeze",group_id=x,occurred_at="2026-01-11",quantity=1L,vials=1L,
       freezing_medium="New frozen")
  choices <- media_by_line(db)
  stopifnot(identical(recent_media(db,line),c("x","Revised","Initial")),
            identical(recent_media(db,other),c("REVISED","Different","x")),
            identical(recent_media(db,"unused"),recent_media(db)),
            identical(choices$default,as.list(recent_media(db))),
            identical(choices[[line]],as.list(recent_media(db,line))),
            identical(choices[[other]],as.list(recent_media(db,other))),
            identical(recent_freezing_media(db,line),c("Four","Three","One")),
            identical(recent_freezing_media(db,other),c("New frozen","Four","Three")))
}

test_medium_order()
cat("PASS: Recent media follow entry order and split groups inherit the last medium in time order.\n")
