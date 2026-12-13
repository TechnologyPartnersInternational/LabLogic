import { QuickStats } from '@/components/dashboard/QuickStats';
import { TodaySummary } from '@/components/dashboard/TodaySummary';
import { UrgentActionsList } from '@/components/dashboard/UrgentActionsList';
import { LabSectionPerformance } from '@/components/dashboard/LabSectionPerformance';
import { RecentProjects } from '@/components/dashboard/RecentProjects';
import { WorkflowFunnel } from '@/components/dashboard/WorkflowFunnel';
import { TurnaroundMetrics } from '@/components/dashboard/TurnaroundMetrics';
import { LabActivityChart } from '@/components/dashboard/LabActivityChart';
import { PendingSamples } from '@/components/dashboard/PendingSamples';
import { SampleStatusSyncManager } from '@/components/reports/SampleStatusSyncManager';
import { CompletedProjectsList } from '@/components/dashboard/CompletedProjectsList';
import { ValidationAlerts } from '@/components/dashboard/ValidationAlerts';

import { AnalysisTimeline } from '@/components/dashboard/AnalysisTimeline';
import { useDashboardScope } from '@/hooks/useDashboardScope';
import { Link } from 'react-router-dom';

export default function Dashboard() {
  const scope = useDashboardScope();
  return (
    <>
      {/* Auto-sync sample statuses when results are approved */}
      <SampleStatusSyncManager />
      
      <div className="space-y-6 overview">
        <section className="overview-title">
          <p className="text-xs uppercase tracking-widest text-muted-foreground">{new Date().toLocaleDateString(undefined, { weekday:'long', day:'numeric', month:'long', year:'numeric' })}</p>
          <h2 className="text-3xl lg:text-4xl font-semibold tracking-tight my-4">Laboratory overview</h2>
          {scope.canVisit('/review') && <Link className="inline-flex rounded-md bg-primary text-primary-foreground px-4 py-2.5 text-sm" to="/review">Open review queue →</Link>}
        </section>
        {/* Quick Stats Bar - Overview of key workflow stages */}
        <QuickStats />

        <div className="grid xl:grid-cols-[minmax(0,2fr)_minmax(280px,1fr)] gap-6">
          {scope.canVisit('/projects') && <AnalysisTimeline />}
          <UrgentActionsList />
        </div>
        <TodaySummary />

        {/* Main Content Grid */}
        <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
          {/* Left Column - Urgent Actions & Projects */}
          <div className="lg:col-span-2 space-y-6">

            
            {/* Lab Activity Chart */}
            <LabActivityChart />
            
            {/* Active Projects */}
            <RecentProjects />

            {/* Recently Completed Projects */}
            <CompletedProjectsList />
          </div>

          {/* Right Column - Performance & Metrics */}
          <div className="space-y-6 overview">
        <section className="overview-title">
          <p className="text-xs uppercase tracking-widest text-muted-foreground">{new Date().toLocaleDateString(undefined, { weekday:'long', day:'numeric', month:'long', year:'numeric' })}</p>
          <h2 className="text-3xl lg:text-4xl font-semibold tracking-tight my-4">Laboratory overview</h2>
          {scope.canVisit('/review') && <Link className="inline-flex rounded-md bg-primary text-primary-foreground px-4 py-2.5 text-sm" to="/review">Open review queue →</Link>}
        </section>
            {/* Validation Alerts */}
            <ValidationAlerts />

            {/* Lab Section Performance */}
            <LabSectionPerformance />
            
            {/* Approval Pipeline */}
            <WorkflowFunnel />
            
            {/* Turnaround Metrics */}
            <TurnaroundMetrics />
          </div>
        </div>

        {/* Pending Samples Table - Full Width */}
        <PendingSamples />
      </div>
    </>
  );
}
