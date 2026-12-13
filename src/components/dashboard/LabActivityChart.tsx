import {
  BarChart,
  Bar,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
  Legend,
} from 'recharts';
import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useDashboardScope } from '@/hooks/useDashboardScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { Skeleton } from '@/components/ui/skeleton';
import { format } from 'date-fns';
import { bucketActivityByDay, lastSevenDaysStart } from '@/lib/dashboardMetrics';

interface DayTickProps {
  x?: number;
  y?: number;
  width?: number;
  visibleTicksCount?: number;
  payload?: { value: string };
}

function DayTick({ x, y, width = 0, visibleTicksCount = 7, payload }: DayTickProps) {
  const [weekday, day, month] = (payload?.value ?? '').split(' ');
  const roomy = width / visibleTicksCount >= 44;
  return (
    <text x={x} y={y} textAnchor="middle" fill="hsl(var(--muted-foreground))" fontSize={11}>
      <tspan x={x} dy="0.9em">{weekday}</tspan>
      <tspan x={x} dy="1.2em">{roomy ? `${day} ${month}` : day}</tspan>
    </text>
  );
}

export function LabActivityChart() {
  const today = format(new Date(), 'yyyy-MM-dd');
  const scope = useDashboardScope();

  const { data: chartData = bucketActivityByDay([], new Date()), isLoading, isError } = useQuery({
    queryKey: ['lab-activity-results', today, ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      const now = new Date();
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      const data = await readReportPages((from, to) => supabase
        .from('results')
        .select(`
          id,
          entered_at,
          parameter_config:parameter_configs!inner(
            parameter:parameters!inner(
              lab_section
            )
          )
        `, { count: 'exact' })
        .eq('organization_id', orgId)
        .gte('entered_at', lastSevenDaysStart(now).toISOString())
        .not('entered_at', 'is', null).order('id').range(from, to));
      return bucketActivityByDay(
        (data || []).map((result) => ({
          enteredAt: result.entered_at,
          labSection: result.parameter_config?.parameter?.lab_section,
        })),
        now,
      );
    }
  });

  const hasData = chartData.some(d => d.wetChem > 0 || d.instrumentation > 0 || d.microbiology > 0);
  const period = `${format(chartData[0].date, 'd MMM')} – ${format(chartData[6].date, 'd MMM yyyy')}`;

  return (
    <div className="lab-section-card">
      <div className="lab-section-header flex-wrap gap-x-4 gap-y-1">
        <div>
          <h2 className="font-semibold text-foreground">Lab Activity, Last 7 Days</h2>
          <p className="text-xs text-muted-foreground">{period}</p>
        </div>
        <span className="text-sm text-muted-foreground">Results entered per day by lab section</span>
      </div>
      
      <div className="p-2 sm:p-4 h-[300px]">
        {!scope.enabled || isLoading ? (
          <Skeleton className="w-full h-full" />
        ) : isError ? (
          <p role="alert" className="text-sm text-destructive">Activity data could not be loaded. Please retry.</p>
        ) : !hasData ? (
          <div className="flex items-center justify-center h-full text-muted-foreground">
            <div className="text-center">
              <p className="font-medium">No Activity in the Last 7 Days</p>
              <p className="text-sm">Results will appear here as they are entered</p>
            </div>
          </div>
        ) : (
          <ResponsiveContainer width="100%" height="100%">
            <BarChart data={chartData} barGap={2}>
              <CartesianGrid strokeDasharray="3 3" className="stroke-border" />
              <XAxis 
                dataKey="label" 
                interval={0}
                height={40}
                tick={<DayTick />}
                axisLine={{ stroke: 'hsl(var(--border))' }}
              />
              <YAxis 
                allowDecimals={false}
                width={32}
                tick={{ fill: 'hsl(var(--muted-foreground))', fontSize: 12 }}
                axisLine={{ stroke: 'hsl(var(--border))' }}
              />
              <Tooltip
                contentStyle={{
                  backgroundColor: 'hsl(var(--card))',
                  border: '1px solid hsl(var(--border))',
                  borderRadius: '8px',
                  boxShadow: '0 4px 12px rgba(0,0,0,0.1)',
                }}
                labelStyle={{ color: 'hsl(var(--foreground))' }}
                labelFormatter={(_, payload) => payload?.[0]?.payload?.fullLabel ?? ''}
              />
              <Legend />
              <Bar 
                dataKey="wetChem" 
                name="Wet Chemistry"
                fill="hsl(var(--primary))" 
                radius={[4, 4, 0, 0]}
              />
              <Bar 
                dataKey="instrumentation" 
                name="Instrumentation"
                fill="hsl(var(--accent))" 
                radius={[4, 4, 0, 0]}
              />
              <Bar 
                dataKey="microbiology" 
                name="Microbiology"
                fill="hsl(var(--warning))" 
                radius={[4, 4, 0, 0]}
              />
            </BarChart>
          </ResponsiveContainer>
        )}
      </div>
    </div>
  );
}
