import { describe, expect, it } from 'vitest';
import { canAccessRoute, canAccessDepartment, matchesDepartment, canActOnReviewStage, canReleaseFromReports, nextReviewStatus, departmentDraftResults, departmentProgressKey, departmentSubmissionSummary } from '../accessPolicy';
const analyst = { isAdmin: false, isLabSupervisor: false, isQaOfficer: false };
const qa = { ...analyst, isQaOfficer: true };
const supervisor = { ...analyst, isLabSupervisor: true };
const admin = { ...analyst, isAdmin: true };
describe('shared route and analytical access policy', () => {
  it.each(['/review','/reports','/completed','/validations','/audit','/config/parameters','/admin/users','/setup'])('denies analyst %s', path => expect(canAccessRoute(path, analyst)).toBe(false));
  it.each(['/review','/reports','/completed','/validations'])('admits QA %s', path => expect(canAccessRoute(path, qa)).toBe(true));
  it('restricts audit history to QA and administrator', () => {
    expect(canAccessRoute('/audit', admin)).toBe(true);
    expect(canAccessRoute('/audit/', qa)).toBe(true);
    expect(canAccessRoute('/audit', supervisor)).toBe(false);
    expect(canAccessRoute('/audit', analyst)).toBe(false);
  });
  it('does not grant QA setup or release permissions', () => {
    expect(canAccessRoute('/setup', qa)).toBe(false);
    expect(canReleaseFromReports(qa)).toBe(false);
    expect(canAccessRoute('/setup', admin)).toBe(true);
  });
  it('requires the role for the actual analytical stage, including dual roles', () => {
    expect(canActOnReviewStage('pending_review', supervisor)).toBe(true);
    expect(canActOnReviewStage('reviewed', supervisor)).toBe(false);
    expect(canActOnReviewStage('pending_review', qa)).toBe(false);
    expect(canActOnReviewStage('reviewed', qa)).toBe(true);
    expect(canActOnReviewStage('reviewed', admin)).toBe(false);
    expect(canActOnReviewStage('reviewed', { ...qa, isLabSupervisor: true })).toBe(true);
    expect(nextReviewStatus('pending_review')).toBe('reviewed');
    expect(nextReviewStatus('reviewed')).toBe('approved');
  });
  it('allows department-only assignments and rejects unassigned departments', () => {
    expect(canAccessDepartment('custom', analyst, [{department_id: 'custom'}])).toBe(true);
    expect(canAccessDepartment('other', analyst, [{department_id: 'custom'}])).toBe(false);
    expect(canAccessDepartment('custom', analyst, [{department_id: null}])).toBe(false);
  });
  it('never lets a legacy section override a different explicit department', () => {
    expect(matchesDepartment({department_id:'other',lab_section:'wet_chemistry'},'wet','wet_chemistry')).toBe(false);
    expect(matchesDepartment({department_id:null,lab_section:'wet_chemistry'},'wet','wet_chemistry')).toBe(true);
    expect(matchesDepartment({department_id:'custom',lab_section:'wet_chemistry'},'custom','custom')).toBe(true);
    expect(matchesDepartment({department_id:null,lab_section:'custom'},'custom','custom')).toBe(false);
  });
});

describe('three-department and custom-department workflow identity',()=>{
  const make=(id:string,department_id:string|null,lab_section:string,status='draft',entered_value:string|null='1')=>
    ({id,status,entered_value,parameter_config:{parameter:{department_id,lab_section}}});
  const rows=[make('ca','wet','wet_chemistry'),make('iron','instrument','instrumentation'),
    make('coliform','micro','microbiology'),make('custom','custom','wet_chemistry'),
    make('legacy',null,'wet_chemistry'),make('approved','wet','wet_chemistry','approved'),
    make('blank','wet','wet_chemistry','draft',' '),make('unentered','wet','wet_chemistry','draft',null)];
  it.each([['wet','wet_chemistry',['ca','legacy']],['instrument','instrumentation',['iron']],
    ['micro','microbiology',['coliform']],['custom','custom_department',['custom']]] as const)('selects only filled draft rows for %s',(department,section,ids)=>{
      expect(departmentDraftResults(rows,department,section).map(r=>r.id)).toEqual(ids);
    });
  it('fails closed for missing assignment and missing catalogue',()=>{
    expect(departmentDraftResults(rows,'','wet_chemistry')).toEqual([]);
    expect(departmentDraftResults([{id:'missing',status:'draft',entered_value:'1'}],'wet','wet_chemistry')).toEqual([]);
  });
  it('does not combine a custom department with its legacy enum in progress',()=>{
    expect(departmentProgressKey(rows[0].parameter_config.parameter)).toBe('department:wet');
    expect(departmentProgressKey(rows[3].parameter_config.parameter)).toBe('department:custom');
    expect(departmentProgressKey(rows[4].parameter_config.parameter)).toBe('wet_chemistry');
    expect(departmentProgressKey(null)).toBe('unknown');
  });
});

describe('own-draft submission eligibility',()=>{
  const row=(id:string,entered_by:string|null,entered_value:string|null,department_id='wet',status='draft')=>
    ({id,entered_by,entered_value,status,parameter_config:{parameter:{department_id,lab_section:'wet_chemistry'}}});
  const rows=[row('mine','a','40'),row('colleague','b','15'),row('blank',null,null),
    row('space','a',' '),row('other-dept','a','12','custom'),row('approved','a','50','wet','approved')];
  it('keeps colleague drafts and blanks out of the selected submission',()=>{
    const result=departmentSubmissionSummary(rows,'wet','wet_chemistry','a');
    expect(result.eligible.map(r=>r.id)).toEqual(['mine']);
    expect(result.blank).toBe(2);
    expect(result.other).toBe(1);
  });
  it('requires an authenticated actor and explicit department',()=>{
    expect(departmentSubmissionSummary(rows,'wet','wet_chemistry',null).eligible).toEqual([]);
    expect(departmentSubmissionSummary(rows,'','wet_chemistry','a').eligible).toEqual([]);
  });
});
