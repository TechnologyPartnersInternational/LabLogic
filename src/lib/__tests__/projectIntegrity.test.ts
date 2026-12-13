import { describe, it, expect } from 'vitest';
import { projectDateIssue as dates, commercialIdentity as identity } from '../projectIntegrity';
describe('project and client integrity (#9, #21)', () => {
  it('allows equal or unknown dates and rejects reversals across gaps', () => {
    expect(dates({})).toBeNull();
    expect(dates({sample_collection_date:'2026-01-01',sample_receipt_date:'2026-01-01',analysis_start_date:'2026-01-02'})).toBeNull();
    expect(dates({sample_collection_date:'2026-01-02',sample_receipt_date:'2026-01-01'})?.field).toBe('sample_receipt_date');
    expect(dates({sample_collection_date:'2026-01-02',analysis_end_date:'2026-01-01'})?.field).toBe('analysis_end_date');
    expect(dates({analysis_end_date:'2026-01-02',results_issued_date:'2026-01-01'})?.field).toBe('results_issued_date');
    expect(dates({sample_receipt_date:'',analysis_start_date:'2026-01-01'})).toBeNull();
  });
  it('rejects unavailable and stale mutation identities', () => {
    const scope = {enabled:true,orgId:'lab',userId:'u'};
    expect(identity(scope,'u')).toEqual({orgId:'lab',userId:'u'});
    expect(() => identity(scope,'v')).toThrow();
    expect(() => identity({...scope,enabled:false},'u')).toThrow();
    expect(() => identity({...scope,orgId:null},'u')).toThrow();
    expect(() => identity(scope,null)).toThrow();
  });
});
