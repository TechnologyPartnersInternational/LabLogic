import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useDashboardScope } from './useDashboardScope';
import { requireExactCount } from '@/lib/dashboardCounts';
import type { Database } from '@/integrations/supabase/types';

type ResultStatus = Database['public']['Enums']['result_status'];
export function useDashboardCounts() {
  const scope = useDashboardScope();
  return useQuery({
    queryKey: ['dashboard-exact-counts', ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      const org = scope.orgId;
      if (!org) throw new Error('Laboratory unavailable');
      const resultCount = (status: ResultStatus) => supabase.from('results')
        .select('id, samples!inner(status)', { count: 'exact', head: true }).eq('organization_id', org).eq('status', status).neq('samples.status','cancelled');
      const [active, pending, completed, draft, review, reviewed, approved, rejected, revisions] = await Promise.all([
        supabase.from('projects').select('id', { count: 'exact', head: true }).eq('organization_id', org).eq('status', 'active'),
        supabase.from('samples').select('id', { count: 'exact', head: true }).eq('organization_id', org).in('status', ['received', 'in_progress']),
        supabase.from('samples').select('id', { count: 'exact', head: true }).eq('organization_id', org).eq('status', 'completed'),
        resultCount('draft'), resultCount('pending_review'), resultCount('reviewed'),
        resultCount('approved'), resultCount('rejected'), resultCount('revision_required'),
      ]);
      return {
        activeProjects: requireExactCount(active),
        pendingSamples: requireExactCount(pending),
        completedSamples: requireExactCount(completed),
        draft: requireExactCount(draft),
        pending_review: requireExactCount(review),
        reviewed: requireExactCount(reviewed),
        approved: requireExactCount(approved),
        rejected: requireExactCount(rejected) + requireExactCount(revisions),
      };
    },
  });
}
