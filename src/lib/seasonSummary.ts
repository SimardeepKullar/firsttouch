// Plain functions about my current seasons (no network, so they can be tested).

/** One name for the Home header: a single season by name, several joined with " · ". */
export function joinSeasonNames(names: string[]): string | null {
  return names.length > 0 ? names.join(' · ') : null;
}

/** Paid only when I've paid for every one of my current seasons. A season with no
 *  season_passes row counts as not paid. No seasons at all is not "paid". */
export function allSeasonsPaid(seasonIds: string[], passes: { season_id: string; paid: boolean }[]): boolean {
  if (seasonIds.length === 0) return false;
  const paidIds = new Set(passes.filter((p) => p.paid).map((p) => p.season_id));
  return seasonIds.every((id) => paidIds.has(id));
}
