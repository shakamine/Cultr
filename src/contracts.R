string_field <- function(max = 120L, description = NULL, values = NULL, pattern = NULL) {
  s <- list(type = "string", minLength = 1L, maxLength = max)
  if (!is.null(description)) s$description <- description
  if (!is.null(values)) s$enum <- as.list(values)
  if (!is.null(pattern)) s$pattern <- pattern
  s
}
int_field <- function(min = 1L, max = 1000000L) list(type = "integer", minimum = min, maximum = max)
id_field <- string_field(32L, pattern = "^[a-f0-9]{32}$")
request_field <- string_field(96L, pattern = "^[A-Za-z0-9._:-]+$")
instant_field <- string_field(25L, "ISO 8601 date and time with Z or a numeric offset. Optional seconds are discarded.")
performed_field <- string_field(25L, paste("Local date YYYY-MM-DD, or", instant_field$description))
date_field <- string_field(10L, "Calendar date, YYYY-MM-DD.")
note_fields <- list(note = string_field(2000L), performed_by = string_field())
confluence_field <- list(type = "number", minimum = 0L, maximum = 100L)
optional_confluence <- c(confluence_field, list(description = paste(
  "If supplied, also save one separate representative observation with estimated value basis.",
  "The note belongs only to the primary record.")))
operation_schema <- function(kind, fields, required) {
  schema_object(c(list(kind = string_field(values = kind)), fields), c("kind", required))
}

vessel_units <- c("dish", "plate", "flask")
operation_schemas <- list(
  register_cell_line = operation_schema("register_cell_line", list(name = string_field(),
    clone = string_field(), source = string_field(300L), note = string_field(2000L)), "name"),
  register_vessel = operation_schema("register_vessel", list(name = string_field(),
    unit = string_field(values = vessel_units), area_cm2 = list(type = "number", exclusiveMinimum = 0),
    area_source = string_field(300L)), c("name", "unit")),
  register_group = operation_schema("register_group", c(list(label = string_field(), cell_line_id = id_field,
    vessel_id = id_field, quantity = int_field(), passage = int_field(0L),
    started_at = instant_field, started_on = date_field, medium = string_field(),
    treatment = string_field(), location = string_field()), note_fields),
    c("label", "cell_line_id", "vessel_id", "quantity")),
  observe = operation_schema("observe", c(list(group_id = id_field, occurred_at = performed_field,
    scope = string_field(values = c("representative", "group_estimate")), sampled_quantity = int_field(),
    confluence_pct = confluence_field,
    value_basis = string_field(values = c("estimate", "measured"))), note_fields),
    c("group_id", "occurred_at", "confluence_pct")),
  feed = operation_schema("feed", c(list(group_id = id_field, occurred_at = performed_field,
    medium = string_field(), confluence_pct = optional_confluence), note_fields), c("group_id", "occurred_at")),
  note = operation_schema("note", c(list(group_id = id_field, occurred_at = performed_field),
    note_fields), c("group_id", "occurred_at", "note"))
)
for (type in c("cell_line","vessel")) {
  original <- operation_schemas[[paste0("register_",type)]]
  kind <- paste0("edit_",type)
  operation_schemas[[kind]] <- operation_schema(kind,
    c(list(reference_id=id_field,reason=string_field(2000L)),original$properties[-1]),
    c("reference_id",setdiff(unlist(original$required),"kind")))
}
positive_field <- list(type = "number", exclusiveMinimum = 0)
nonnegative_field <- list(type = "number", minimum = 0)
array_field <- function(items, min = 1L, max = 50L) list(type = "array", minItems = min, maxItems = max, items = items)
destination <- schema_object(list(label = string_field(), vessel_id = id_field, quantity = int_field(),
  mode = string_field(values = c("ratio", "live_cells")), dose = positive_field, medium = string_field(),
  treatment = string_field(), location = string_field()), c("label","vessel_id","quantity","mode"))
inherited_destination_fields <- c("medium","location")
for (field in inherited_destination_fields) {
  destination$properties[[field]]$minLength <- 0L
  destination$properties[[field]]$description <- "Omit to inherit from the source. Use an empty string to clear."
}
split_destination <- schema_object(list(label = string_field(), quantity = int_field()), c("label","quantity"))
source_fields <- list(group_id = id_field, occurred_at = performed_field)
operation_schemas$register_group$properties$seed_live_per_unit <- nonnegative_field
operation_schemas$passage <- operation_schema("passage", c(source_fields, list(harvested = int_field(),
  destination_passage = int_field(0L),
  additional_pooled_sources = array_field(schema_object(list(group_id=id_field, harvested=int_field()), c("group_id","harvested"))),
  volume_ml = positive_field, consumed_ml = nonnegative_field, count_mode = string_field(values=c("live","total")),
  concentration = nonnegative_field, viability_pct = list(type="number",minimum=0,maximum=100),
  uncorrected_dilution = list(type="number",minimum=1), instrument = string_field(), counted_at = instant_field,
  outputs = array_field(destination)), note_fields), c(names(source_fields),"harvested","outputs"))
operation_schemas$split_group <- operation_schema("split_group", c(source_fields,list(outputs=array_field(split_destination)),note_fields),
  c(names(source_fields),"outputs"))
operation_schemas$treat <- operation_schema("treat", c(source_fields,list(
  treatment=string_field(description="One treatment entry. Repeated treatments are separate events."),
  confluence_pct=optional_confluence),
  note_fields),c(names(source_fields),"treatment"))

lifecycle_schema <- function(kind, fields, required) {
  operation_schema(kind, c(source_fields, fields, note_fields), c(names(source_fields), required))
}
vial_fields <- list(cells_per_vial=positive_field, wells_per_vial=positive_field,
                    confluence_pct=list(type="number",minimum=0,maximum=100))
operation_schemas$freeze <- lifecycle_schema("freeze", c(list(quantity = int_field(), label = string_field(),
  vials = int_field(), storage_location = string_field()),
  vial_fields), c("quantity", "vials"))
operation_schemas$thaw <- operation_schema("thaw", c(list(stock_id = id_field,
  external_source = string_field(300L, "Label, lot or origin of vials held outside Cultr."),
  cell_line_id = id_field, passage = int_field(0L), occurred_at = performed_field,
  vials = int_field(), label = string_field(), vessel_id = id_field, quantity = int_field(),
  medium = string_field(), treatment = string_field(), location = string_field()), note_fields),
  c("occurred_at", "vials", "label", "vessel_id", "quantity"))
operation_schemas$thaw$oneOf <- list(
  list(required = list("stock_id"), `not` = list(anyOf = lapply(c("external_source","cell_line_id","passage"),
    function(key) list(required=list(key))))),
  list(required = list("cell_line_id"), `not` = list(required=list("stock_id"))))
harvest_kinds <- c("harvest_cells","harvest_supernatant")
volume_display <- string_field(values=c("mL","uL"),description="Display unit only. Submit numeric volumes in mL.")
for (kind in harvest_kinds) {
  operation_schemas[[kind]] <- lifecycle_schema(kind, list(quantity=int_field(),label=string_field(),
    volume_ml=positive_field,display_volume_unit=volume_display),
    "quantity")
}
operation_schemas$end <- lifecycle_schema("end", list(quantity = int_field()), "quantity")
edit_labels <- c(scope="Observation scope",note="Note",confluence_pct="Confluence (%)",performed_by="Performed by",
  occurred_at="Performed at",value_basis="Value basis",
  medium="Medium",location="Culture location",treatment="Treatment",instrument="Counter or method",
  stock_label="Frozen stock label",storage_location="Freezer / box location",vial_contents="Contents per vial",
  sample_label="Sample label",volume_ml="Collected volume",external_source="External vial source",
  quantity="Vessel quantity", vials="Vial quantity", passage="Passage number",
  source_quantities="Harvested quantities", destination_quantities="Destination quantities",
  sampled_quantity="Sampled quantity")
quantity_rows <- array_field(schema_object(list(quantity=int_field()),"quantity"))
operation_schemas$correct <- operation_schema("correct", c(list(group_id = id_field, event_id = id_field,
  field = string_field(values = names(edit_labels)), replacement_note = string_field(2000L),
  replacement_pct = list(type = "number", minimum = 0, maximum = 100), reason = string_field(2000L),
  replacement_text=string_field(2000L), replacement_at=performed_field, replacement_volume_ml=positive_field,
  replacement_volume_unit=volume_display,
  replacement_quantity=int_field(), replacement_passage=int_field(0L),
  replacement_quantities=quantity_rows,
  clear_value=list(type="boolean",description="Set true to remove an optional value instead of supplying a replacement."),
  performed_by = string_field()),vial_fields), c("group_id", "event_id", "field"))

# A cleared top-level optional text field is equivalent to omitting it in either client.
operation_schemas <- lapply(operation_schemas,function(schema) {
  optional <- setdiff(names(schema$properties),unlist(schema$required))
  text_fields <- c("reason","medium","label","storage_location","area_source","external_source",
                   "performed_by","note","location","instrument","clone","source","treatment")
  for (field in intersect(optional,text_fields)) schema$properties[[field]]$minLength <- 0L
  schema
})

export_defaults <- function() list(notes=TRUE, treatment=TRUE, corrections=FALSE,
                                   operator=FALSE, storage=FALSE, plans=FALSE)
page_fields <- list(limit = int_field(1L, 100L), offset = int_field(0L, 100000000L))
define_tool <- function(name, description, properties, required = character()) {
  list(name = name, description = description, inputSchema = schema_object(properties, required))
}
culture_sorts <- c("Last observation · newest first"="last_observation_desc",
                   "Last observation · oldest first"="last_observation_asc",
                   "Time since start · longest first"="time_since_start_desc",
                   "Time since start · shortest first"="time_since_start_asc")
catalog <- list(
  list_cultures = define_tool("list_cultures", paste(
    "List active groups by default, newest observation first. All filters apply together before paging.",
    "Cell line and clone match exactly, ignoring case. Bounds on current passage and lab-local start date are inclusive.",
    "Unknown values sort last and are excluded only by a range on that field.",
    "Observations and treatments carry across splits. recent_treatments shows the latest two events.",
    "Use get_culture_history for all entries."),
    c(list(search = string_field(description = "Substring of the label, cell line, clone or location."),
           status = string_field(values = c("active","ended","all")),
           cell_line = string_field(), clone = string_field(),
           passage_min = int_field(0L), passage_max = int_field(0L),
           started_from = date_field, started_to = date_field,
           sort=string_field(values=unname(culture_sorts))), page_fields)),
  get_culture_history = define_tool("get_culture_history", "Read this branch's events oldest first (order asc) or newest first (desc). Includes earlier history across splits. history_group_id marks the branch and group_id owns the event.",
    c(list(group_id = id_field,order=string_field(values=c("asc","desc"))), page_fields), "group_id"),
  get_reference_data = define_tool("get_reference_data", "Read pages of masters, frozen stocks (including exhausted stocks), units and supported operations.",
    page_fields),
  get_review_snapshot = define_tool("get_review_snapshot", paste(
    "Read a Cultr export for IDs from list_cultures. Default scope is current. Use previous with passages or ancestors for earlier history.",
    "Set summary_only for groups, dates and event totals. Otherwise read 25 records by default.",
    "For subsequent calls repeat the selection and snapshot_id, using next_offset as offset.",
    "On CONFLICT discard earlier pages and restart without offset or snapshot_id."),
    c(list(group_ids=array_field(id_field,max=100L),
           scope=string_field(values=c("current","previous","ancestors")),
           passages=int_field(1L,.Machine$integer.max),
           fields=schema_object(lapply(export_defaults(),function(flag) list(type="boolean",default=flag))),
           summary_only=list(type="boolean",default=FALSE),
           snapshot_id=string_field(64L,"Required after page one. Can also pin the first page to a summary.",
                                    pattern="^[a-f0-9]{64}$")),page_fields),"group_ids"),
  preview_operation = define_tool("preview_operation", "Validate a proposed operation and return a durable draft and changes.",
    list(operation = list(oneOf = unname(operation_schemas))), "operation"),
  commit_operation = define_tool("commit_operation", "Commit one preview. Reuse the request ID after an uncertain response.",
    list(draft_id = id_field, request_id = request_field), c("draft_id", "request_id")),
  get_operation_result = define_tool("get_operation_result", "Look up a durable receipt by request ID.",
    list(request_id = request_field), "request_id")
)

invalid <- function(field, message) cultr_error("VALIDATION_ERROR", message, field)
normalize_text <- function(x) {
  trimws(gsub("\r\n?", "\n", enc2utf8(x)), whitespace = "[\\h\\v]")
}

single_line_separators <- "[[:cntrl:]\u2028\u2029]"

checked_text <- function(x, field, max_length) {
  if (!scalar_text(x)) invalid(field, "Expected text.")
  x <- normalize_text(x)
  if (nchar(x) > max_length) invalid(field, paste("Use at most", max_length, "characters."))
  if (tolower(field) %in% c("note", "notes", "replacement_note")) {
    if (grepl("[[:cntrl:]]", gsub("[\n\t]", "", x))) invalid(field, "Invalid text.")
  } else if (grepl(single_line_separators, x)) invalid(field, "Use a single line without tabs.")
  x
}

validate_string <- function(x, key, spec) {
  x <- checked_text(x, key, spec$maxLength)
  if (!nzchar(x) && identical(spec$minLength,0L)) return(NULL)
  if (!nzchar(x)) invalid(key, "Enter a value.")
  if (!is.null(spec$enum) && !x %in% unlist(spec$enum)) invalid(key, "Unsupported value.")
  if (!is.null(spec$pattern) && !grepl(spec$pattern, x)) invalid(key, "Invalid identifier.")
  x
}

validate_fields <- function(value, schema) {
  if (!is_object(value)) invalid("arguments", "Expected a JSON object with unique keys.")
  extra <- setdiff(names(value), names(schema$properties))
  if (length(extra)) invalid(extra[1], "Unknown field.")
  missing <- setdiff(unlist(schema$required), names(value))
  if (length(missing)) invalid(missing[1], "Required field is missing.")
  # Canonical field ordering makes hashes independent of JSON member order.
  result <- object()
  for (key in intersect(names(schema$properties), names(value))) {
    spec <- schema$properties[[key]]
    x <- value[[key]]
    if (!is.null(spec$oneOf)) {
      kind <- if (is_object(x)) x[["kind"]]
      if (!scalar_text(kind) || !kind %in% names(operation_schemas)) invalid("kind", "Unknown operation.")
      x <- validate_fields(x, operation_schemas[[kind]])
    } else if (identical(spec$type, "array")) {
      if (!is.list(x) || !is.null(names(x)) || length(x) < spec$minItems || length(x) > spec$maxItems)
        invalid(key, "Invalid number of rows.")
      if (identical(spec$items$type,"string")) {
        x <- lapply(x, validate_string, key=key, spec=spec$items)
      } else x <- lapply(x, validate_fields, schema = spec$items)
    } else if (identical(spec$type,"object")) {
      x <- validate_fields(x, spec)
    } else if (identical(spec$type,"boolean")) {
      if (!is.logical(x) || length(x)!=1L || is.na(x)) invalid(key,"Expected true or false.")
    } else if (identical(spec$type, "string")) {
      x <- validate_string(x, key, spec)
      # Preserve an explicit clear in the draft until source defaults are resolved.
      if (is.null(x) && key %in% inherited_destination_fields && identical(schema,destination)) x <- ""
      if (is.null(x)) next
    } else {
      if (!is.numeric(x) || length(x) != 1L || !is.finite(x)) invalid(key, "Expected a finite number.")
      if (x < (spec$minimum %||% -Inf) || x > (spec$maximum %||% Inf) ||
          (!is.null(spec$exclusiveMinimum) && x <= spec$exclusiveMinimum)) invalid(key, "Number is out of range.")
      if (spec$type == "integer") {
        if (x != floor(x)) invalid(key, "Expected a whole number.")
        x <- as.integer(x)
      }
    }
    result[[key]] <- x
  }
  result
}

calendar_date <- function(x, field) {
  if (!scalar_text(x)) invalid(field, "Expected a valid calendar date.")
  date <- suppressWarnings(as.Date(x, "%Y-%m-%d"))
  if (!grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", x) || is.na(date) || format(date, "%Y-%m-%d") != x)
    invalid(field, "Expected a valid calendar date.")
  x
}
utc_instant <- function(x, field) {
  pattern <- "^[0-9]{4}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?(Z|[+-]([01][0-9]|2[0-3]):[0-5][0-9])$"
  if (!grepl(pattern, x)) invalid(field, "Use YYYY-MM-DDTHH:MMZ or a numeric UTC offset.")
  calendar_date(substr(x, 1, 10), field)
  # Apply the explicit offset without relying on platform-specific %z parsing.
  offset <- if (endsWith(x, "Z")) "Z" else substring(x, nchar(x) - 5L)
  seconds <- if (offset == "Z") 0 else
    (if (substr(offset, 1, 1) == "-") -1 else 1) *
    (as.integer(substr(offset, 2, 3)) * 3600 + as.integer(substr(offset, 5, 6)) * 60)
  utc_now(as.POSIXct(substr(x, 1, 16), format = "%Y-%m-%dT%H:%M", tz = "UTC") - seconds)
}
