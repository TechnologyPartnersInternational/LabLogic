import { useState, type ReactNode } from 'react';
import { ChevronDown, Activity, CalendarDays, ClipboardList, Archive, ShieldAlert, Clock3, ArrowRight } from 'lucide-react';
import { Link } from 'react-router-dom';
import { Button } from '@/components/ui/button';
import { WorkflowControl } from '@/components/dashboard/WorkflowControl';
import { TodaySummary } from '@/components/dashboard/TodaySummary';
import { TurnaroundMetrics } from '@/components/dashboard/TurnaroundMetrics';
import { LabSectionPerformance } from '@/components/dashboard/LabSectionPerformance';
import { LabActivityChart } from '@/components/dashboard/LabActivityChart';
import { PendingSamples } from '@/components/dashboard/PendingSamples';
import { SampleStatusSyncManager } from '@/components/reports/SampleStatusSyncManager';
import { CompletedProjectsList } from '@/components/dashboard/CompletedProjectsList';
import { ValidationAlerts } from '@/components/dashboard/ValidationAlerts';
import { AnalysisTimeline } from '@/components/dashboard/AnalysisTimeline';
import { useDashboardScope } from '@/hooks/useDashboardScope';
import { formatLabDate, labToday } from '@/lib/labDates';
import './workflow-control.css';

function DetailSection({ title, icon, children }: { title: string; icon: ReactNode; children: ReactNode }) {
  const [open, setOpen] = useState(false);
  return <details className="wfc-card wfc-detail" onToggle={event => setOpen(event.currentTarget.open)}>
    <summary>{icon}<span>{title}</span><ChevronDown size={17} className="wfc-detail-chevron" aria-hidden="true" /></summary>
    {open && <div className="wfc-detail-body">{children}</div>}
  </details>;
}

export default function Dashboard() {
  const scope = useDashboardScope();
  return (
    <>
      <SampleStatusSyncManager />
      <div className="workflow-control">
        <section className="wfc-page-heading">
          <div>
            <h2>Workflow control</h2>
            <p>Monitor laboratory work from analysis through approval and release.</p>
          </div>
          <div className="wfc-heading-actions">
            <time dateTime={labToday()}>{formatLabDate(labToday())}</time>
            {scope.canVisit('/review') && <Button asChild size="sm"><Link to="/review">Review queue <ArrowRight size={15} aria-hidden="true" /></Link></Button>}
          </div>
        </section>
        <WorkflowControl key={JSON.stringify(scope.key)} />
        <section className="wfc-additional" aria-label="Additional laboratory views">
          <h2>Laboratory detail</h2>
          <div className="wfc-detail-grid">
            <DetailSection title="Activity and today's summary" icon={<Activity size={17} aria-hidden="true" />}>
              <TodaySummary /><LabActivityChart />
            </DetailSection>
            <DetailSection title="Turnaround and department performance" icon={<Clock3 size={17} aria-hidden="true" />}>
              <TurnaroundMetrics /><LabSectionPerformance />
            </DetailSection>
            {scope.canVisit('/projects') && <DetailSection title="Project timeline" icon={<CalendarDays size={17} aria-hidden="true" />}>
              <AnalysisTimeline />
            </DetailSection>}
            {scope.canVisit('/samples') && <DetailSection title="Pending samples" icon={<ClipboardList size={17} aria-hidden="true" />}>
              <PendingSamples />
            </DetailSection>}
            {scope.canVisit('/completed') && <DetailSection title="Recently completed projects" icon={<Archive size={17} aria-hidden="true" />}>
              <CompletedProjectsList />
            </DetailSection>}
            {scope.canVisit('/validations') && <DetailSection title="Recorded validation alerts" icon={<ShieldAlert size={17} aria-hidden="true" />}>
              <ValidationAlerts />
            </DetailSection>}
          </div>
        </section>
      </div>
    </>
  );
}
