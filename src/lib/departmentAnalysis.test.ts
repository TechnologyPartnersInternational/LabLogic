import {describe,expect,it} from 'vitest';
import {parseDepartmentAnalysis,eligibleAnalysisIds,verifiedStart} from './departmentAnalysis';
const identity={actor_id:'a',organization_id:'lab',project_id:'p',department_id:'d'};
const a={sample_id:'1',lab_id:'S1',state:'ready',started_at:null};
const b={sample_id:'2',lab_id:'S2',state:'recorded',started_at:'2026-12-15T00:00:00Z'};
describe('department commencement response integrity',()=>{
  it('selects ready samples and confirms all requested IDs',()=>{
    const snapshot=parseDepartmentAnalysis({...identity,samples:[b,a]},identity);
    expect(eligibleAnalysisIds(snapshot)).toEqual(['1']);
    expect(verifiedStart(snapshot,['2'])).toBe(true);
    expect(verifiedStart(snapshot,['1','2'])).toBe(false);
    expect(verifiedStart(snapshot,['2','2'])).toBe(false);
    expect(verifiedStart(snapshot,[])).toBe(false);
  });
  it('rejects stale identity, duplicate or inconsistent sample metadata',()=>{
    for(const invalid of [
      {...identity,actor_id:'x',samples:[a]},
      {...identity,samples:[a,a]},
      {...identity,samples:[{...a,state:'recorded'}]},
      {...identity,samples:[{...a,started_at:b.started_at}]},
      {...identity,samples:[{...b,started_at:'invalid'}]},
      {...identity,samples:[{...a,state:'unknown'}]},
    ])expect(()=>parseDepartmentAnalysis(invalid,identity)).toThrow();
  });
});
