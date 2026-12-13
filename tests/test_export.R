source("src/load.R")

test_export <- function() {
  db <- open_database(":memory:")
  on.exit(DBI::dbDisconnect(db))
  call <- function(tool,...) dispatch_tool(db,tool,object(...),list(channel="shiny",client="Fixture"))
  save <- function(kind,...) {
    draft <- call("preview_operation",operation=list(kind=kind,...))
    call("commit_operation",draft_id=draft$draft_id,request_id=new_id(db))
  }
  invalid_request <- function(expr) tryCatch({force(expr); FALSE},cultr_error=function(e) TRUE)
  line <- save("register_cell_line",name="Example")$entity_id
  vessel <- save("register_vessel",name="Fixture",unit="dish",area_cm2=10)$entity_id
  zone <- "America/New_York"
  note <- "Private \u03bcL [link](dest) <strong> & *text*\n# Heading"
  group <- save("thaw",label="Orion-04",quantity=1L,cell_line_id=line,vessel_id=vessel,vials=1L,
    occurred_at="2026-05-02T01:00:00Z",note=note,performed_by="PrivateOperator")
  id <- group$entity_id
  stopifnot(invalid_request(export_snapshot(db,character())),
    invalid_request(export_snapshot(db,c(id,"missing"))),
    invalid_request(export_snapshot(db,id,"future")),
    invalid_request(export_snapshot(db,id,fields=list(notes=TRUE))),
    invalid_request(export_snapshot(db,id,fields=modifyList(export_defaults(),list(notes=1L)))))
  for (n in list(NULL,0,-2,"1",0.7,Inf,NA_real_,c(1,2)))
    stopifnot(invalid_request(export_snapshot(db,id,"previous",n)))

  # One record and no edges must still serialize as arrays. Lab dates
  # near midnight can differ from the date of the original instant in UTC.
  execute(db,"PRAGMA query_only=ON")
  before <- export_snapshot(db,c(id,id),zone=zone)
  preview <- export_summary(before)
  raw <- export_text(before,"json")
  data <- decode(raw)
  md <- export_text(before,"markdown")
  stopifnot(invalid_request(export_text(before,1)),invalid_request(export_text(before,"unknown")),
    data$format_version=="1.0",data$time_zone==zone,grepl("Z$",data$exported_at),
    identical(data$selection$group_ids,list(id)),identical(data$selection$fields,export_defaults()),
    length(data$groups)==1L,data$groups[[1]]$id==id,identical(data$links,list()),
    length(data$records)==1L,identical(data$records[[1]]$applies_to,list(id)),
    data$records[[1]]$id==group$event_id,nzchar(data$records[[1]]$recorded_at),
    data$records[[1]]$note==note,!grepl("PrivateOperator",raw),
    preview$count==1L,identical(preview$dates,list("2026-05-01","2026-05-01")),
    !grepl("Private",json(preview)),!anyDuplicated(names(data$guide)),
    !grepl("<strong>",md,fixed=TRUE),grepl("&lt;strong&gt; &amp;",md,fixed=TRUE),
    grepl("\\[link\\](dest)",md,fixed=TRUE),grepl("<br>\\# Heading",md,fixed=TRUE),
    grepl("Thaw · Orion-04 · 2026-05-02T01:00:00Z",md,fixed=TRUE))
  execute(db,"PRAGMA query_only=OFF")
  save("observe",group_id=id,occurred_at="2026-05-04",scope="representative",
       sampled_quantity=1L,confluence_pct=49)
  save("correct",group_id=id,event_id=group$event_id,field="note",
       replacement_note="NewMemo",reason="PrivateReason")
  # A later commit must never change the download for an existing preview.
  stopifnot(identical(raw,export_text(before,"json")),identical(md,export_text(before,"markdown")))
  flags <- modifyList(export_defaults(),list(notes=FALSE,corrections=TRUE))
  after <- export_snapshot(db,id,"previous",12345,flags,zone)
  summary <- export_summary(after)
  stopifnot(length(after$records)==2L,after$records[[2]]$occurred_at=="2026-05-04",
    summary$count==2L,identical(summary$dates,list("2026-05-01","2026-05-04")),
    sum(vapply(summary$breakdown,'[[',1L,"count"))==summary$count,
    !grepl("Private|NewMemo",export_text(after,"json")),
    !grepl("Private|NewMemo",export_text(after,"markdown")))
}
test_export()
cat("PASS: export snapshots, preview dates, exclusions, JSON arrays and Markdown literals.\n")
