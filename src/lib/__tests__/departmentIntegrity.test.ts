import { describe, expect, it } from 'vitest';
import { decodeDepartmentGroups, departmentAdminIdentity } from '../departmentIntegrity';
describe('department catalogue integrity (#9, #18, #58)', () => {
  it('preserves typed analyte groups and rejects malformed or duplicate groups', () => {
    expect(decodeDepartmentGroups([{ key: 'a', label: 'Analyte' }])).toEqual([{ key: 'a', label: 'Analyte' }]);
    expect(decodeDepartmentGroups([])).toEqual([]);
    for (const invalid of [null, {}, ['a'], [{ key: '', label: 'A' }], [{ key: 'a', label: 1 }],
      [{ key: 'a', label: 'A' }, { key: 'a', label: 'B' }]]) {
      expect(() => decodeDepartmentGroups(invalid)).toThrow();
    }
  });
  it('withholds writes during hydration, absent identity or non-admin access', () => {
    const valid = { orgId: 'lab-a', userId: 'admin-a', isAdmin: true, enabled: true };
    expect(departmentAdminIdentity(valid)).toEqual({ orgId: 'lab-a', userId: 'admin-a' });
    for (const patch of [{ enabled: false }, { orgId: null }, { userId: undefined }, { isAdmin: false }]) {
      expect(() => departmentAdminIdentity({ ...valid, ...patch })).toThrow();
    }
  });
});
