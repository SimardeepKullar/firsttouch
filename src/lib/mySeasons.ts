// The current season of each group I'm in. A group has one current season (T-84), but
// I can be in two groups, so "my current season" is a list, not one row.
import { supabase } from './supabase';

export type MySeason = { id: string; name: string; group_id: string };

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

/** The current seasons of the groups I'm an active member of.
 *  seasons are readable by everyone for now (T-85 limits them to members), so the
 *  groups come from player_directory, which only lists my own groups. */
export async function fetchMyCurrentSeasons(): Promise<MySeason[]> {
  const mine = await supabase.from('player_directory').select('group_id').eq('is_me', true);
  if (mine.error) throw mine.error;
  const groupIds = [...new Set(mine.data.flatMap((r) => (r.group_id ? [r.group_id] : [])))];
  if (groupIds.length === 0) return [];

  const seasons = await supabase
    .from('seasons')
    .select('id, name, group_id')
    .eq('is_current', true)
    .in('group_id', groupIds)
    .order('starts_on');
  if (seasons.error) throw seasons.error;
  return seasons.data;
}
