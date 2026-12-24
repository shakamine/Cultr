# Only store the user's optional entries. Reuse the record field types without
# requiring a complete operation or checking today's inventory.
plan_amount_fields <- list(
  treat=operation_schemas$treat$properties[c("treatment","ongoing")],
  passage=list(harvested=int_field()),
  split_group=list(quantity=int_field()),
  freeze=c(list(quantity=int_field(),vials=int_field()),vial_fields),
  thaw=list(quantity=int_field(),vials=int_field(),vessel_id=id_field),
  register_group=list(quantity=int_field(),vessel_id=id_field,seed_live_per_unit=nonnegative_field),
  harvest_cells=list(quantity=int_field(),volume=positive_field,volume_unit=volume_display),
  harvest_supernatant=list(quantity=int_field(),volume=positive_field,volume_unit=volume_display),
  end=list(quantity=int_field())
)
plan_output_fields <- destination$properties[c("quantity","vessel_id","mode","dose","treatment","ongoing")]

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
      out
    })
    if (any(lengths(outputs)>0L)) result$outputs <- outputs
  }
  result
}
