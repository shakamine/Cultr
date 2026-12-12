# Only store the user's optional entries. Reuse the record field types without
# requiring a complete operation or checking today's inventory.
plan_amount_fields <- list(
  observe=list(sampled_quantity=int_field()),
  passage=list(harvested=int_field()),
  seed_more=object(),
  split_group=list(quantity=int_field()),
  freeze=c(list(quantity=int_field(),vials=int_field()),vial_fields),
  thaw=list(quantity=int_field(),vials=int_field(),vessel_id=id_field),
  register_group=list(quantity=int_field(),vessel_id=id_field,seed_live_per_unit=nonnegative_field),
  harvest_cells=list(quantity=int_field(),volume=positive_field,volume_unit=volume_display),
  harvest_supernatant=list(quantity=int_field(),volume=positive_field,volume_unit=volume_display),
  end=list(quantity=int_field())
)

plan_amounts <- function(db,kind,value,n_destinations) {
  if (is.null(value)) return(NULL)
  fields <- plan_amount_fields[[kind]]
  if (!is_object(value) || is.null(fields))
    invalid("amounts","Check the planned quantities for this item type.")
  check <- function(x,spec) {
    if (!is_object(x) || length(setdiff(names(x),names(spec))))
      invalid("amounts","Unexpected planned quantity field.")
    x <- Filter(Negate(is.null),x)
    if (!length(x)) return(NULL)
    result <- validate_fields(x,schema_object(spec))
    if (!is.null(result$vessel_id) &&
        !nrow(query(db,"SELECT id FROM vessels WHERE id=?",result$vessel_id)))
      invalid("vessel_id","Choose an existing vessel.")
    result
  }
  pair <- function(a,b,message) {
    if (xor(is.null(a),is.null(b))) invalid("amounts",message)
  }
  outputs <- NULL
  if (kind %in% c("passage","seed_more")) {
    outputs <- value[["outputs"]]
    value[["outputs"]] <- NULL
  }
  result <- check(value,fields)
  pair(result[["volume"]],result$volume_unit,"Enter both a volume and its unit.")
  pair(result$wells_per_vial,result$confluence_pct,"Enter both well equivalents and confluence.")
  if (!is.null(result$wells_per_vial) && !is.null(result$cells_per_vial))
    invalid("amounts","Choose one way to describe vial contents.")
  if (!is.null(outputs)) {
    if (!is.list(outputs) || !is.null(names(outputs)) || length(outputs)!=max(1L,n_destinations))
      invalid("amounts","Match the planned quantities to the current destinations.")
    # Null slots keep each entry aligned with its destination by position.
    spec <- destination$properties[c("quantity","vessel_id","mode","dose")]
    outputs <- lapply(outputs,function(x) {
      if (is.null(x)) return(NULL)
      out <- check(x,spec)
      pair(out$mode,out$dose,"Enter the planned value for the selected method.")
      out
    })
    if (any(lengths(outputs)>0L)) result$outputs <- outputs
  }
  result
}
