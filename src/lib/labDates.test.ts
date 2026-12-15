import {describe,expect,it} from 'vitest';
import {formatLabDate,formatLabTimestamp,labToday} from './labDates';
describe('Nigerian laboratory calendar and recorded times',()=>{
  it('keeps date-only records independent of the browser timezone',()=>{
    expect(formatLabDate('2026-12-15')).toBe('15 Dec 2026');
    expect(formatLabDate('2024-02-29')).toBe('29 Feb 2024');
    expect(formatLabDate('2026-02-30')).toBe('Invalid recorded date');
  });
  it('converts instants across Nigerian midnight, including year rollover',()=>{
    expect(formatLabDate('2026-12-14T22:59:59Z')).toBe('14 Dec 2026');
    expect(formatLabDate('2026-12-14T23:00:00Z')).toBe('15 Dec 2026');
    expect(labToday(new Date('2026-12-31T22:59:59Z'))).toBe('2026-12-31');
    expect(labToday(new Date('2026-12-31T23:00:00Z'))).toBe('2027-01-01');
  });
  it('handles explicit offsets and preserves recorded microseconds',()=>{
    expect(formatLabTimestamp('2026-12-14T23:00:00.000001Z')).toBe('15 Dec 2026, 00:00:00.000001 WAT');
    expect(formatLabTimestamp('2026-12-15T00:00:00Z')).toBe('15 Dec 2026, 01:00:00 WAT');
    expect(formatLabTimestamp('2026-12-15T02:00:00+02:00')).toBe('15 Dec 2026, 01:00:00 WAT');
    expect(formatLabTimestamp('2026-12-15T01:00:00.999999+01:00')).toBe('15 Dec 2026, 01:00:00.999999 WAT');
  });
  it('does not fabricate a time or parse ambiguous local timestamps',()=>{
    expect(formatLabTimestamp('2026-12-15')).toBe('Invalid recorded timestamp');
    expect(formatLabTimestamp('2026-12-15T01:00:00')).toBe('Invalid recorded timestamp');
    expect(formatLabDate(null)).toBe('Not recorded');
    expect(formatLabTimestamp(null)).toBe('Not recorded');
  });
});
