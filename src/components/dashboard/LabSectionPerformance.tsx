import { useQuery } from '@tanstack/react-query';
import { useDashboardScope } from '@/hooks/useDashboardScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { supabase } from '@/integrations/supabase/client';
import { Skeleton } from '@/components/ui/skeleton';
import { FlaskConical, TrendingUp, TrendingDown, Minus } from 'lucide-react';
import { cn } from '@/lib/utils';
import { averageTurnaround } from '@/lib/dashboardMetrics';
import { groupDepartmentRows, summarizeDepartmentStatuses } from '@/lib/departmentDashboard';

export function LabSectionPerformance() {
  const scope = useDashboardScope();
  const { data: sectionStats = [], isLoading, isError } = useQuery({
    queryKey: ['lab-section-performance', ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      // Get results with their lab sections
      if (!scope.orgId) throw new Error('Laboratory scope required');
      const orgId = scope.orgId;
      const departments = await readReportPages((from, to) => supabase.from('departments')
        .select('id, name', {count:'exact'}).eq('organization_id', orgId).order('id').range(from,to));
      const results = await readReportPages((from, to) => supabase
        .from('results')
        .select(`
          id,
          status,
          created_at,
          approved_at,
          sample:samples(
            created_at,
            project:projects(sample_receipt_date)
          ),
          parameter_config:parameter_configs(
            parameter:parameters(
              lab_section, department_id
            )
          )
        `, { count: 'exact' })
        .eq('organization_id', orgId)
        .order('id').range(from, to));

      const stats = groupDepartmentRows(results, departments, r => r.parameter_config?.parameter).map(group => {
        const counts = summarizeDepartmentStatuses(group.rows);
        const turnaround = averageTurnaround(group.rows.filter(r => r.status === 'approved').map(result => ({
          receivedDate: result.sample?.project?.sample_receipt_date ?? result.sample?.created_at ?? null,
          approvedDates: [result.approved_at],
          releaseDate: null,
        })));
        return { section: group.key, label: group.label, totalResults: counts.total,
          approvedResults: counts.approved, pendingResults: counts.pending, rejectedResults: counts.rejected,
          otherResults: counts.other, approvalRate: counts.approvalRate, turnaround };
      });

      return stats;
    }
  });

  const getTrendIcon = (rate: number) => {
    if (rate >= 90) return <TrendingUp className="w-4 h-4 text-success" />;
    if (rate >= 70) return <Minus className="w-4 h-4 text-warning" />;
    return <TrendingDown className="w-4 h-4 text-destructive" />;
  };

  return (
    <div className="lab-section-card">
      <div className="lab-section-header">
        <h2 className="font-semibold text-foreground">Department Performance</h2>
        <span className="text-sm text-muted-foreground">Visible results · approval rates & throughput</span>
      </div>
      
      <div className="p-4 space-y-4">
        {!scope.enabled || isLoading ? (
          <div className="space-y-4">
            {[1, 2, 3].map((i) => (
              <Skeleton key={i} className="h-24" />
            ))}
          </div>
        ) : isError ? (
          <p role="alert" className="text-sm text-destructive">Laboratory performance data could not be loaded. Please retry.</p>
        ) : sectionStats.every(s => s.totalResults === 0) ? (
          <div className="py-8 text-center text-muted-foreground">
            <FlaskConical className="w-10 h-10 mx-auto mb-2 opacity-50" />
            <p>No results data available yet</p>
          </div>
        ) : (
          sectionStats.map((section) => (
            <div 
              key={section.section}
              className="p-4 rounded-lg border bg-card"
            >
              <div className="flex items-center justify-between mb-3">
                <div className="flex items-center gap-3">
                  <div className="p-2 rounded-lg bg-accent/10 text-accent">
                    <FlaskConical className="w-5 h-5" />
                  </div>
                  <div>
                    <h3 className="font-medium text-foreground">{section.label}</h3>
                    <p className="text-xs text-muted-foreground">
                      {section.totalResults} total results
                    </p>
                  </div>
                </div>
                <div className="flex items-center gap-2">
                  {getTrendIcon(section.approvalRate)}
                  <span className={cn(
                    "text-lg font-bold",
                    section.approvalRate >= 90 ? 'text-success' :
                    section.approvalRate >= 70 ? 'text-warning' :
                    'text-destructive'
                  )}>
                    {section.approvalRate}%
                  </span>
                </div>
              </div>

              {/* Progress bar showing breakdown */}
              <div className="space-y-2">
                <div className="flex h-2 rounded-full overflow-hidden bg-muted">
                  {section.totalResults > 0 && (
                    <>
                      <div 
                        className="bg-success transition-all"
                        style={{ width: `${(section.approvedResults / section.totalResults) * 100}%` }}
                      />
                      <div 
                        className="bg-warning transition-all"
                        style={{ width: `${(section.pendingResults / section.totalResults) * 100}%` }}
                      />
                      <div 
                        className="bg-destructive transition-all"
                        style={{ width: `${(section.rejectedResults / section.totalResults) * 100}%` }}
                      />
                    </>
                  )}
                </div>
                
                <div className="flex items-center justify-between text-xs text-muted-foreground">
                  <div className="flex flex-wrap items-center gap-3">
                    <span className="flex items-center gap-1">
                      <span className="w-2 h-2 rounded-full bg-success" />
                      {section.approvedResults} approved
                    </span>
                    <span className="flex items-center gap-1">
                      <span className="w-2 h-2 rounded-full bg-warning" />
                      {section.pendingResults} pending
                    </span>
                    {section.otherResults > 0 && (
                      <span>{section.otherResults} draft / other</span>
                    )}
                    {section.rejectedResults > 0 && (
                      <span className="flex items-center gap-1">
                        <span className="w-2 h-2 rounded-full bg-destructive" />
                        {section.rejectedResults} rejected
                      </span>
                    )}
                  </div>
                  {section.turnaround.sampleCount > 0 && (
                    <span className="text-muted-foreground">
                      Avg. {section.turnaround.averageDays}d received to approval
                    </span>
                  )}
                </div>
              </div>
            </div>
          ))
        )}
      </div>
    </div>
  );
}
