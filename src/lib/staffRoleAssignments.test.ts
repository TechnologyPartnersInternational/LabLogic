import { describe, expect, it } from 'vitest';
import { hasAssignedRole, isLastAdminRole, legacyLabSection } from './staffRoleAssignments';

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
