import { describe, it, expect } from 'vitest';
import { analyticalReadScope as scope, analyticalGridIssue as grid } from '../analyticalReadScope';
const p = {id:'a',organization_id:'lab'};
const r = {role:'analyst',department_id:'d',lab_section:null};
const r2 = {...r,department_id:'e'};
const c = {sample_id:'s',parameter_config_id:'p',parameter_config:{parameter:{}}};
const ids = new Set(['p']);
describe('analytical read integrity (#9, #33, #54)', () => {
  it('requires a matching loaded identity', () => {
    expect(scope('a',p,[r],false).enabled).toBe(true);
    expect(scope('b',p,[r],false).enabled).toBe(false);
    expect(scope('a',p,[r],true).enabled).toBe(false);
    expect(scope(null,p,[r],false).enabled).toBe(false);
  });
  it('isolates cache identities and normalizes role order', () => {
    expect(scope('a',p,[r],false).key).not.toEqual(scope('a',p,[r2],false).key);
    expect(scope('a',p,[r,r2],false).key).toEqual(scope('a',p,[r2,r],false).key);
    expect(scope('a',p,[r],false).key).not.toEqual(scope('b',{...p,id:'b'},[r],false).key);
    expect(scope('a',p,[r],false).key).not.toEqual(scope('a',{...p,organization_id:'lab2'},[r],false).key);
  });
  it('blocks missing configuration and duplicate cells, permits separate samples', () => {
    expect(grid([c],ids)).toBeNull();
    expect(grid([c,c],ids)).toMatch(/Duplicate/);
    expect(grid([c],new Set())).toMatch(/missing/);
    expect(grid([{...c,parameter_config:null}],ids)).toMatch(/missing/);
    expect(grid([c,{...c,sample_id:'s2'}],ids)).toBeNull();
  });
});
