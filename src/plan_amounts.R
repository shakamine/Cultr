# Only store the user's optional entries. Reuse the record field types without
# requiring a complete operation or checking today's inventory.
plan_collection_fields <- list(quantity=int_field(),volume=positive_field,
  volume_unit=string_field(values=volume_display$enum,
    description="Enter volume in this unit. Supply volume again when changing units. For 100 microliters use volume=100 and volume_unit=uL."))
plan_amount_fields <- list(
  treat=operation_schemas$treat$properties[c("treatment","ongoing")],
  passage=list(harvested=int_field()),
  split_group=list(quantity=int_field()),
  freeze=c(list(quantity=int_field(),vials=int_field()),vial_fields),
  thaw=list(quantity=int_field(),vials=int_field(),vessel_id=id_field),
  register_group=c(list(quantity=int_field(),vessel_id=id_field,seed_method=string_field(values="density")),
                   culture_fields,seed_properties),
  harvest_cells=plan_collection_fields,
  harvest_supernatant=plan_collection_fields,
  end=list(quantity=int_field())
)
plan_output_fields <- destination$properties[c("quantity","vessel_id","mode","dose","treatment","ongoing","culture_mode","volume_per_vessel_ml")]

plan_amounts <- function(db,kind,value,n_destinations) {
  if (is.null(value)) return(NULL)
  fields <- plan_amount_fields[[kind]]
  if (is.null(fields))
    invalid("amounts",sprintf("%s has no planned quantity fields. Remove the quantities or choose another item type.",plan_kinds[[kind]]))
  if (!is_object(value)) invalid("amounts","Reopen the schedule item and enter one value per field.")
  check <- function(x,spec,context=plan_kinds[[kind]]) {
    if (!is_object(x) || length(setdiff(names(x),names(spec))))
      input_error("amounts","Use only the fields shown for this schedule item.",context)
    x <- Filter(Negate(is.null),x)
    if (!length(x)) return(NULL)
    result <- validate_fields(x,schema_object(spec),context)
    if (isTRUE(result$ongoing) && is.null(result$treatment))
      input_error("amounts","Enter a treatment name or clear Keep active.",context)
    if (!isTRUE(result$ongoing)) result$ongoing <- NULL
    if (!is.null(result$vessel_id)) destination_vessel(db,result$vessel_id)
    if (length(result)) result
  }
  outputs <- NULL
  if (kind=="passage") {
    outputs <- value[["outputs"]]
    value[["outputs"]] <- NULL
  }
  result <- check(value,fields)
  if (kind=="register_group") {
    registration_seed(result,culture_settings(result)$culture_mode)
    if (!is.null(result$seed_method) && !is.null(result$seed_live_per_unit))
      invalid("amounts","Choose Density or a per-vessel count.")
    if (!is.null(result$seed_live_per_cm2) || !is.null(result$seed_live_per_ml)) result$seed_method <- NULL
  }
  pair <- function(a,b,missing_a,missing_b) {
    if (xor(is.null(a),is.null(b))) invalid("amounts",if (is.null(a)) missing_a else missing_b)
  }
  pair(result[["volume"]],result$volume_unit,
       "Enter the collected volume.","Choose mL or μL for the collected volume.")
  pair(result$wells_per_vial,result$confluence_pct,
       "Enter the well equivalents per vial.","Enter confluence as a percentage from 0 to 100.")
  if (!is.null(result$wells_per_vial) && !is.null(result$cells_per_vial))
    invalid("amounts","For contents per vial, enter either a cell count or well equivalents with confluence.")
  if (!is.null(outputs)) {
    if (!is.list(outputs) || !is.null(names(outputs)) || length(outputs)!=max(1L,n_destinations))
      invalid("amounts","The destination list and planned quantities differ in length. Recheck each destination in Planned quantities.")
    # Null slots keep each entry aligned with its destination by position.
    outputs <- lapply(seq_along(outputs),function(index) {
      x <- outputs[[index]]
      if (is.null(x)) return(NULL)
      out <- check(x,plan_output_fields,paste("Destination",index))
      if (!is.null(out$dose) && is.null(out$mode))
        invalid("amounts",sprintf("Choose a seeding method for destination %d.",index))
      if (length(out)) {
        target <- out
        default <- if (identical(out$mode,"live_cells_ml")) "suspension" else "adherent"
        target$culture_mode <- culture_settings(out,default)$culture_mode
        vessel_dose(target)
      }
      out
    })
    if (any(lengths(outputs)>0L)) result$outputs <- outputs
  }
  result
}
