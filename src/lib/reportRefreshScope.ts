/** Shared query/subscription identity for the read-only reporting refresh. */
export function reportReadScope(userId: string | undefined, profile: { id: string; organization_id: string | null } | null, roles: readonly {role: string; department_id: string | null}[], loading: boolean) {
  const canRead = roles.some(r => ['admin', 'lab_supervisor', 'qa_officer'].includes(r.role));
  const orgId = !loading && canRead && userId && profile?.id === userId ? profile.organization_id : null;
  const roleKey = roles.map(r => `${r.role}:${r.department_id ?? ''}`).sort().join('|');
  return {orgId, userId, roleKey, enabled: !!orgId && !!userId};
}
export type ReportReadScope = ReturnType<typeof reportReadScope>;

export function isCurrentReportQuery(key: readonly unknown[], scope: ReportReadScope): boolean {
  if (!scope.enabled) return false;
  const offset = key[0] === 'releasable-projects' ? 1 : key[0] === 'project-report' ? 2 : -1;
  return offset !== -1 && key.length === offset + 3 && key[offset] === scope.orgId && key[offset + 1] === scope.userId && key[offset + 2] === scope.roleKey;
}

export function isCurrentReportUpdate(row: unknown, scope: ReportReadScope): boolean {
  return scope.enabled && typeof row === 'object' && row !== null && 'organization_id' in row && row.organization_id === scope.orgId;
}

/** The dashboard uses analytical cache keys in user/lab/role order. */
export function isCurrentDashboardQuery(key: readonly unknown[], scope: ReportReadScope): boolean {
  if (!scope.enabled) return false;
  const prefix = key[0];
  const plain = ['dashboard-workflow-control','dashboard-exact-counts','dashboard-persisted-alert-count',
    'projects','samples','urgent-actions','lab-section-performance','turnaround-metrics','validation-alerts'];
  const offset = typeof prefix === 'string' && plain.includes(prefix) && key.length === 4 ? 1
    : prefix === 'today-summary' && key.length === 5 ? 1
    : prefix === 'lab-activity-results' && key.length === 5 ? 2
    : prefix === 'results' && key[1] === 'sample' && key.length === 6 ? 3 : -1;
  return offset !== -1 && key[offset] === scope.userId && key[offset+1] === scope.orgId && key[offset+2] === scope.roleKey;
}
