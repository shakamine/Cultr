// Compare recorded fields against one reference. Only the reference and
// priorities determine the denominator, so sparse candidates get no advantage.
window.cultrCompareMatch = (reference, candidate, settings = {}) => {
  const missing = value => value == null || (typeof value === 'string' && !value.trim());
  const fields = {};
  let earned = 0, possible = 0;

  function compare(key) {
    const a = reference[key], b = candidate[key];
    if (missing(a)) return 'unrated';
    if (key === 'initial' && (missing(reference.unit) || missing(reference.basis))) return 'unrated';
    if (missing(b)) return 'unknown';
    if (key === 'initial') {
      if (missing(candidate.unit) || missing(candidate.basis)) return 'unknown';
      if (reference.unit !== candidate.unit || reference.basis !== candidate.basis) return 'incompatible';
      const percent = settings.initial ?? 50;
      // Allow floating-point rounding at a fractional boundary, but keep
      // zero tolerance and a zero reference exact.
      const margin = percent && a ? a * (percent / 100) + Number.EPSILON * Math.max(a, b) : 0;
      return Math.abs(b - a) <= margin ? 'same' : 'different';
    }
    if (key === 'passage') return Math.abs(b - a) <= (settings.passage ?? 5) ? 'same' : 'different';
    return a === b ? 'same' : 'different';
  }

  for (const key of ['passage', 'vessel', 'medium', 'treatment', 'initial', 'start_type', 'method']) {
    fields[key] = compare(key);
    if (fields[key] === 'unrated') continue;
    const weight = settings.priority?.[key] ?? 1;
    possible += weight;
    if (fields[key] === 'same') earned += weight;
  }
  return {score: possible ? Math.round(100 * earned / possible) : null, fields, earned, possible};
};
