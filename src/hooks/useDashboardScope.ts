import { useAuth } from '@/hooks/useAuth';
import { canAccessRoute } from '@/lib/accessPolicy';
import { analyticalReadScope } from '@/lib/analyticalReadScope';

/** Partition cached dashboard reads by user, laboratory and current assignments. */
export function useDashboardScope() {
  const { user, profile, loading, roles, isAdmin, isLabSupervisor, isQaOfficer } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const permissions = { isAdmin, isLabSupervisor, isQaOfficer };
  return {
    ...scope,
    canVisit: (path: string) => canAccessRoute(path, permissions),
  };
}
