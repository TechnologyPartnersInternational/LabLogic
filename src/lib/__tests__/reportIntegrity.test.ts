import { describe, expect, it } from 'vitest';
import { readReportPages, summarizeReport, escapeReportCSVCell } from '../reportIntegrity';

describe('report completeness (#38, #54)', () => {
  it('reads every visible record beyond the server row cap', async () => {
    const rows = Array.from({ length: 1001 }, (_, i) => ({ id: String(i) }));
    expect(await readReportPages(async (from, to) => ({ data: rows.slice(from, to + 1), count: rows.length, error: null }))).toEqual(rows);
  });
  it('fails closed on missing pages, duplicates and count drift', async () => {
    await expect(readReportPages(async () => ({ data: [], count: 3, error: null }))).rejects.toThrow();
    await expect(readReportPages(async (from) => ({ data: [{ id: '1' }], count: from ? 3 : 2, error: null }))).rejects.toThrow();
    await expect(readReportPages(async () => ({ data: [{ id: '1' }], count: 2, error: null }))).rejects.toThrow();
  });
  it('requires nonblank approved results for each sample and accepts zero', () => {
    const samples = [{ id: 'a' }, { id: 'b' }];
    const r = { sample_id: 'a', status: 'approved', entered_value: '0' };
    expect(summarizeReport(samples, [r]).allApproved).toBe(false);
    expect(summarizeReport(samples, [r, { ...r, sample_id: 'b' }]).allApproved).toBe(true);
    expect(summarizeReport(samples, [r, { ...r, sample_id: 'b', entered_value: ' ' }]).allApproved).toBe(false);
    expect(summarizeReport(samples, [r, { ...r, sample_id: 'b', status: 'draft' }]).allApproved).toBe(false);
  });
  it('escapes CSV formula text and preserves signed numeric results (#44)', () => {
    expect(escapeReportCSVCell('-2.5')).toBe('-2.5');
    expect(escapeReportCSVCell('=1+1')).toBe("'=1+1");
    expect(escapeReportCSVCell('a\rb')).toBe('"a\rb"');
    expect(escapeReportCSVCell('a"b')).toBe('"a""b"');
  });
});
