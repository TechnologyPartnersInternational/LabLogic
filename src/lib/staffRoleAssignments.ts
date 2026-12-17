type LegacySection = 'wet_chemistry' | 'instrumentation' | 'microbiology';

export function legacyLabSection(slug?: string | null): LegacySection | null {
  const section = slug?.replace(/-/g, '_');
  return section === 'wet_chemistry' || section === 'instrumentation' || section === 'microbiology' ? section : null;
}

interface StaffRole { id: string; role: string; department_id: string | null }

/** Standard analyst aliases represent the same assignment when the department UUID agrees. */
function canonicalRole(role: string): string {
  return ['wet_chemistry_analyst', 'instrumentation_analyst', 'microbiology_analyst'].includes(role) ? 'analyst' : role;
}

export function hasAssignedRole(roles: readonly StaffRole[], role: string, departmentId: string | null): boolean {
  return roles.some(existing => canonicalRole(existing.role) === canonicalRole(role) && existing.department_id === departmentId);
}

/** UI safeguard only; the server must independently enforce the last-administrator invariant. */
export function isLastAdminRole(staff: readonly { roles: readonly StaffRole[] }[], roleId: string): boolean {
  const adminRoles = staff.flatMap(user => user.roles).filter(role => role.role === 'admin');
  return adminRoles.length === 1 && adminRoles[0].id === roleId;
}

export type StaffAssignmentRole = 'analyst' | 'lab_supervisor' | 'qa_officer' | 'admin';
type AssignableDepartment = { id: string; is_active: boolean };
export function availableRoleDepartments<T extends AssignableDepartment>(roles: readonly StaffRole[], role: StaffAssignmentRole, departments: readonly T[]): T[] {
  if (role !== 'analyst' && role !== 'lab_supervisor') return [];
  return departments.filter(d => d.is_active && !hasAssignedRole(roles, role, d.id));
}

/** Global roles and departmental assignments are independent. Do not prevent an
 * administrator from holding a separately authorized analytical role. */
export function canAssignStaffRole(roles: readonly StaffRole[], role: StaffAssignmentRole, departments: readonly AssignableDepartment[]): boolean {
  return role === 'analyst' || role === 'lab_supervisor'
    ? availableRoleDepartments(roles, role, departments).length > 0
    : !hasAssignedRole(roles, role, null);
}

export function isAvailableStaffAssignment(roles: readonly StaffRole[], role: StaffAssignmentRole, departmentId: string | null, departments: readonly AssignableDepartment[]): boolean {
  if (role === 'analyst' || role === 'lab_supervisor')
    return !!departmentId && availableRoleDepartments(roles, role, departments).some(d => d.id === departmentId);
  return departmentId === null && canAssignStaffRole(roles, role, departments);
}
