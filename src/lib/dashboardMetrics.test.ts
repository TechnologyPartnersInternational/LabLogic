import { describe, it, expect } from 'vitest';
import {
  averageAgeDays,
  averageTurnaround,
  bucketActivityByDay,
  lastSevenDaysStart,
  sampleFinishedDate,
  turnaroundDays,
} from './dashboardMetrics';

const local = (y: number, m: number, d: number, h = 0, min = 0) => new Date(y, m - 1, d, h, min).toISOString();

describe('bucketActivityByDay', () => {
  const now = new Date(2026, 11, 7, 15, 0);

  it('covers the last seven calendar days ending today', () => {
    const days = bucketActivityByDay([], now);
    expect(days).toHaveLength(7);
    expect(days[0].date).toEqual(new Date(2026, 11, 1));
    expect(days[6].date).toEqual(new Date(2026, 11, 7));
    expect(days[0].label).toBe('Tue 1 Dec');
    expect(days[6].label).toBe('Mon 7 Dec');
    expect(lastSevenDaysStart(now)).toEqual(new Date(2026, 11, 1));
  });

  it('keeps last Friday and this Monday on separate days', () => {
    const fridayBefore = local(2026, 11, 27, 10);
    const friday = local(2026, 12, 4, 10);
    const monday = local(2026, 12, 7, 9);
    const days = bucketActivityByDay(
      [
        { enteredAt: fridayBefore, labSection: 'wet_chemistry' },
        { enteredAt: friday, labSection: 'wet_chemistry' },
        { enteredAt: monday, labSection: 'wet_chemistry' },
        { enteredAt: monday, labSection: 'microbiology' },
      ],
      now,
    );
    const byLabel = Object.fromEntries(days.map((d) => [d.label, d]));
    expect(byLabel['Fri 4 Dec'].wetChem).toBe(1);
    expect(byLabel['Mon 7 Dec'].wetChem).toBe(1);
    expect(byLabel['Mon 7 Dec'].microbiology).toBe(1);
    expect(days.reduce((sum, d) => sum + d.wetChem, 0)).toBe(2);
  });

  it('uses local midnight as the day boundary', () => {
    const days = bucketActivityByDay(
      [
        { enteredAt: local(2026, 12, 6, 23, 59), labSection: 'instrumentation' },
        { enteredAt: local(2026, 12, 7, 0, 1), labSection: 'instrumentation' },
        { enteredAt: local(2026, 11, 30, 23, 59), labSection: 'instrumentation' },
      ],
      now,
    );
    expect(days[5].instrumentation).toBe(1);
    expect(days[6].instrumentation).toBe(1);
    expect(days.reduce((sum, d) => sum + d.instrumentation, 0)).toBe(2);
  });

  it('ignores unknown sections and missing dates', () => {
    const days = bucketActivityByDay(
      [
        { enteredAt: null, labSection: 'wet_chemistry' },
        { enteredAt: local(2026, 12, 7, 9), labSection: 'field' },
      ],
      now,
    );
    expect(days.every((d) => d.wetChem + d.instrumentation + d.microbiology === 0)).toBe(true);
  });
});

describe('turnaroundDays', () => {
  it('counts calendar days from a received date to an approval timestamp', () => {
    expect(turnaroundDays('2026-10-01', local(2026, 10, 4, 16, 30))).toBe(3);
  });

  it('is zero when finished on the day received', () => {
    expect(turnaroundDays('2026-10-01', local(2026, 10, 1, 23, 0))).toBe(0);
  });

  it('counts across a late-evening approval as the next day', () => {
    expect(turnaroundDays(local(2026, 10, 1, 23, 30), local(2026, 10, 2, 0, 30))).toBe(1);
  });
});

describe('sampleFinishedDate', () => {
  it('prefers the release date', () => {
    expect(
      sampleFinishedDate({ receivedDate: '2026-10-01', approvedDates: [local(2026, 10, 3)], releaseDate: '2026-10-05' }),
    ).toBe('2026-10-05');
  });

  it('falls back to the latest approval', () => {
    const latest = local(2026, 10, 6, 11);
    expect(
      sampleFinishedDate({
        receivedDate: '2026-10-01',
        approvedDates: [local(2026, 10, 3), null, latest, local(2026, 10, 2)],
        releaseDate: null,
      }),
    ).toBe(latest);
  });

  it('is null without approval or release', () => {
    expect(sampleFinishedDate({ receivedDate: '2026-10-01', approvedDates: [null], releaseDate: null })).toBeNull();
  });
});

describe('averageTurnaround', () => {
  it('matches a hand count across released and approved samples', () => {
    const summary = averageTurnaround([
      { receivedDate: '2026-10-01', approvedDates: [local(2026, 10, 2)], releaseDate: '2026-10-05' },
      { receivedDate: '2026-10-01', approvedDates: [local(2026, 10, 3, 9), local(2026, 10, 7, 14)], releaseDate: null },
      { receivedDate: '2026-10-10', approvedDates: [local(2026, 10, 10, 17)], releaseDate: null },
      { receivedDate: '2026-10-10', approvedDates: [], releaseDate: null },
      { receivedDate: null, approvedDates: [local(2026, 10, 12)], releaseDate: null },
    ]);
    expect(summary).toEqual({ averageDays: 3.3, sampleCount: 3 });
  });

  it('is zero with no finished samples', () => {
    expect(averageTurnaround([])).toEqual({ averageDays: 0, sampleCount: 0 });
  });
});

describe('averageAgeDays', () => {
  it('averages calendar days since receipt', () => {
    const now = new Date(2026, 9, 10, 8);
    expect(averageAgeDays(['2026-10-01', '2026-10-08', local(2026, 10, 10, 7)], now)).toBe(3.7);
    expect(averageAgeDays([], now)).toBe(0);
  });
});
