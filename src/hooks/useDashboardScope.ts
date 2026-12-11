import { useAuth } from '@/hooks/useAuth';
import { canAccessRoute } from '@/lib/accessPolicy';

/** Partition cached dashboard reads by user, laboratory and current assignments. */
export function useDashboardScope() {
  const { user, profile, loading, roles, isAdmin, isLabSupervisor, isQaOfficer } = useAuth();
  const orgId = profile?.id === user?.id ? profile?.organization_id : null;
  const roleKey = roles.map(r => [r.role, r.department_id, r.lab_section].join(':')).sort().join('|');
  const permissions = { isAdmin, isLabSupervisor, isQaOfficer };
  return {
    orgId,
    enabled: !loading && !!user && !!orgId,
    key: [user?.id, orgId, roleKey] as const,
    canVisit: (path: string) => canAccessRoute(path, permissions),
  };
}
