/** Decode the typed database JSON rather than casting catalogue metadata. */
export function decodeDepartmentGroups(value: unknown): Array<{ key: string; label: string }> {
  if (!Array.isArray(value)) throw new Error('Invalid department analyte groups');
  const keys = new Set<string>();
  return value.map(group => {
    if (!group || typeof group !== 'object' || Array.isArray(group) ||
        typeof group.key !== 'string' || !group.key.trim() ||
        typeof group.label !== 'string' || !group.label.trim() || keys.has(group.key)) {
      throw new Error('Invalid or duplicate department analyte group');
    }
    keys.add(group.key);
    return { key: group.key, label: group.label };
  });
}

export function departmentAdminIdentity(scope: { orgId: string | null; enabled: boolean; userId: string | undefined; isAdmin: boolean }) {
  if (!scope.enabled || !scope.orgId || !scope.userId || !scope.isAdmin) {
    throw new Error('Authenticated laboratory administrator required');
  }
  return { orgId: scope.orgId, userId: scope.userId };
}
