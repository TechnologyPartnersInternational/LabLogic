import { useMemo, useState } from 'react';
import { ArrowRight, CheckCircle2, ChevronLeft, ChevronRight, ChevronDown, Clock3, ShieldAlert, Search } from 'lucide-react';
import { Link } from 'react-router-dom';
import { useDashboardCounts } from '@/hooks/useDashboardCounts';
import { useDashboardScope } from '@/hooks/useDashboardScope';
import { useProjects } from '@/hooks/useProjects';
import { useReleasableProjects } from '@/hooks/useReportData';
import { partitionReleaseProjects } from '@/lib/releaseRegister';
import { useWorkflowControl, useRecordedAlertCount } from '@/hooks/useWorkflowControl';
import { countAgedPendingSamples, summarizeProjectWork, summarizeWorkflowDepartments, workflowLabels, workflowStages, type WorkflowFilter, type WorkflowStage } from '@/lib/workflowControl';
import { formatLabDate } from '@/lib/labDates';
import { cn } from '@/lib/utils';
import { UrgentActionsList } from './UrgentActionsList';
import { Skeleton } from '@/components/ui/skeleton';

const PAGE_SIZE = 6;
const number = new Intl.NumberFormat('en');
const stageTone: Record<WorkflowStage, string> = {
  draft: 'draft', pending_review: 'review', reviewed: 'qa', approved: 'approved', revision: 'revision',
};

const stageDescriptions: Record<WorkflowStage, string> = {
  draft: 'Results in analysis',
  pending_review: 'Awaiting supervisor review',
  reviewed: 'Awaiting final QA approval',
  approved: 'Approved results',
  revision: 'Rejected or revision required',
};

function formatCount(value: number | undefined) {
  return value === undefined ? '—' : number.format(value);
}

function RetryNotice({ message, retry }: { message: string; retry: () => void }) {
  return <p role="alert" className="wfc-notice">{message} <button type="button" className="wfc-text-link" onClick={retry}>Retry</button></p>;
}

function Metric({ label, value, context, color, to }: { label: string; value?: number; context: string; color?: string; to?: string }) {
  const content = <>
    <span className={cn('wfc-metric-value', color)}>{formatCount(value)}</span>
    <span className="wfc-metric-label">{label}</span>
    <span className="wfc-subtle">{context}</span>
  </>;
  return to ? <Link className="wfc-metric wfc-clickable" to={to}>{content}</Link> : <div className="wfc-metric">{content}</div>;
}

export function WorkflowControl() {
  const scope = useDashboardScope();
  const counts = useDashboardCounts();
  const detail = useWorkflowControl();
  const alerts = useRecordedAlertCount();
  const projects = useProjects();
  const release = useReleasableProjects();
  const showReports = scope.canVisit('/reports');
  const releaseRegister = partitionReleaseProjects(scope.enabled && showReports && !release.isError ? release.data : undefined);
  const [filter, setFilter] = useState<WorkflowFilter>('all');
  const [query, setQuery] = useState('');
  const [page, setPage] = useState(0);

  const stats = counts.isError ? undefined : counts.data;
  const detailData = detail.isError ? undefined : detail.data;
  const alertCount = alerts.isError ? undefined : alerts.data;
  const summary = useMemo(() => {
    if (!detailData) return undefined;
    const now = new Date();
    return {
      aged: countAgedPendingSamples(detailData.samples, now),
      projectWork: summarizeProjectWork(detailData.samples, detailData.results),
      departments: summarizeWorkflowDepartments(detailData.results, detailData.departments, now),
    };
  }, [detailData]);
  const stageCounts: Record<WorkflowStage, number> | undefined = stats && {
    draft: stats.draft,
    pending_review: stats.pending_review,
    reviewed: stats.reviewed,
    approved: stats.approved,
    revision: stats.rejected,
  };
  const total = stageCounts && workflowStages.reduce((sum, stage) => sum + stageCounts[stage], 0);
  const inPipeline = stats && stats.draft + stats.pending_review + stats.reviewed;
  const showReview = scope.canVisit('/review');
  const showValidation = scope.canVisit('/validations');
  const showProjects = scope.canVisit('/projects');
  const filteredProjects = useMemo(() => {
    const search = query.trim().toLocaleLowerCase();
    const active = (projects.data ?? []).filter(project =>
      project.status === 'active' &&
      (!search || [project.code, project.title, project.client?.name].some(value => value?.toLocaleLowerCase().includes(search))) &&
      (filter === 'all' || (summary?.projectWork.get(project.id)?.stages[filter] ?? 0) > 0));
    return active.sort((a, b) => b.updated_at.localeCompare(a.updated_at) || a.id.localeCompare(b.id));
  }, [projects.data, query, filter, summary]);
  const maxPage = Math.max(0, Math.ceil(filteredProjects.length / PAGE_SIZE) - 1);
  const currentPage = Math.min(page, maxPage);
  const visibleProjects = filteredProjects.slice(currentPage * PAGE_SIZE, (currentPage + 1) * PAGE_SIZE);

  function selectStage(stage: WorkflowFilter) {
    setFilter(stage);
    setPage(0);
  }

  return <>
    <section aria-label="Current workflow totals" className="wfc-summary">
      <div className="wfc-hero">
        <div className="wfc-hero-primary">
          <span className="wfc-hero-value">{formatCount(inPipeline)}</span>
          <h2>Results in the pipeline</h2>
          <p>Draft, supervisor review and QA approval</p>
        </div>
        <dl className="wfc-hero-details">
          <div><dt>Active projects</dt><dd>{formatCount(stats?.activeProjects)}</dd></div>
          <div><dt>Pending samples</dt><dd>{formatCount(stats?.pendingSamples)}</dd></div>
          <div><dt>Completed samples</dt><dd>{formatCount(stats?.completedSamples)}</dd></div>
          {showReports && <div><dt><Link to="/reports">Projects ready for release</Link></dt><dd>{formatCount(releaseRegister?.ready.length)}</dd></div>}
        </dl>
      </div>
      <div className="wfc-metrics" style={{ '--metric-count': 1 + Number(showValidation) + Number(showReview) } as React.CSSProperties}>
        <Metric label="Pending ≥5 days" value={summary?.aged} context="Since sample registration" color="wfc-red" to={scope.canVisit('/samples') ? '/samples' : undefined} />
        {showValidation && <Metric label="Recorded alerts" value={alertCount} context="Unresolved saved records" color="wfc-amber" to="/validations" />}
        {showReview && <Metric label="Review & QA" value={stats && stats.pending_review + stats.reviewed} context="Awaiting approval" color="wfc-teal" to="/review" />}
      </div>
    </section>
    {showReports && release.isError && <RetryNotice message="Release readiness unavailable." retry={() => void release.refetch()} />}
    {counts.isError && <RetryNotice message="Workflow counts unavailable." retry={() => void counts.refetch()} />}
    {showValidation && alerts.isError && <RetryNotice message="Recorded alert count unavailable." retry={() => void alerts.refetch()} />}
    <section aria-label="Approval pipeline" className="wfc-card">
      <div className="wfc-card-heading">
        <div><h2>Approval pipeline</h2><p>Visible results by current workflow state</p></div>
        <span className="wfc-subtle">{formatCount(total)} results</span>
      </div>
      <div className="wfc-stages">
        {workflowStages.map(stage => {
          const value = stageCounts?.[stage];
          const share = total && value !== undefined ? Math.round(value / total * 100) : 0;
          const selected = filter === stage;
          return <button key={stage} type="button"
            className={cn('wfc-stage', 'wfc-tone-' + stageTone[stage], selected && 'wfc-stage-selected')}
            aria-pressed={selected} disabled={!showProjects}
            onClick={() => selectStage(selected ? 'all' : stage)}>
            <span className="wfc-stage-label"><span className="wfc-stage-dot" />{workflowLabels[stage]}</span>
            <span className="wfc-stage-value">{formatCount(value)}</span>
            <span className="wfc-subtle">{stageDescriptions[stage]}</span>
            <span className="wfc-stage-track" aria-hidden="true"><span style={{ width: share + '%' }} /></span>
            <span className="wfc-stage-foot"><span>{value === undefined ? 'Share unavailable' : share + '% of visible results'}</span>{showProjects && <span>{selected ? 'Clear' : 'Filter projects'} <ArrowRight size={12} aria-hidden="true" /></span>}</span>
          </button>;
        })}
      </div>
    </section>

    <div className="wfc-main-grid">
      {showProjects && <section aria-label="Active work" className="wfc-card">
        <div className="wfc-card-heading">
          <div><h2>Active work</h2><p>Projects with visible samples and result stages</p></div>
          <Link className="wfc-text-link" to="/projects">All projects <ArrowRight size={14} aria-hidden="true" /></Link>
        </div>
        <div className="wfc-filters">
          <label className="wfc-search"><Search size={15} aria-hidden="true" /><input aria-label="Search active projects" placeholder="Search project or code" value={query} onChange={event => { setQuery(event.target.value); setPage(0); }} /></label>
          <label className="wfc-select"><select aria-label="Filter project stages" value={filter} onChange={event => selectStage(event.target.value as WorkflowFilter)}>
            <option value="all">All stages</option>
            {workflowStages.map(stage => <option key={stage} value={stage}>{workflowLabels[stage]}</option>)}
          </select><ChevronDown size={14} aria-hidden="true" /></label>
        </div>
        {projects.isError || detail.isError ? <RetryNotice message="Active work unavailable." retry={() => { void projects.refetch(); void detail.refetch(); }} /> :
          !scope.enabled || projects.isPending || detail.isPending ? <div className="wfc-loading"><Skeleton className="h-10" /><Skeleton className="h-10" /><Skeleton className="h-10" /></div> :
          <><div className="wfc-table-scroll" tabIndex={0} aria-label="Scrollable active projects">
            <table className="wfc-table">
              <thead><tr><th>Project</th><th>Result stages</th><th>Samples finished</th><th>Received</th></tr></thead>
              <tbody>{visibleProjects.map(project => {
                const work = summary?.projectWork.get(project.id);
                const progress = work?.total ? Math.round(work.finished / work.total * 100) : null;
                return <tr key={project.id}>
                  <td><Link to={'/projects/' + project.id} className="wfc-project-link">{project.title}</Link><span className="wfc-subtle wfc-block">{project.code}{project.client?.name ? ' · ' + project.client.name : ''}</span></td>
                  <td><div className="wfc-stage-tags">{work && workflowStages.some(stage => work.stages[stage] > 0) ? workflowStages.filter(stage => work.stages[stage] > 0).map(stage => <span key={stage} className={cn('wfc-stage-tag', 'wfc-tone-' + stageTone[stage])} title={workflowLabels[stage]}>{work.stages[stage]} {stage === 'pending_review' ? 'review' : stage === 'reviewed' ? 'QA' : stage === 'revision' ? 'revision' : stage}</span>) : <span className="wfc-subtle">No visible results</span>}</div></td>
                  <td>{progress === null ? <span className="wfc-subtle">No visible samples</span> : <><div className="wfc-progress-label">{work?.finished} / {work?.total}<span>{progress}%</span></div><div className="wfc-progress" aria-hidden="true"><span style={{ width: progress + '%' }} /></div></>}</td>
                  <td className="wfc-date">{formatLabDate(project.sample_receipt_date)}</td>
                </tr>;
              })}</tbody>
            </table>
            {visibleProjects.length === 0 && <p className="wfc-empty">No active projects match these filters.</p>}
          </div>
          <div className="wfc-table-footer">
            <span>{filteredProjects.length ? currentPage * PAGE_SIZE + 1 : 0}–{Math.min((currentPage + 1) * PAGE_SIZE, filteredProjects.length)} of {filteredProjects.length} active projects</span>
            <div className="wfc-pagination">
              {(filter !== 'all' || query) && <button type="button" className="wfc-text-link" onClick={() => { selectStage('all'); setQuery(''); }}>Clear filters</button>}
              <button type="button" aria-label="Previous projects page" disabled={currentPage === 0} onClick={() => setPage(currentPage - 1)}><ChevronLeft size={16} /></button>
              <button type="button" aria-label="Next projects page" disabled={currentPage >= maxPage} onClick={() => setPage(currentPage + 1)}><ChevronRight size={16} /></button>
            </div>
          </div></>}
      </section>}
      <UrgentActionsList />
    </div>
    <div className="wfc-main-grid">
      <section aria-label="Queue aging by department" className="wfc-card">
        <div className="wfc-card-heading">
          <div><h2>Queue aging by department</h2><p>Review and QA results · elapsed days since last update</p></div>
          {showReview && <Link className="wfc-text-link" to="/review">Review queue <ArrowRight size={14} aria-hidden="true" /></Link>}
        </div>
        {detail.isError ? <RetryNotice message="Queue aging unavailable." retry={() => void detail.refetch()} /> :
          !summary ? <div className="wfc-loading"><Skeleton className="h-20" /></div> :
          !summary.departments.some(dept => dept.pending > 0) ? <p className="wfc-empty">No visible results in review or QA.</p> :
          <div className="wfc-table-scroll" tabIndex={0} aria-label="Scrollable queue aging">
            <table className="wfc-table wfc-aging">
              <thead><tr><th>Department</th><th>&lt;1 day</th><th>1–2</th><th>3–4</th><th>5+</th><th>Unknown</th></tr></thead>
              <tbody>{summary.departments.filter(dept => dept.pending > 0).map(dept => <tr key={dept.key}>
                <th scope="row">{dept.label}</th>
                {[dept.aging.today, dept.aging.oneTwo, dept.aging.threeFour, dept.aging.fivePlus, dept.aging.unknown].map((value, index) => <td key={index}><span className={cn('wfc-age-cell', value > 0 && index === 2 && 'wfc-age-warn', value > 0 && index === 3 && 'wfc-age-high')}>{value}</span></td>)}
              </tr>)}</tbody>
            </table>
          </div>}
      </section>
      <section aria-label="Department workload" className="wfc-card">
        <div className="wfc-card-heading"><div><h2>Department workload</h2><p>Current visible result counts</p></div></div>
        {detail.isError ? <RetryNotice message="Department workload unavailable." retry={() => void detail.refetch()} /> :
          !summary ? <div className="wfc-loading"><Skeleton className="h-20" /></div> :
          !summary.departments.length ? <p className="wfc-empty">No visible results.</p> :
          <div className="wfc-departments">{summary.departments.map(dept => <div key={dept.key} className="wfc-department">
            <div className="wfc-dept-heading"><strong>{dept.label}</strong><span>{number.format(dept.total)} results</span></div>
            <div className="wfc-dept-track" aria-hidden="true">{[dept.approved, dept.pending, dept.other, dept.rejected].map((value, index) => <span key={index} className={'wfc-segment-' + index} style={{ width: (dept.total ? value / dept.total * 100 : 0) + '%' }} />)}</div>
            <div className="wfc-dept-caption"><span><CheckCircle2 size={12} aria-hidden="true" />{dept.approved} approved</span><span><Clock3 size={12} aria-hidden="true" />{dept.pending} pending</span><span>{dept.other} draft / other</span>{dept.rejected > 0 && <span><ShieldAlert size={12} aria-hidden="true" />{dept.rejected} revision</span>}</div>
          </div>)}</div>}
      </section>
    </div>
  </>;
}
