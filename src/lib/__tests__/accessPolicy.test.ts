import { describe, expect, it } from 'vitest';
import { canAccessRoute, canAccessDepartment, matchesDepartment, canActOnReviewStage, canReleaseFromReports, nextReviewStatus } from '../accessPolicy';
const analyst = { isAdmin: false, isLabSupervisor: false, isQaOfficer: false };
const qa = { ...analyst, isQaOfficer: true };
const supervisor = { ...analyst, isLabSupervisor: true };
const admin = { ...analyst, isAdmin: true };
describe('shared route and analytical access policy', () => {
  it.each(['/review','/reports','/completed','/validations','/config/parameters','/admin/users','/setup'])('denies analyst %s', path => expect(canAccessRoute(path, analyst)).toBe(false));
  it.each(['/review','/reports','/completed','/validations'])('admits QA %s', path => expect(canAccessRoute(path, qa)).toBe(true));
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
