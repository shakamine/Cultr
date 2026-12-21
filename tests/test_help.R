source("src/load.R")
source("src/ui.R")

test_help <- function() {
  guide <- help_content()
  stopifnot(identical(names(guide), c("start","cultures","history","lineage","plans",
                                    "compare","ask","export","backup","glossary")))
  topics <- do.call(c, unname(lapply(guide, function(x) x$topics)))
  keys <- c(names(guide), names(topics))
  stopifnot(!anyDuplicated(keys), all(grepl("^[a-z][a-z-]*$", keys)))
  operations <- c("register_group","observe","feed","note",branch_kinds,"treat",
                  setdiff(lifecycle_kinds, "correct"))
  stopifnot(all(vapply(operations, operation_help, "") %in% names(guide$cultures$topics)))
  regroup <- topics[[operation_help("split_group")]]
  stopifnot(regroup$title=="Regroup",grepl("Rename",as.character(regroup$body)),
            grepl("Add group",as.character(regroup$body)),grepl("reserved",as.character(regroup$body)))
  stopifnot(all(c("scope","entry") %in% names(guide$glossary$topics)),
            all(c("ai-server","models","privacy") %in% names(guide$ask$topics)),
            all(c("corrections","passage-number") %in% names(guide$history$topics)))
  stopifnot(all(c("note","void","plan-from-history") %in% keys))
  html <- as.character(help_page())
  links <- regmatches(html,gregexpr('data-help-go="[^"]*"',html))[[1]]
  stopifnot(setequal(links,sprintf('data-help-go="%s"',keys)))
  for (key in keys) {
    id <- if (key %in% names(guide)) "help_chapter_" else "help_topic_"
    stopifnot(grepl(sprintf('id="%s%s"',id,key),html,fixed=TRUE))
  }
}
test_help()
cat("PASS: Help chapter links, topic targets and record form destinations.\n")
