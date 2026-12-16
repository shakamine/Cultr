# Cards and list rows share one form. Only the chosen operation contributes
# fields to the save, even if a hidden panel still contains an earlier value.
feed_fields <- function(db,r) {
  tagList(medium_input(recent_media(db),label="Medium used (optional)",value=r$medium),
          checkboxInput("washed","Washed"))
}

observation_fields <- function(r) {
  tagList(selectInput("scope","Observation scope",c("Representative"="representative",
            "Group estimate"="group_estimate"),selectize=FALSE),
          quantity_input("sampled_quantity","Vessels observed",NA,r$quantity),
          selectInput("value_basis","Value basis",c("Estimate"="estimate","Measured"="measured"),selectize=FALSE))
}

quick_observation_visible <- "!input.quick_feed || input.confluence_pct != null"

quick_inputs <- function(db,r,zone,feed,queue,day=NULL) {
  previous <- if (!is.null(r$last_observed_at))
    paste0("Last · ",r$last_confluence_pct,"% · ",relative_time(r$last_observed_at,zone))
  else "No previous observation"
  div(class="quick-entry wide-field",
    # Bind the visible form's group alongside its readings in Shiny.
    tags$input(type="text",id="quick_group_id",value=r$id,readonly=NA,hidden=NA),
    div(class="quick-context",
        tags$span(paste(c(r$cell_line,r$clone,short_passage(r),paste(r$quantity,"×",r$vessel)),collapse=" · ")),
        tags$time(class="quick-day",day %||% format(Sys.time(),"%Y-%m-%d",tz=zone))),
    div(class="quick-reading",confluence_slider("confluence_pct","Confluence",optional=TRUE),
        tags$small(class="field-hint",previous)),
    div(class="quick-feed",
        checkboxInput("quick_feed",tagList(culture_icon("feed"),"Feed"),feed),
        tags$small(class="field-hint",paste("Last feed ·",relative_time(r$last_feed_at,zone,days_only=TRUE)))),
    conditionalPanel("input.quick_feed",field_grid(feed_fields(db,r))),
    tags$details(class="quick-details extra-fields",tags$summary("More details"),
      field_grid(wide_field(textAreaInput("note","Notes",rows=2)),
        performed_input(zone,day),operator_input(),
        conditionalPanel(quick_observation_visible,class="wide-field",field_grid(observation_fields(r))))),
    if (length(queue)) div(class="quick-continue",
      checkboxInput("quick_next",paste("Continue to",queue[[1]]$label),!is.null(day))))
}

ongoing_treatments_ui <- function(r,zone) {
  entries <- r$ongoing_treatments
  if (!length(entries)) return(NULL)
  div(class="ongoing-strip",
    lapply(entries,function(t) tags$span(culture_icon("treat",inline=TRUE),t$treatment,
                                         tags$time(datetime=t$occurred_at,local_time(t$occurred_at,zone)))),
    culture_action("end_treatment","End treatment",class="group-link"))
}

end_treatment_inputs <- function(r,zone) {
  entries <- r$ongoing_treatments
  ids <- vapply(entries,`[[`,"","id")
  labels <- vapply(entries,function(t) paste(t$treatment,local_time(t$occurred_at,zone),sep=" · "),"")
  repeated <- duplicated(labels) | duplicated(labels,fromLast=TRUE)
  labels[repeated] <- paste(labels[repeated],substr(ids[repeated],1,8),sep=" · ")
  tagList(wide_field(checkboxGroupInput("treatment_ids","Ongoing treatments",
          stats::setNames(ids,labels),selected=if (length(ids)==1L) ids)),
          performed_input(zone),record_notes())
}
