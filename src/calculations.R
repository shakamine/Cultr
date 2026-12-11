# Service calculations use cells/mL, mL and percent viability.
microliters_to_ml <- function(ul) ul / 1000
ml_to_microliters <- function(ml) ml * 1000

quantity_value <- function(x, name, min = 0, max = Inf, positive = FALSE, whole = FALSE) {
  if (!is.numeric(x) || length(x) != 1L || !is.finite(x) || x < min || x > max ||
      (positive && x <= 0) || (whole && x != floor(x)))
    stop(paste("Invalid", name), call. = FALSE)
  x
}

optional_quantity <- function(x, name, max = Inf) {
  if (is.null(x) || identical(x, NA) ||
      (is.numeric(x) && length(x) == 1L && is.na(x) && !is.nan(x))) return(NA_real_)
  quantity_value(x, name, max = max)
}

cell_counts <- function(mode, concentration, volume_ml = NULL, viability_pct = NA_real_,
                        uncorrected_dilution = 1) {
  stopifnot(length(mode) == 1L, mode %in% c("live", "total"))
  c <- quantity_value(concentration, "concentration") *
    quantity_value(uncorrected_dilution, "uncorrected dilution", min = 1)
  volume_ml <- if (is.null(volume_ml)) NA_real_ else quantity_value(volume_ml, "volume", positive = TRUE)
  v <- optional_quantity(viability_pct, "viability", max = 100) / 100
  known <- !is.na(v)
  if (mode == "live") {
    if (known && v == 0 && c > 0) stop("Positive live concentration conflicts with zero viability.")
    live <- c
    total <- if (known && v > 0) c / v else NA_real_
  } else {
    total <- c
    live <- if (c == 0) 0 else c * v
  }
  dead <- total - live
  result <- list(live_cells_ml = live, total_cells_ml = total, dead_cells_ml = dead,
                 live_cells = live * volume_ml, total_cells = total * volume_ml,
                 dead_cells = dead * volume_ml)
  if (any(is.infinite(unlist(result)))) stop("Cell count exceeds the numeric range.")
  result
}

reference_fraction <- function(harvested_parents, denominator) {
  quantity_value(harvested_parents, "harvested parent count", positive=TRUE, whole=TRUE)
  quantity_value(denominator, "ratio denominator", positive=TRUE)
  1 / harvested_parents / denominator
}

split_allocation <- function(harvested_parents, denominator, reference_ml, reference_live_cells = NA_real_,
                             destinations = 1L, available_ml = reference_ml) {
  quantity_value(reference_ml, "reference volume", positive = TRUE)
  quantity_value(destinations, "destination count", positive = TRUE, whole = TRUE)
  quantity_value(available_ml, "available volume", max = reference_ml)
  reference_live_cells <- optional_quantity(reference_live_cells, "live cells")
  fraction <- reference_fraction(harvested_parents,denominator)
  ml <- reference_ml * fraction
  total_ml <- ml * destinations
  # Allow only floating-point representation error at the scale of these volumes.
  if (!is.finite(total_ml) || total_ml - available_ml >
      8 * .Machine$double.eps * max(total_ml, available_ml))
    stop("Allocation exceeds the available volume.", call. = FALSE)
  live <- reference_live_cells * fraction
  list(parent_equivalent_per_destination = 1 / denominator, fraction_of_reference_pool = fraction,
       ml_per_destination = ml, live_cells_per_destination = live, total_ml = total_ml,
       total_live_cells = live * destinations)
}

allocation_per_unit <- function(mode, dose, parents, volume, live, area, live_concentration=NULL) {
  quantity_value(dose, "seeding dose", positive = TRUE)
  if (mode == "ratio") {
    fraction <- reference_fraction(parents, dose)
    cells <- if (!is.null(live)) live * fraction
    ml <- if (!is.null(volume)) volume * fraction
  } else {
    if (mode != "live_cells") stop("Unknown seeding method.")
    if (isTRUE(live == 0) || isTRUE(live_concentration == 0))
      stop("A positive target conflicts with a measured zero live count.")
    cells <- dose
    fraction <- if (!is.null(live)) dose / live
    ml <- if (!is.null(live_concentration)) dose / live_concentration else
      if (!is.null(fraction) && !is.null(volume)) volume * fraction
  }
  amounts <- list(fraction_per_unit = fraction, ml_per_unit = ml,
                  live_per_unit = cells, live_per_cm2 = if (!is.null(cells) && !is.null(area)) cells / area)
  if (any(!is.finite(unlist(amounts)))) stop("Allocation exceeds the numeric range.")
  c(amounts, list(live_basis=if (mode == "live_cells") "target" else "from_count"))
}

allocation_balance <- function(fractions, quantities, available, volume, exact=TRUE, ml_per_unit=volume*fractions) {
  used <- sum(fractions * quantities, na.rm=TRUE)
  if (!is.finite(used) || (anyNA(fractions) && used >= available) ||
      used - available > 8 * .Machine$double.eps * max(used, available))
    stop("Destinations exceed the available suspension.")
  remaining <- if (exact && !anyNA(fractions)) max(0, available - used)
  allocated <- if (length(ml_per_unit) && !anyNA(ml_per_unit)) sum(ml_per_unit * quantities)
  if (isTRUE(is.infinite(allocated))) stop("Allocation exceeds the numeric range.")
  list(available_fraction = remaining, allocated_ml = allocated,
       available_ml = if (!is.null(volume) && !is.null(remaining)) volume * remaining)
}
