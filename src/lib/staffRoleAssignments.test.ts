import { describe, expect, it } from 'vitest';
import { hasAssignedRole, isLastAdminRole, legacyLabSection, availableRoleDepartments, canAssignStaffRole, isAvailableStaffAssignment } from './staffRoleAssignments';

describe('laboratory staff role assignments', () => {
  it('maps only supported legacy sections and keeps custom departments explicit', () => {
    expect(legacyLabSection('wet-chemistry')).toBe('wet_chemistry');
    expect(legacyLabSection('instrumentation')).toBe('instrumentation');
    expect(legacyLabSection('microbiology')).toBe('microbiology');
    expect(legacyLabSection('custom-mining-lab')).toBeNull();
    expect(legacyLabSection()).toBeNull();
  });
  it('detects duplicate analyst assignments without conflating custom department IDs', () => {
    const roles = [{id:'r1',role:'wet_chemistry_analyst',department_id:'d1'}];
    expect(hasAssignedRole(roles,'analyst','d1')).toBe(true);
    expect(hasAssignedRole(roles,'wet_chemistry_analyst','d2')).toBe(false);
    expect(hasAssignedRole(roles,'lab_supervisor','d1')).toBe(false);
  });
  it('blocks only removal of the last visible administrator role', () => {
    const first = {roles:[{id:'a',role:'admin',department_id:null}]};
    const analyst = {roles:[{id:'b',role:'wet_chemistry_analyst',department_id:'d1'}]};
    const second = {roles:[{id:'c',role:'admin',department_id:null}]};
    expect(isLastAdminRole([first,analyst],'a')).toBe(true);
    expect(isLastAdminRole([first,analyst],'b')).toBe(false);
    expect(isLastAdminRole([first,second],'a')).toBe(false);
  });
});

describe('available staff role assignments (#16 ROLE-11)', () => {
  const departments = [{id:'wet',is_active:true},{id:'custom',is_active:true},{id:'inactive',is_active:false}];
  const roles = [{id:'a',role:'admin',department_id:null},{id:'b',role:'wet_chemistry_analyst',department_id:'wet'}];
  it('excludes duplicate global roles but permits separate analytical duties for administrators', () => {
    expect(canAssignStaffRole(roles,'admin',departments)).toBe(false);
    expect(canAssignStaffRole(roles,'qa_officer',departments)).toBe(true);
    expect(canAssignStaffRole(roles,'lab_supervisor',departments)).toBe(true);
  });
  it('shows only active departments without an existing equivalent assignment', () => {
    expect(availableRoleDepartments(roles,'analyst',departments)).toEqual([departments[1]]);
    expect(availableRoleDepartments(roles,'lab_supervisor',departments)).toEqual(departments.slice(0,2));
    expect(canAssignStaffRole(roles,'analyst',[departments[0],departments[2]])).toBe(false);
    expect(canAssignStaffRole(roles,'analyst',[])).toBe(false);
  });
  it('rejects stale, missing, inactive or inapplicable selections', () => {
    expect(isAvailableStaffAssignment(roles,'analyst','custom',departments)).toBe(true);
    for (const dept of ['wet','inactive','missing',null])
      expect(isAvailableStaffAssignment(roles,'analyst',dept,departments)).toBe(false);
    expect(isAvailableStaffAssignment(roles,'qa_officer','custom',departments)).toBe(false);
    expect(isAvailableStaffAssignment(roles,'qa_officer',null,departments)).toBe(true);
    expect(isAvailableStaffAssignment(roles,'admin',null,departments)).toBe(false);
  });
});
