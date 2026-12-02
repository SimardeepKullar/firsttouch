import { describe, expect, it } from 'vitest';
import { allSeasonsPaid, joinSeasonNames } from './seasonSummary';

describe('joinSeasonNames', () => {
  it('is null with no seasons', () => expect(joinSeasonNames([])).toBeNull());
  it('is the name for one season', () => expect(joinSeasonNames(['Indoor 2026-27'])).toBe('Indoor 2026-27'));
  it('joins several', () => expect(joinSeasonNames(['A', 'B'])).toBe('A · B'));
});

describe('allSeasonsPaid', () => {
  it('is false with no seasons', () => expect(allSeasonsPaid([], [])).toBe(false));
  it('is false with no pass row', () => expect(allSeasonsPaid(['s1'], [])).toBe(false));
  it('is true when the one season is paid', () =>
    expect(allSeasonsPaid(['s1'], [{ season_id: 's1', paid: true }])).toBe(true));
  it('needs every season paid', () => {
    const passes = [{ season_id: 's1', paid: true }, { season_id: 's2', paid: false }];
    expect(allSeasonsPaid(['s1', 's2'], passes)).toBe(false);
    expect(allSeasonsPaid(['s1'], passes)).toBe(true);
  });
});
