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

corrected_concentration <- function(concentration, uncorrected_dilution) {
  # Whole numbers read from JSON can overflow integer arithmetic here or in the totals.
  as.double(quantity_value(concentration, "concentration")) *
    quantity_value(uncorrected_dilution, "uncorrected dilution", min = 1)
}

cell_counts <- function(mode, concentration, volume_ml = NULL, viability_pct = NA_real_,
                        uncorrected_dilution = 1) {
  stopifnot(length(mode) == 1L, mode %in% c("live", "total"))
  c <- corrected_concentration(concentration, uncorrected_dilution)
  volume_ml <- if (is.null(volume_ml)) NA_real_ else quantity_value(volume_ml, "volume", positive = TRUE)
  v <- optional_quantity(viability_pct, "viability", max = 100) / 100
  known <- !is.na(v)
  if (mode == "live") {
    if (known && v == 0 && c > 0)
      stop("Viability is 0% but the live count is positive. Check both values and the counter reading type.")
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

allocation_per_unit <- function(mode, dose, parents, volume, live, area, live_concentration=NULL) {
  if (is.null(dose)) return(list(fraction_per_unit=NULL,ml_per_unit=NULL,live_per_unit=NULL,
                                 live_per_cm2=NULL,live_basis=NULL))
  quantity_value(dose, "seeding dose", positive = TRUE)
  if (mode == "ratio") {
    fraction <- reference_fraction(parents, dose)
    cells <- if (!is.null(live)) live * fraction
    ml <- if (!is.null(volume)) volume * fraction
  } else {
    if (mode != "live_cells") stop("Unknown seeding method.")
    cells <- dose
    fraction <- if (isTRUE(live > 0)) dose / live
    ml <- if (isTRUE(live_concentration > 0)) dose / live_concentration else
      if (!is.null(fraction) && !is.null(volume)) volume * fraction
  }
  amounts <- list(fraction_per_unit = fraction, ml_per_unit = ml,
                  live_per_unit = cells, live_per_cm2 = if (!is.null(cells) && !is.null(area)) cells / area)
  if (any(!is.finite(unlist(amounts)))) stop("Allocation exceeds the numeric range.")
  c(amounts, list(live_basis=if (mode == "live_cells") "target" else "from_count"))
}

allocation_totals <- function(fractions, quantities, available, ml_per_unit) {
  used <- sum(fractions * quantities, na.rm=TRUE)
  total <- if (!anyNA(ml_per_unit)) sum(ml_per_unit * quantities)
  if (!is.finite(used) || !is.finite(available) || (!is.null(total) && !is.finite(total)))
    stop("Allocation exceeds the numeric range.")
  excess <- (anyNA(fractions) && used >= available) ||
    used - available > 8 * .Machine$double.eps * max(used, available)
  list(allocated_ml=total,shortfall=if (excess) "Destinations exceed the available suspension.")
}
