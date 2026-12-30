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
positive_field <- list(type = "number", exclusiveMinimum = 0)
nonnegative_field <- list(type = "number", minimum = 0)
culture_fields <- list(culture_mode=string_field(values=c("adherent","suspension")),
  volume_per_vessel_ml=c(positive_field,list(description="Optional default medium volume per suspension vessel in mL.")))
suspension_reading <- list(
  live_cells_ml=c(nonnegative_field,list(description="Live cells/mL for a suspension group. On Feed or Treat, adds a separate observation.")),
  volume_per_vessel_ml=c(positive_field,list(description="Medium volume per vessel at this observation, in mL. Omit if unknown.")),
  viability_pct=list(type="number",minimum=0,maximum=100,
    description="Optional viability (%) for a suspension observation. Does not change the live cell count."))
observation_keys <- c("confluence_pct",names(suspension_reading))
optional_confluence <- c(confluence_field, list(description = paste(
  "If supplied, also save a separate observation.",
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
    treatment = string_field(), location = string_field()), culture_fields, note_fields),
    c("label", "cell_line_id", "vessel_id", "quantity")),
  observe = operation_schema("observe", c(list(group_id = id_field, occurred_at = performed_field,
    confluence_pct = confluence_field), suspension_reading, note_fields),
    c("group_id", "occurred_at")),
  feed = operation_schema("feed", c(list(group_id = id_field, occurred_at = performed_field,
    medium = string_field(), washed = list(type="boolean",default=FALSE),
    confluence_pct = optional_confluence), suspension_reading, note_fields), c("group_id", "occurred_at")),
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
operation_schemas$observe$oneOf <- list(list(required=list("confluence_pct")),list(required=list("live_cells_ml")))
array_field <- function(items, min = 1L, max = 50L) list(type = "array", minItems = min, maxItems = max, items = items)
destination <- schema_object(list(label = string_field(), vessel_id = id_field, quantity = int_field(),
  mode = string_field(values = c("ratio", "live_cells", "live_cells_ml", "live_cells_cm2"),
    description="Dose is a split denominator, live cells per vessel, live cells/cm² for adherent destinations or live cells/mL for suspension destinations."),
  dose = positive_field, medium = string_field(),
  treatment = string_field(), location = string_field(),
  end_treatment_ids = array_field(c(id_field,list(description=paste(
    "Original ongoing treatment IDs to end at this destination only. The other starts continue.",
    "On correction, an empty array restores all inherited starts."))),min=0L),
  ongoing = list(type="boolean",description=paste("Keep this destination's initial treatment active until End treatment. Defaults to false.",
    "A matching continuing treatment retains the original start."))),
  c("label","vessel_id","quantity","mode"))
inherited_destination_fields <- c("medium","location")
destination$properties <- c(destination$properties,culture_fields,
  list(clear_volume_per_vessel_ml=list(type="boolean",enum=list(TRUE),
    description="Set true to suppress the same-vessel default. Omit volume_per_vessel_ml when clearing it.")))
for (field in inherited_destination_fields) {
  destination$properties[[field]]$minLength <- 0L
  destination$properties[[field]]$description <- "Omit to inherit from the source. Use an empty string to clear."
}
split_destination <- schema_object(list(label = string_field(), quantity = int_field()), c("label","quantity"))
source_fields <- list(group_id = id_field, occurred_at = performed_field)
seed_keys <- c("seed_live_per_unit","seed_live_per_cm2","seed_live_per_ml")
seed_properties <- stats::setNames(lapply(seed_keys,function(key) nonnegative_field),seed_keys)
operation_schemas$register_group$properties <- c(operation_schemas$register_group$properties,seed_properties)
counter_fields <- list(count_mode = string_field(values=c("live","total")), concentration = nonnegative_field,
  volume_ml = positive_field, viability_pct = list(type="number",minimum=0,maximum=100),
  uncorrected_dilution = list(type="number",minimum=1), instrument = string_field(), consumed_ml = nonnegative_field)
counter_kinds <- c("passage","freeze","thaw")
operation_schemas$passage <- operation_schema("passage", c(source_fields, list(harvested = int_field(),
  retained_label=string_field(description=paste("Optional new name for the unharvested vessels of the primary source.",
    "Only for partial Passage. One output may then use the source's original label.")),
  destination_passage = int_field(0L),
  additional_pooled_sources = array_field(schema_object(list(group_id=id_field, harvested=int_field()), c("group_id","harvested")))),
  counter_fields, list(outputs = array_field(destination)), note_fields), c(names(source_fields),"harvested","outputs"))
operation_schemas$split_group <- operation_schema("split_group", c(source_fields,list(
  retained_label=string_field(description="New label for the original group. Omit to keep its name. Use outputs=[] for Rename alone."),
  outputs=array_field(split_destination,min=0L)),note_fields),
  c(names(source_fields),"outputs"))
operation_schemas$treat <- operation_schema("treat", c(source_fields,list(
  treatment=string_field(description="One treatment entry. Repeated treatments are separate events."),
  ongoing=list(type="boolean",default=FALSE,description="Keep this entry active until End treatment."),
  confluence_pct=optional_confluence),
  suspension_reading, note_fields),c(names(source_fields),"treatment"))
operation_schemas$end_treatment <- operation_schema("end_treatment", c(source_fields,list(
  treatment_ids=array_field(c(id_field,list(description="An ongoing_treatments entry ID for this group.")))),
  note_fields),c(names(source_fields),"treatment_ids"))

lifecycle_schema <- function(kind, fields, required) {
  operation_schema(kind, c(source_fields, fields, note_fields), c(names(source_fields), required))
}
vial_fields <- list(cells_per_vial=positive_field, wells_per_vial=positive_field,
                    confluence_pct=list(type="number",minimum=0,maximum=100))
freezing_fields <- list(freezing_medium=string_field(),volume_per_vial_ml=positive_field)
freezing_fields$freezing_medium$minLength <- 0L
stock_fields <- c(list(label=string_field(),vials=int_field(),storage_location=string_field()),freezing_fields,vial_fields)
operation_schemas$freeze <- lifecycle_schema("freeze",c(list(quantity=int_field()),stock_fields,counter_fields),
  c("quantity","vials"))
operation_schemas$passage$properties$freeze <- schema_object(stock_fields,"vials")
operation_schemas$thaw <- operation_schema("thaw", c(list(stock_id = id_field,
  external_source = string_field(300L, "Label, lot or origin of vials held outside Cultr."),
  cell_line_id = id_field, passage = int_field(0L), occurred_at = performed_field,
  vials = int_field(), label = string_field(), vessel_id = id_field, quantity = int_field(),
  cells_per_vial = nonnegative_field, medium = string_field(), treatment = string_field(), location = string_field()),
  culture_fields, counter_fields, note_fields),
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
edit_labels <- c(note="Note",confluence_pct="Confluence (%)",performed_by="Performed by",
  culture_mode="Culture mode",live_cells_ml="Live cells/mL",volume_per_vessel_ml="Volume per vessel (mL)",viability_pct="Viability (%)",
  occurred_at="Performed at",
  medium="Medium",washed="Washed",location="Culture location",treatment="Treatment",ongoing="Keep active",
  instrument="Counter or method",
  stock_label="Frozen stock label",storage_location="Freezer / box location",vial_contents="Contents per vial",
  freezing_medium="Freezing medium",volume_per_vial_ml="Volume per vial (mL)",
  sample_label="Sample label",volume_ml="Collected volume",external_source="External vial source",
  quantity="Vessel quantity", vials="Vial quantity", passage="Passage number",
  source_quantities="Harvested quantities", destination_quantities="Destination quantities",
  group_label="Group label",cell_line_id="Cell line",vessel_id="Vessel type",
  culture_start="Culture start",seed_live_per_unit="Initial live cells per vessel",
    seed_live_per_cm2="Initial live cells/cm²",seed_live_per_ml="Initial live cells/mL",
  initial_treatment="Initial treatment",cells_per_vial="Cells per vial (label)",
  measurement="Measurement",destinations="Destinations",freeze="Frozen stock")
quantity_rows <- array_field(schema_object(list(quantity=int_field()),"quantity"))
operation_schemas$correct <- operation_schema("correct", c(list(group_id = id_field, event_id = id_field,
  field = string_field(values = names(edit_labels),description=paste(
    "Choose one field of the original event. Use replacement_at for culture_start on registration or occurred_at on Thaw, Observe, Feed, Treat, End treatment or Note.",
    "For registration or Thaw, use replacement_text for group_label, location or initial_treatment and replacement_id for vessel_id or cell_line_id (registration or external Thaw only).",
    "Use replacement_value for one of seed_live_per_unit, seed_live_per_cm2 or seed_live_per_ml on registration or cells_per_vial on Thaw.",
    "For registration or Thaw use replacement_text for culture_mode. On observations use replacement_value for live_cells_ml, replacement_pct for viability_pct and replacement_volume_ml for volume_per_vessel_ml. Viability and volume accept clear_value.",
    "Use destination_changes for destinations on Passage or Split.",
    "Location corrections also apply to descendants created by Split within the same episode.")),
  replacement_note = string_field(2000L),
  replacement_pct = list(type = "number", minimum = 0, maximum = 100), reason = string_field(2000L),
  replacement_text=string_field(2000L), replacement_at=performed_field, replacement_volume_ml=positive_field,
  replacement_washed=list(type="boolean"), replacement_ongoing=list(type="boolean"),
  replacement_volume_unit=volume_display,
  replacement_quantity=int_field(), replacement_passage=int_field(0L),
  replacement_quantities=quantity_rows,
  replacement_id=id_field, replacement_value=nonnegative_field,
  replacement_measurement=c(schema_object(counter_fields),list(description=paste(
    "Replace the full measurement on Passage, Freeze or Thaw. Omitted previous measurement fields are cleared.",
    "Use clear_value to remove it."))),
  destination_changes=destination_change_schema(),
  replacement_freeze=c(schema_object(stock_fields,"vials"),list(description=paste(
    "Add or replace the entire frozen stock on a Passage. Omitted optional fields are cleared.",
    "Use clear_value to remove it if unused."))),
  clear_value=list(type="boolean",description="Set true to remove an optional value instead of supplying a replacement."),
  performed_by = string_field()),vial_fields), c("group_id", "event_id", "field"))
operation_schemas$void <- operation_schema("void",list(group_id=id_field,event_id=id_field,
  performed_by=string_field(),reason=string_field(2000L)),c("group_id","event_id"))
operation_schemas$void$description <- paste(
  "Permanently void an original record by its event ID and owning group ID.",
  "Inspect affected groups, balances and linked plans. Obtain explicit approval before committing.")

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
                   "Time since start · shortest first"="time_since_start_asc",
                   "Group label · A–Z"="label_asc")

# Each search domain returns its record ID and these columns by default.
# Notes and audit values require an explicit field selection.
search_defaults <- list(
  events=c("group_id","label","cell_line","day","kind","linked_labels","previous_label","replacement_label"),
  plans=c("plan_name","label","group_id","day","kind","status"),
  stocks=c("label","group_id","cell_line","day","remaining_vials"),
  samples=c("label","group_id","cell_line","day","material"),
  cell_lines=c("label","clone"), vessels=c("label","unit"),
  corrections=c("group_id","label","day","target_event_id","field"),
  voids=c("group_id","label","day","kind","previous_label","replacement_label"))

read_catalog <- list(
  list_cultures = define_tool("list_cultures", paste(
    "Read current group details and the latest observation, feed or treatment. Active groups by default, newest observation first.",
    "Use group_id for an exact match and status='all' to include ended groups. All filters apply together before paging.",
    "Filter suspension or adherent groups by culture_mode. Text search only matches names and locations.",
    "For the latest observation select fields id, label, last_observed_at, last_confluence_pct and/or last_live_cells_ml.",
    "Read both started_at and started_on for the start (timed or date-only). Cell line and clone match exactly, ignoring case. Bounds on passage and start date are inclusive.",
    "Unknown values sort last and are excluded only by a range on that field.",
    "Observations, feeds and treatments carry across splits. last_feed_kind identifies the source of last_feed_at (feed or passage).",
    "recent_treatments shows the latest two Treat records. ongoing_treatments includes active initial and inherited treatments. Use the returned IDs to end entries on this group.",
    "Use search_records for work within a date range."),
    c(list(group_id = id_field,
           search = string_field(description = "Substring of a current or former label, cell line, clone or location."),
           status = string_field(values = c("active","ended","all")),
           culture_mode = culture_fields$culture_mode,
           cell_line = string_field(), clone = string_field(),
           passage_min = int_field(0L), passage_max = int_field(0L),
           started_from = date_field, started_to = date_field,
           fields=array_field(string_field(values=c("id","label","cell_line","clone","passage","status",
             "vessel","vessel_id","quantity","quantity_unit","started_on","started_at","last_observed_at",
             "culture_mode","volume_per_vessel_ml","last_live_cells_ml","last_volume_per_vessel_ml","last_total_live_cells",
             "last_confluence_pct","last_feed_at","last_feed_kind","medium","treatment","recent_treatments",
             "ongoing_treatments","location"))),
           sort=string_field(values=unname(culture_sorts))), page_fields)),
  search_records = define_tool("search_records", paste(
    "Search one domain across all groups, including ended and archived groups. Use events for work performed,",
    "plans for scheduled items, corrections or voids for changes. Date bounds are inclusive lab days.",
    "For events and plans filter operations with kind (observe, feed, passage), never text search.",
    "Common fields: id, group_id, label, day, kind, cell_line. Events add group_label (alias of label), lab_time (local), occurred_at, linked_labels.",
    "Day N: request culture_day on observe events with the reading. Day 0 is the local culture start date. Null means unknown.",
    "For passage events request source_live_cells (Total source), source_vessel, vessels_before (single source only), vessels_harvested, pooled and destination_labels.",
    "A group filter includes incoming transfers. group_id is the owner. Count each event once, with pooled totals shared across sources.",
    "Feed/Treat: observation_event_id and observation_lab_time identify an observation saved together. Use ids for its reading.",
    "Plans have time, title, plan_name and status. For the latest reading use list_cultures.",
    "Filter a schedule by plan_id. Status applies to plans (pending, completed, canceled) or stocks (available, exhausted).",
    "For schedule dependencies match planned_outputs[].planned_id to planned_id across plans. Exclude canceled starts.",
    "cell_line must be the exact registered name, not a group label. Check lookup_hint on empty results.",
    "Start with compact matches. summary_only returns counts and available field names. Events include distinct_days across all matches.",
    "Use ids and fields for details, including note or excerpt.",
    "In events and voids, split_group and passage records that renamed the source include searchable previous_label and replacement_label."),
    c(list(domain=string_field(values=names(search_defaults)),
           search=string_field(240L,"Literal substring in names, notes and other text."),
           group_id=id_field,plan_id=id_field,ids=array_field(id_field,max=100L),
           day_from=date_field,day_to=date_field,kind=string_field(),status=string_field(),
           cell_line=string_field(),clone=string_field(),fields=array_field(string_field(48L)),
           summary_only=list(type="boolean")),page_fields),"domain"),
  get_culture_history = define_tool("get_culture_history", paste(
    "Read detailed events for this branch, oldest first (order asc) or newest first (desc). For the latest observation use list_cultures.",
    "Start with limit=5. Use this for pre-split history including feeds. Direct event search for a child excludes earlier parent records.",
    "history_group_id marks the branch and group_id owns the event."),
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
                                    pattern="^[a-f0-9]{64}$")),page_fields),"group_ids")
)

catalog <- c(read_catalog,list(
  preview_operation = define_tool("preview_operation", paste(
    "Preview a record and optional schedule links together. item_id links the main event, observation_item_id a companion.",
    "Match planned follow-ups and route pending source items by exact new destination labels.",
    "Omitted routes on a branch or ending defer to Needs review. Copy moves to the first destination and copies to the rest."),
    list(operation = list(oneOf = unname(operation_schemas)),schedule=schema_object(list(
      item_id=id_field,observation_item_id=id_field,
      assignments=array_field(schema_object(list(planned_id=id_field,destination=string_field()),c("planned_id","destination"))),
      routes=array_field(schema_object(list(item_id=id_field,action=string_field(values=c("keep","move","copy","cancel","later")),
        destinations=array_field(string_field())),c("item_id","action")),max=100L)))), "operation"),
  commit_operation = define_tool("commit_operation", "Commit a preview after operator approval. Retry the same draft and request ID after an uncertain response.",
    list(draft_id = id_field, request_id = request_field), c("draft_id", "request_id")),
  get_operation_result = define_tool("get_operation_result", "Look up a durable receipt by request ID.",
    list(request_id = request_field), "request_id")
))

invalid <- function(field, message) cultr_error("VALIDATION_ERROR", message, field)
normalize_text <- function(x) {
  trimws(gsub("\r\n?", "\n", enc2utf8(x)), whitespace = "[\\h\\v]")
}

single_line_separators <- "[[:cntrl:]\u2028\u2029]"

# The API keeps its field keys. Messages use the names shown on the form.
validation_label <- function(key,values=NULL) {
  kind <- if (scalar_text(values[["kind"]])) values[["kind"]] else ""
  if (startsWith(key,"replacement_") && scalar_text(values[["field"]]) &&
      values[["field"]] %in% names(edit_labels)) return(edit_labels[[values[["field"]]]])
  switch(key,
    name=if (kind %in% c("register_cell_line","edit_cell_line")) "Cell line name" else
         if (kind %in% c("register_vessel","edit_vessel")) "Vessel name" else "Name",
    label=if (kind=="freeze" || (kind=="" && "vials" %in% names(values))) "Frozen stock label" else
          if (kind %in% harvest_kinds) "Sample label" else "Group label",
    dose=switch(values[["mode"]] %||% "ratio",live_cells="Live cells per vessel",live_cells_ml="Live cells/mL",live_cells_cm2="Live cells/cm²","Split ratio"),
    area_cm2="Culture area (cm²)", vessel_id="Vessel type", cell_line_id="Cell line",
    quantity="Number of vessels", harvested="Harvested vessels", outputs="Destinations",
    treatment_ids="Ongoing treatments", retained_label=if (kind=="passage") "Remaining group label" else "Original group label",
    additional_pooled_sources="Additional source groups", mode="Seeding method",
    vials=if (kind=="thaw") "Vials thawed" else if (kind=="freeze") "Vials frozen" else "Number of vials",
    wells_per_vial="Well equivalents per vial", cells_per_vial="Cells per vial",
    volume_ml=if (kind %in% harvest_kinds) "Collected volume" else "Cell suspension (mL, total)",
    consumed_ml="Volume taken for counting (mL)", uncorrected_dilution="Dilution multiplier to apply",
    count_mode="Counter reading", concentration="Concentration (cells/mL)",
    destination_passage="Passage number for new groups",
    reason="Reason for edit", occurred_at="Performed date", volume="Collected volume",
    if (key %in% names(edit_labels)) edit_labels[[key]] else tools::toTitleCase(gsub("_"," ",key)))
}

input_error <- function(key,reason,label=validation_label(key)) {
  invalid(key,paste(label,reason,sep=" — "))
}

number_prompt <- function(spec) {
  limit <- function(n) format(n,scientific=FALSE,big.mark=",",trim=TRUE)
  number <- if (spec$type=="integer") "a whole number" else "a number"
  bounds <- if (!is.null(spec$exclusiveMinimum)) paste("greater than",limit(spec$exclusiveMinimum))
    else if (!is.null(spec$minimum) && !is.null(spec$maximum)) paste("from",limit(spec$minimum),"to",limit(spec$maximum))
    else if (!is.null(spec$minimum)) paste("of",limit(spec$minimum),"or more")
    else if (!is.null(spec$maximum)) paste("up to",limit(spec$maximum))
  paste0(paste(c("Enter",number,bounds),collapse=" "),".")
}

checked_text <- function(x, field, max_length, label=validation_label(field)) {
  if (!scalar_text(x)) input_error(field,"Enter text.",label)
  x <- normalize_text(x)
  if (nchar(x) > max_length) input_error(field,paste("Use at most",max_length,"characters."),label)
  if (tolower(field) %in% c("note", "notes", "replacement_note")) {
    if (grepl("[[:cntrl:]]", gsub("[\n\t]", "", x))) input_error(field,"Remove hidden control characters or paste as plain text.",label)
  } else if (grepl(single_line_separators, x)) input_error(field,"Use a single line without tabs.",label)
  x
}

validate_string <- function(x, key, spec, label=validation_label(key)) {
  x <- checked_text(x, key, spec$maxLength,label)
  if (!nzchar(x) && identical(spec$minLength,0L)) return(NULL)
  if (!nzchar(x)) input_error(key,"Enter a value.",label)
  if (!is.null(spec$enum) && !x %in% unlist(spec$enum)) input_error(key,"Choose one of the available options.",label)
  if (!is.null(spec$pattern) && !grepl(spec$pattern, x)) input_error(key,"The selected ID is invalid.",label)
  x
}

row_label <- function(key,item,i) {
  name <- if (is_object(item)) item[["label"]]
  if (key=="outputs" && scalar_text(name) && nzchar(normalize_text(name)) && nchar(name)<=120L)
    return(sprintf('Destination "%s"',normalize_text(name)))
  paste(switch(key,outputs="Destination",additional_pooled_sources="Additional source","Row"),i)
}

# Keep the row separate from the readable message and the API's field key.
with_input_row <- function(expr,destination=NULL,source=NULL) {
  tryCatch(expr,cultr_error=function(e) {
    e$destination <- destination
    e$source <- source
    stop(e)
  })
}

validate_fields <- function(value, schema, context=NULL) {
  label <- function(key) paste(c(context,validation_label(key,value)),collapse=" · ")
  fail <- function(key,reason) input_error(key,reason,label(key))
  if (!is_object(value)) invalid("arguments", "Expected a JSON object with unique keys.")
  extra <- setdiff(names(value), names(schema$properties))
  if (length(extra)) invalid(extra[1], "Unknown field.")
  missing <- setdiff(unlist(schema$required), names(value))
  if (length(missing)) fail(missing[1],"This field is required.")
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
        fail(key,sprintf("Use %d to %d rows.",spec$minItems,spec$maxItems))
      if (identical(spec$items$type,"string")) {
        x <- lapply(x, validate_string, key=key, spec=spec$items)
      } else x <- lapply(seq_along(x),function(i) {
        item <- x[[i]]
        with_input_row(validate_fields(item,spec$items,row_label(key,item,i)),
          destination=if (key=="outputs") i,
          source=if (key=="additional_pooled_sources" && is_object(item)) item$group_id)
      })
    } else if (identical(spec$type,"object")) {
      x <- validate_fields(x,spec,if (key=="freeze") "Freeze")
    } else if (identical(spec$type,"boolean")) {
      if (!is.logical(x) || length(x)!=1L || is.na(x)) invalid(key,"Expected true or false.")
    } else if (identical(spec$type, "string")) {
      x <- validate_string(x,key,spec,label(key))
      # Preserve an explicit clear in the draft until source defaults are resolved.
      if (is.null(x) && key %in% inherited_destination_fields && identical(schema,destination)) x <- ""
      if (is.null(x)) next
    } else {
      if (!is.numeric(x) || length(x)!=1L || !is.finite(x) ||
          x < (spec$minimum %||% -Inf) || x > (spec$maximum %||% Inf) ||
          (!is.null(spec$exclusiveMinimum) && x <= spec$exclusiveMinimum) ||
          (spec$type=="integer" && x!=floor(x))) fail(key,number_prompt(spec))
      if (spec$type=="integer") x <- as.integer(x)
    }
    result[[key]] <- x
  }
  if (identical(schema,destination)) {
    if (isTRUE(result$ongoing) && is.null(result$treatment))
      fail("treatment","Enter an initial treatment or turn off Keep active.")
    if (!isTRUE(result$ongoing)) result$ongoing <- NULL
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
