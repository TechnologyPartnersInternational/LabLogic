import type { ReactNode } from 'react';
import { cn } from '@/lib/utils';
import { Progress } from '@/components/ui/progress';
import './workspace.css';

export function WorkspaceHeading({ title, description, actions }: { title: string; description?: string; actions?: ReactNode }) {
  return <div className="workspace-heading">
    <div><h2>{title}</h2>{description && <p>{description}</p>}</div>
    {actions && <div className="workspace-actions">{actions}</div>}
  </div>;
}

export interface WorkspaceMetric {
  label: string;
  value: number | string;
  detail?: string;
  active?: boolean;
  onSelect?: () => void;
}

export function MetricStrip({ metrics, label = 'Summary' }: { metrics: readonly WorkspaceMetric[]; label?: string }) {
  return <div className="workspace-metrics" role="group" aria-label={label}>
    {metrics.map(metric => {
      const contents = <><span className="workspace-metric-label">{metric.label}</span><strong>{metric.value}</strong>{metric.detail && <span className="workspace-metric-detail">{metric.detail}</span>}</>;
      return metric.onSelect
        ? <button type="button" key={metric.label} aria-pressed={!!metric.active} className={cn('workspace-metric', metric.active && 'workspace-metric-active')} onClick={metric.onSelect}>{contents}</button>
        : <div key={metric.label} className="workspace-metric">{contents}</div>;
    })}
  </div>;
}

export function RegisterHeader({ title, children, count }: { title: string; children?: ReactNode; count?: ReactNode }) {
  return <div className="workspace-register-header">
    <div className="workspace-register-title"><h3>{title}</h3>{count != null && <span className="text-xs text-muted-foreground">{count}</span>}</div>
    {children && <div className="workspace-toolbar">{children}</div>}
  </div>;
}

export function CountProgress({ value, total, kind = 'approved' }: { value: number; total: number; kind?: 'entered' | 'approved' }) {
  if (!total) return <span className="text-xs text-muted-foreground">—</span>;
  const percent = Math.round(value / total * 100);
  return <div className={cn('workspace-progress', kind === 'entered' && 'workspace-progress-entered')}>
    <div className="flex items-center justify-between gap-2 text-xs"><span className="font-medium">{value} / {total}</span><span className="text-muted-foreground">{percent}%</span></div>
    <Progress value={percent} className="h-1.5" aria-label={kind === 'entered' ? 'Results entered' : 'Completed or approved'} />
  </div>;
}
