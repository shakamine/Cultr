# Route by operation ID so a group label or a changed dialog title cannot
# affect the section that opens.
operation_help <- function(kind) {
  switch(kind, register_group="register", split_group="split", end_treatment="treat",
    harvest_cells="harvest-cells", harvest_supernatant="collect", kind)
}

help_button <- function(topic=NULL,id=NULL) {
  tags$button(type="button",id=id,class="help-open",`aria-label`="Help",
    `aria-controls`="help_page",`aria-haspopup`="dialog",`data-help`=topic,
    tags$span(`aria-hidden`="true","?"))
}

help_title <- function(title,topic) tagList(tags$span(title),help_button(topic))

help_icon <- function(id) {
  paths <- c(
    start="M4 5q4-2 8 0 4-2 8 0v15q-4-2-8 0-4-2-8 0z M12 5v15",
    cultures="M3 10a9 5 0 1 0 18 0 9 5 0 1 0-18 0 M3 10v4a9 5 0 0 0 18 0v-4 M8 10h1m5-1h1",
    history="M3 10a9 9 0 1 1 1.7 7 M3 5v5h5 M12 7v5l4 2",
    lineage="M9 3h6v5H9z M12 8v4 M5 16v-4h14v4 M2 16h6v5H2z M16 16h6v5h-6z",
    plans="M4 5h16v16H4z M4 10h16 M8 3v4m8-4v4 M8 15h2m4 0h2",
    compare="M3 3v17h18 M6 15l4-5 4 3 6-8 M6 9l3-3",
    ask="M12 3H6a3 3 0 0 0-3 3v15l5-4h10a3 3 0 0 0 3-3v-2 M17 1l1.4 4.6L23 7l-4.6 1.4L17 13l-1.4-4.6L11 7l4.6-1.4Z",
    export="M5 15v5h14v-5 M12 16V3 M7 8l5-5 5 5",
    backup="M4 7a8 4 0 1 0 16 0 8 4 0 1 0-16 0 M4 7v10a8 4 0 0 0 16 0V7 M4 12a8 4 0 0 0 16 0",
    glossary="M6 3h14v18H6a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2 M4 19a2 2 0 0 1 2-2h14 M9 8h6m-6 4h4")
  tags$svg(width="19",height="19",viewBox="0 0 24 24",fill="none",stroke="currentColor",
    `stroke-width`="1.65",`stroke-linecap`="round",`stroke-linejoin`="round",
    `aria-hidden`="true",tags$path(d=paths[[id]]))
}

help_page <- function() {
  chapters <- help_content()
  link <- function(id,...) tags$button(type="button",`data-help-go`=id,...)
  contents <- lapply(names(chapters),function(id) {
    x <- chapters[[id]]
    div(class="help-chapter",
      link(id,help_icon(id),x$title),
      div(class="help-topics",hidden="hidden",lapply(names(x$topics),function(key)
        link(key,x$topics[[key]]$title))))
  })
  # Keep the guide outside the Shiny input tree. Only the active chapter
  # enters the document, even when Help is opened over an unfinished form.
  articles <- lapply(names(chapters),function(id) {
    x <- chapters[[id]]
    tags$template(id=paste0("help_chapter_",id),
      tags$h1(tabindex="-1",x$title),
      lapply(names(x$topics),function(key) {
        topic <- x$topics[[key]]
        tags$section(tags$h2(id=paste0("help_topic_",key),tabindex="-1",topic$title),topic$body)
      }))
  })
  tags$dialog(id="help_page",`aria-label`="Cultr Help",
    tags$header(div(class="help-bar",
      app_brand(),tags$span(class="help-name","Help"),
      tags$button(id="help_back",type="button",autofocus="autofocus","Back"))),
    div(class="help-layout",
      tags$button(id="help_menu",type="button",`aria-controls`="help_contents",
        `aria-expanded`="false","Contents",tags$span(id="help_current")),
      tags$nav(id="help_contents",`aria-label`="Contents",tags$strong("Contents"),contents),
      tags$article(id="help_article",`aria-label`="Help chapter")),
    articles)
}
