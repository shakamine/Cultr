source("scripts/library.R")
use_cultr_library()
source("src/load.R")
s <- ai_defaults()
s$models <- list(list(id="localtest",label="Fixture",connection="local",model="good"))
s$profiles[[1]]$primary <- "localtest"
s$default <- "quick"
invisible(ai_settings(ai_runtime(),s))
db <- open_database(database_path())
today <- as.Date(Sys.time(),tz=display_zone())
id <- query(db,"SELECT id FROM culture_groups WHERE label='H13'")$id
invisible(plan_write(db,list(op="save",mode="new",name="Chat test",rows=list(
  list(kind="feed",group_id=id,day=as.character(today)),
  list(kind="feed",group_id=id),
  list(kind="thaw",day=as.character(today),destinations=list(list(planned_label="Future"))),
  list(kind="passage",group_id=id,day=as.character(today-1L))))))
# T24 inherits the second destination of T21's Passage through a later split.
save <- function(kind,...) {
  draft <- draft_operation(db,list(kind=kind,...))
  commit_operation(db,draft$draft_id,new_id(db),list(channel="shiny",client="Form test"))
}
ref <- group_snapshot(db,id)
t21 <- save("register_group",label="T21",cell_line_id=ref$cell_line_id,vessel_id=ref$vessel_id,
            quantity=1L,started_on=as.character(today-2L))$entity_id
test_output <- function(label,n) list(label=label,vessel_id=ref$vessel_id,quantity=n,mode="ratio",dose=3)
branches <- save("passage",group_id=t21,harvested=1L,occurred_at=as.character(today-1L),
                 outputs=list(test_output("T22",1L),test_output("T23",2L)))
invisible(plan_write(db,list(op="save",mode="new",rows=list(list(kind="passage",
  group_id=branches$children[[1]]$group_id,day=as.character(today),
  destinations=list(list(planned_label="Q01")),
  amounts=list(outputs=list(list(quantity=4L,mode="ratio",dose=3))))))))
split <- save("split_group",group_id=branches$children[[2]]$group_id,occurred_at=as.character(today),
              outputs=list(list(label="T24",quantity=1L)))
invisible(plan_write(db,list(op="save",mode="new",rows=list(list(kind="passage",
  group_id=split$children[[1]]$group_id,day=as.character(today),
  destinations=list(list(planned_label=""),list(planned_label="")))))))
stock <- query(db,"SELECT id FROM frozen_stocks WHERE label IS NULL")$id
t25 <- save("thaw",stock_id=stock,occurred_at=as.character(today-1L),vials=1L,
            label="T25",vessel_id=ref$vessel_id,quantity=1L)$entity_id
invisible(plan_write(db,list(op="save",mode="new",rows=list(
  list(kind="treat",group_id=t25,day=as.character(today)),
  list(kind="observe",group_id=t25,day=as.character(today))))))
DBI::dbDisconnect(db)
