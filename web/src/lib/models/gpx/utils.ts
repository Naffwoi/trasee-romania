function removeEmpty(obj: Record<string, any>) {
  Object.entries(obj).forEach(([key, val]) => {
    if (val && val instanceof Object) {
      removeEmpty(val);
    } else if (val == null) {
      delete obj[key];
    }
  });
}

function allDatesToISOString(obj: Record<string, any>) {
  Object.entries(obj).forEach(([key, val]) => {
    if (val) {
      if (val instanceof Date) {
        obj[key] = val.toISOString().split('.')[0] + 'Z';
      } else if (val instanceof Object) {
        allDatesToISOString(val);
      }
    }
  });
}

// Dart's % is never negative for a positive divisor, unlike JavaScript's.
import { haversineMeters } from "#lib/navigation/geo_math.ts";

function haversineDistance(lat1: number, lon1: number, lat2: number, lon2: number): number {
  // Preserve NaN propagation for missing/non-finite GPX coordinates so
  // GpxMetricsComputation's Number.isFinite guard skips them instead of
  // silently absorbing 0 into distance totals.
  if (
    !Number.isFinite(lat1) ||
    !Number.isFinite(lon1) ||
    !Number.isFinite(lat2) ||
    !Number.isFinite(lon2)
  ) {
    return Number.NaN;
  }
  return haversineMeters(lat1, lon1, lat2, lon2);
}

function convertDMSToDD(dms: Number[], direction: "N" | "O" | "S" | "W") {
  var dd = dms[0].valueOf() + dms[1].valueOf() / 60 + dms[2].valueOf() / (60 * 60);

  if (direction == "S" || direction == "W") {
    dd = dd * -1;
  }
  return dd;
}

export { removeEmpty, allDatesToISOString, haversineDistance, convertDMSToDD };
