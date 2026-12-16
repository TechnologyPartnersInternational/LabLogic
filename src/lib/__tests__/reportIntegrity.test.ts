import { describe, expect, it } from 'vitest';
import { readReportPages, readReportIdBatches, summarizeReport, escapeReportCSVCell, legacyWorkingCopyAllowed } from '../reportIntegrity';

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
  it('reads large work orders and rejects overlapping or failed batches', async () => {
    const ids = Array.from({ length: 101 }, (_, i) => String(i));
    const rows = ids.flatMap(id => Array.from({ length: 23 }, (_, j) => ({ id: id + ':' + j, sampleId: id })));
    const loaded = await readReportIdBatches(ids, async (batch, from, to) => {
      expect(batch.length).toBeLessThanOrEqual(50);
      const matching = rows.filter(row => batch.includes(row.sampleId));
      return { data: matching.slice(from, to + 1), count: matching.length, error: null };
    });
    expect(loaded).toEqual(rows);
    await expect(readReportIdBatches(['1', '1'], async () => ({ data: [], count: 0, error: null }))).rejects.toThrow();
    await expect(readReportIdBatches(ids, async () => ({ data: [{ id: 'same' }], count: 1, error: null }))).rejects.toThrow();
    await expect(readReportIdBatches(ids, async batch => ({ data: [], count: 0, error: batch.includes('50') ? new Error('denied') : null }))).rejects.toThrow('denied');
    expect(await readReportIdBatches([], async () => { throw new Error('unexpected request'); })).toEqual([]);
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

describe('historical working-copy recovery (#39/#42)',()=>{
  const project={status:'completed',results_issued_date:'2026-10-19',released_at:null};
  const evidence={totalSamples:2,releasedSamples:2,totalResults:2,approvedResults:2,isReadyForRelease:false,allApproved:false};
  const samples=[{id:'s1',matrix:'water',status:'released'},{id:'s2',matrix:'soil',status:'released'}];
  const results=samples.map((s,i)=>({id:'r'+i,sample_id:s.id,status:'approved',entered_value:'0',is_calculated:false,
    calculation_provenance_id:null,approval_snapshots:[],parameter_config:{matrix:s.matrix}}));
  it('permits only the complete, already released, measured-only historical copy',()=>{
    expect(legacyWorkingCopyAllowed(project,evidence,samples,results)).toBe(true);
    expect(legacyWorkingCopyAllowed({...project,results_issued_date:null,released_at:'2026-10-19T12:00:00Z'},evidence,samples,results)).toBe(true);
    for(const patch of [{status:'active'},{results_issued_date:null},{status:'cancelled'}])
      expect(legacyWorkingCopyAllowed({...project,...patch},evidence,samples,results)).toBe(false);
    for(const patch of [{totalSamples:1},{releasedSamples:1},{totalResults:3},{approvedResults:1},{isReadyForRelease:true},{allApproved:true}])
      expect(legacyWorkingCopyAllowed(project,{...evidence,...patch},samples,results)).toBe(false);
  });
  it('does not mask incomplete, mixed-snapshot, calculated or inconsistent evidence',()=>{
    for(const patch of [{id:'r1'},{sample_id:'missing'},{sample_id:'s2',parameter_config:{matrix:'soil'}},
      {status:'draft'},{entered_value:' '},{is_calculated:true},{is_calculated:null},{calculation_provenance_id:'proof'},
      {approval_snapshots:null},{approval_snapshots:[{}]},{parameter_config:null},{parameter_config:{matrix:'soil'}}])
      expect(legacyWorkingCopyAllowed(project,evidence,samples,[{...results[0],...patch},results[1]])).toBe(false);
    for(const patch of [{id:'s2'},{status:'completed'},{matrix:''}])
      expect(legacyWorkingCopyAllowed(project,evidence,[{...samples[0],...patch},samples[1]],results)).toBe(false);
  });
});
