import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useDashboardScope } from '@/hooks/useDashboardScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { requireExactCount } from '@/lib/dashboardCounts';

export function useWorkflowControl() {
  const scope = useDashboardScope();
  return useQuery({
    queryKey: ['dashboard-workflow-control', ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory unavailable');
      const orgId = scope.orgId;
      const [samples, results, departments] = await Promise.all([
        readReportPages((from, to) => supabase.from('samples')
          .select('id, project_id, status, created_at', { count: 'exact' })
          .eq('organization_id', orgId).order('id').range(from, to)),
        readReportPages((from, to) => supabase.from('results')
          .select('id, sample_id, status, updated_at, parameter_config:parameter_configs(parameter:parameters(department_id, lab_section))', { count: 'exact' })
          .eq('organization_id', orgId).order('id').range(from, to)),
        readReportPages((from, to) => supabase.from('departments')
          .select('id, name', { count: 'exact' })
          .eq('organization_id', orgId).order('id').range(from, to)),
      ]);
      return { samples, results, departments };
    },
  });
}

export function useRecordedAlertCount() {
  const scope = useDashboardScope();
  return useQuery({
    queryKey: ['dashboard-persisted-alert-count', ...scope.key],
    enabled: scope.enabled && scope.canVisit('/validations'),
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory unavailable');
      return requireExactCount(await supabase.from('validation_errors')
        .select('id', { count: 'exact', head: true }).eq('organization_id', scope.orgId)
        .eq('resolved', false));
    },
  });
}
