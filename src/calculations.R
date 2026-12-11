# Pure functions. Concentrations are cells/mL, volumes are mL, viability is percent.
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

cell_counts <- function(mode, concentration, volume_ml, viability_pct = NA_real_,
                        uncorrected_dilution = 1) {
  stopifnot(length(mode) == 1L, mode %in% c("live", "total"))
  c <- quantity_value(concentration, "concentration") *
    quantity_value(uncorrected_dilution, "uncorrected dilution", min = 1)
  quantity_value(volume_ml, "volume", positive = TRUE)
  v <- optional_quantity(viability_pct, "viability", max = 100) / 100
  known <- !is.na(v)
  if (mode == "live") {
    if (known && v == 0 && c > 0) stop("Positive live concentration conflicts with zero viability.")
    live <- c
    total <- if (known && v > 0) c / v else NA_real_
  } else {
    total <- c
    live <- c * v
  }
  dead <- total - live
  result <- list(live_cells_ml = live, total_cells_ml = total, dead_cells_ml = dead,
                 live_cells = live * volume_ml, total_cells = total * volume_ml,
                 dead_cells = dead * volume_ml)
  if (any(is.infinite(unlist(result)))) stop("Cell count exceeds the numeric range.")
  result
}

split_allocation <- function(harvested_parents, denominator, reference_ml, reference_live_cells = NA_real_,
                             destinations = 1L, available_ml = reference_ml) {
  quantity_value(harvested_parents, "harvested parent count", positive = TRUE, whole = TRUE)
  quantity_value(denominator, "ratio denominator", positive = TRUE)
  quantity_value(reference_ml, "reference volume", positive = TRUE)
  quantity_value(destinations, "destination count", positive = TRUE, whole = TRUE)
  quantity_value(available_ml, "available volume", max = reference_ml)
  reference_live_cells <- optional_quantity(reference_live_cells, "live cells")
  fraction <- 1 / harvested_parents / denominator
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
