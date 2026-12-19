source("src/load.R")
source("src/ui.R")

test_inventory_seeding <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  ctx <- list(channel="shiny",client="Inventory seeding test")
  save <- function(kind,...) {
    draft <- preview_operation(db,list(kind=kind,...))
    commit_operation(db,draft$draft_id,new_id(db),ctx)
  }
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Flask",unit="flask",area_cm2=25,area_source="Fixture")$entity_id
  root <- save("register_group",label="Root",quantity=2L,cell_line_id=line,vessel_id=vessel,
               started_on="2026-01-01")$entity_id
  out <- function(label,mode,dose,quantity=1L,...) list(label=label,vessel_id=vessel,quantity=quantity,
    mode=mode,dose=dose,...)
  transfer <- save("passage",group_id=root,harvested=1L,occurred_at="2026-01-02",
    count_mode="live",concentration=1000,volume_ml=10,outputs=list(
      out("Adherent","ratio",10,2L),
      out("Suspension","live_cells",600,2L,culture_mode="suspension",volume_per_vessel_ml=3),
      out("Unknown","live_cells",100,culture_mode="suspension"),
      out("Target","live_cells_ml",75,culture_mode="suspension")))
  save("split_group",group_id=transfer$children[[1]]$group_id,occurred_at="2026-01-03",
       outputs=list(list(label="Separated",quantity=1L)))
  suspension <- transfer$children[[2]]$group_id
  save("split_group",group_id=suspension,occurred_at="2026-01-03",
       outputs=list(list(label="Aliquot",quantity=1L)))
  server <- function(input,output,session) mount_workspace(input,output,session,db,"UTC")
  testServer(server,{
    session$setInputs(inventory="active",search="")
    check <- function(label,value=NULL,unit=NULL,observed=FALSE) {
      session$setInputs(search=label)
      for (view in c("grid","list")) {
        session$setInputs(culture_view=view)
        has <- function(text) grepl(text,output$current_table$html,fixed=TRUE)
        stopifnot(has('data-quick-action="observe"'),has("Seeding density")==(!is.null(value) && !observed),
                  has("No observation")==is.null(value))
        if (!is.null(value)) stopifnot(has(as.character(cell_count(value))),has(unit))
      }
    }
    check("Root")
    check("Adherent")
    check("Separated")
    check("Suspension",200,"live cells/mL")
    check("Aliquot",200,"live cells/mL")
    check("Unknown")
    check("Target",75,"live cells/mL")
    stopifnot(query(db,"SELECT count(*) AS n FROM observations")$n==0L)
    save("observe",group_id=transfer$children[[1]]$group_id,occurred_at="2026-01-04",
         scope="representative",confluence_pct=42)
    session$elapse(1000)
    session$setInputs(search="Adherent")
    for (view in c("grid","list")) {
      session$setInputs(culture_view=view)
      stopifnot(grepl("42%",output$current_table$html,fixed=TRUE))
    }
    reading <- save("observe",group_id=suspension,occurred_at="2026-01-03",live_cells_ml=0,
                    volume_per_vessel_ml=5)
    session$elapse(1000)
    check("Suspension",0,"live cells/mL",observed=TRUE)
    commit_void(db,preview_void(db,reading$event_id),editor="Reviewer",reason="Duplicate")
    session$elapse(1000)
    check("Suspension",200,"live cells/mL")
  })
}

test_inventory_seeding()
cat("PASS: grid and list show seeding density only for unobserved suspension cultures, including after Void.\n")
