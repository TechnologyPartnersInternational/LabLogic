import { describe, expect, it } from 'vitest';
import { bucketDepartmentActivity, groupDepartmentRows, summarizeDepartmentStatuses } from './departmentDashboard';

describe('department dashboard completeness', () => {
  const departments = [{id:'a',name:'Wet Chemistry'}, {id:'b',name:'Custom Metals'}];
  const timestamp = new Date(2026, 11, 12, 10).toISOString();
  const rows = Array.from({length: 1301}, (_, i) => ({
    parameter: {department_id: i < 1001 ? 'a' : 'b', lab_section:'wet_chemistry'},
    status: i < 1001 ? 'approved' : 'draft', timestamp,
  }));
  it('preserves all 1301 visible results and separates explicit custom departments sharing one legacy section', () => {
    const groups = groupDepartmentRows(rows, departments, r => r.parameter);
    expect(groups.reduce((total,g)=>total+g.rows.length,0)).toBe(1301);
    expect(groups.find(g=>g.key==='department:a')?.rows.length).toBe(1001);
    expect(groups.find(g=>g.key==='department:b')?.rows.length).toBe(300);
    expect(groups.find(g=>g.key==='department:b')?.label).toBe('Custom Metals');
  });
  it('keeps legacy, inaccessible and unassigned results visible without assigning them to the wrong department', () => {
    const groups = groupDepartmentRows([{p:{department_id:'a',lab_section:'wet_chemistry'}},{p:{lab_section:'wet_chemistry'}},{p:{department_id:'missing'}},{p:null}],departments,r=>r.p);
    expect(groups.map(g=>g.key).sort()).toEqual(['department:a','department:missing','legacy:wet_chemistry','unassigned']);
    expect(groups.find(g=>g.key==='department:missing')?.label).toContain('Unavailable');
  });
  it('counts all statuses, including drafts and revision-required records', () => {
    expect(summarizeDepartmentStatuses([{status:'approved'},{status:'draft'},{status:'reviewed'},{status:'pending_review'},{status:'rejected'},{status:'revision_required'}]))
      .toEqual({total:6,approved:1,pending:2,rejected:2,other:1,approvalRate:17});
  });
  it('does not drop custom-department activity or count absent and invalid times', () => {
    const groups = groupDepartmentRows(rows,departments,r=>r.parameter);
    const days=[new Date(2026,11,11),new Date(2026,11,12)];
    expect(bucketDepartmentActivity(groups,days,r=>r.timestamp).map(v=>v[1]).sort((a,b)=>a-b)).toEqual([300,1001]);
    expect(bucketDepartmentActivity([{key:'x',label:'x',rows:[null,'bad',new Date(2026,11,10).toISOString(),timestamp]}],days,r=>r)).toEqual([[0,1]]);
  });
});
