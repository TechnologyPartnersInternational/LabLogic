import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useDashboardScope } from '@/hooks/useDashboardScope';
import { readReportPages, readReportIdBatches } from '@/lib/reportIntegrity';
import { requireExactCount } from '@/lib/dashboardCounts';
import { Skeleton } from '@/components/ui/skeleton';
import { Clock, TrendingUp, TrendingDown, Minus } from 'lucide-react';
import { cn } from '@/lib/utils';
import { format, startOfMonth } from 'date-fns';
import { averageAgeDays, averageTurnaround } from '@/lib/dashboardMetrics';

export function TurnaroundMetrics() {
  const scope = useDashboardScope();
  const { data: metrics, isLoading, isError } = useQuery({
    queryKey: ['turnaround-metrics', ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      const samples = await readReportPages((from, to) => supabase
        .from('samples')
        .select(`
          id,
          created_at,
          status,
          project:projects!inner(
            sample_receipt_date,
            results_issued_date
          )
        `, { count: 'exact' })
        .eq('organization_id', orgId).in('status', ['completed', 'released'])
        .order('id').range(from, to));
      const approvals = await readReportIdBatches(samples.map(s => s.id), (ids, from, to) => supabase
        .from('results').select('id, sample_id, approved_at', { count: 'exact' })
        .eq('organization_id', orgId).in('sample_id', ids).eq('status', 'approved')
        .order('id').range(from, to));
      const datesBySample = new Map<string, (string | null)[]>();
      for (const row of approvals) {
        const dates = datesBySample.get(row.sample_id) ?? [];
        dates.push(row.approved_at);
        datesBySample.set(row.sample_id, dates);
      }

      const turnaround = averageTurnaround(
        (samples || []).map((sample) => ({
          receivedDate: sample.project?.sample_receipt_date ?? sample.created_at,
          approvedDates: datesBySample.get(sample.id) ?? [],
          releaseDate: sample.status === 'released' ? sample.project?.results_issued_date ?? null : null,
        })),
      );

      const pendingSamples = await readReportPages((from, to) => supabase
        .from('samples')
        .select('id, created_at, project:projects!inner(sample_receipt_date)', { count: 'exact' })
        .eq('organization_id', orgId).in('status', ['received', 'in_progress'])
        .order('id').range(from, to));

      const avgPendingDays = averageAgeDays(
        (pendingSamples || []).map((s) => s.project?.sample_receipt_date ?? s.created_at),
        new Date(),
      );

      const releasedProjects = await supabase
        .from('projects')
        .select('id', { count: 'exact', head: true })
        .eq('organization_id', orgId).eq('status', 'completed')
        .gte('results_issued_date', format(startOfMonth(new Date()), 'yyyy-MM-dd'));

      return {
        avgTurnaround: turnaround.averageDays,
        samplesCompleted: turnaround.sampleCount,
        avgPendingDays,
        pendingSampleCount: pendingSamples?.length || 0,
        releasedThisMonth: requireExactCount(releasedProjects),
      };
    }
  });

  return (
    <div className="lab-section-card">
      <div className="lab-section-header">
        <div className="flex items-center gap-2">
          <Clock className="w-5 h-5 text-accent" />
          <h2 className="font-semibold text-foreground">Turnaround Metrics</h2>
        </div>
      </div>
      
      <div className="p-4 space-y-4">
        {!scope.enabled || isLoading ? (
          <div className="space-y-4">
            <Skeleton className="h-20" />
            <Skeleton className="h-20" />
          </div>
        ) : isError ? (
          <p role="alert" className="text-sm text-destructive">Turnaround data could not be loaded. Please retry.</p>
        ) : (
          <>
            {/* Average Turnaround Time */}
            <div className="p-4 rounded-lg bg-accent/5 border border-accent/20">
              <div className="flex items-start justify-between">
                <div>
                  <p className="text-sm font-medium text-muted-foreground">
                    Avg. Turnaround Time
                  </p>
                  <div className="mt-1 flex items-baseline gap-2">
                    <span className="text-3xl font-bold text-accent">
                      {metrics?.avgTurnaround || 0}
                    </span>
                    <span className="text-sm text-muted-foreground">days</span>
                  </div>
                  <p className="mt-1 text-xs text-muted-foreground">
                    Received to approval or release, {metrics?.samplesCompleted || 0} finished samples
                  </p>
                </div>
                <div className="p-2 rounded-lg bg-accent/10">
                  <TrendingUp className="w-5 h-5 text-accent" />
                </div>
              </div>
            </div>

            {/* Pending Samples Age */}
            <div className={cn(
              "p-4 rounded-lg border",
              metrics?.avgPendingDays && metrics.avgPendingDays > 7 
                ? "bg-warning/5 border-warning/20" 
                : "bg-muted/50 border-border"
            )}>
              <div className="flex items-start justify-between">
                <div>
                  <p className="text-sm font-medium text-muted-foreground">
                    Avg. Pending Age
                  </p>
                  <div className="mt-1 flex items-baseline gap-2">
                    <span className={cn(
                      "text-3xl font-bold",
                      metrics?.avgPendingDays && metrics.avgPendingDays > 7 
                        ? "text-warning" 
                        : "text-foreground"
                    )}>
                      {metrics?.avgPendingDays || 0}
                    </span>
                    <span className="text-sm text-muted-foreground">days</span>
                  </div>
                  <p className="mt-1 text-xs text-muted-foreground">
                    {metrics?.pendingSampleCount || 0} samples awaiting completion
                  </p>
                </div>
                <div className={cn(
                  "p-2 rounded-lg",
                  metrics?.avgPendingDays && metrics.avgPendingDays > 7 
                    ? "bg-warning/10" 
                    : "bg-muted"
                )}>
                  {metrics?.avgPendingDays && metrics.avgPendingDays > 7 ? (
                    <TrendingDown className="w-5 h-5 text-warning" />
                  ) : (
                    <Minus className="w-5 h-5 text-muted-foreground" />
                  )}
                </div>
              </div>
            </div>

            {/* Released This Month */}
            <div className="p-4 rounded-lg bg-success/5 border border-success/20">
              <div className="flex items-start justify-between">
                <div>
                  <p className="text-sm font-medium text-muted-foreground">
                    Released This Month
                  </p>
                  <div className="mt-1 flex items-baseline gap-2">
                    <span className="text-3xl font-bold text-success">
                      {metrics?.releasedThisMonth || 0}
                    </span>
                    <span className="text-sm text-muted-foreground">projects</span>
                  </div>
                </div>
                <div className="p-2 rounded-lg bg-success/10">
                  <TrendingUp className="w-5 h-5 text-success" />
                </div>
              </div>
            </div>
          </>
        )}
      </div>
    </div>
  );
}
