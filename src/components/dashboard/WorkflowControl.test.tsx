import { fireEvent, render, screen, within } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { WorkflowControl } from './WorkflowControl';

const mocks = vi.hoisted(() => ({
  canVisit: vi.fn<(path: string) => boolean>(),
  counts: vi.fn(),
  detail: vi.fn(),
  projects: vi.fn(),
  alerts: vi.fn(),
  release: vi.fn(),
}));
vi.mock('@/hooks/useDashboardScope', () => ({ useDashboardScope: () => ({ enabled: true, canVisit: mocks.canVisit }) }));
vi.mock('@/hooks/useDashboardCounts', () => ({ useDashboardCounts: mocks.counts }));
vi.mock('@/hooks/useWorkflowControl', () => ({ useWorkflowControl: mocks.detail, useRecordedAlertCount: mocks.alerts }));
vi.mock('@/hooks/useProjects', () => ({ useProjects: mocks.projects }));
vi.mock('@/hooks/useReportData', () => ({ useReleasableProjects: mocks.release }));
vi.mock('./UrgentActionsList', () => ({ UrgentActionsList: () => <div>Requires attention</div> }));

const queryResult = (data: unknown) => ({ data, isError: false, isPending: false, refetch: vi.fn() });
const project = (id: string, title: string, status = 'active') => ({ id, title, status, code: id.toUpperCase(), updated_at: '2026-12-15', sample_receipt_date: '2026-12-11' });

function mount() { return render(<MemoryRouter><WorkflowControl /></MemoryRouter>); }

describe('WorkflowControl', () => {
  beforeEach(() => {
    mocks.canVisit.mockImplementation(() => true);
    mocks.counts.mockReturnValue(queryResult({ activeProjects: 8, pendingSamples: 4, completedSamples: 2, draft: 4, pending_review: 1, reviewed: 2, approved: 3, rejected: 1 }));
    mocks.projects.mockReturnValue(queryResult([
      project('p1', 'Groundwater'), project('p2', 'Sediment'),
      ...Array.from({ length: 6 }, (_, i) => project('z' + i, 'Sample project ' + i)),
      project('completed', 'Finished project', 'completed'),
    ]));
    mocks.detail.mockReturnValue(queryResult({
      samples: [{ id: 's1', project_id: 'p1', status: 'completed', created_at: '2026-12-01T00:00:00Z' }, { id: 's2', project_id: 'p2', status: 'in_progress', created_at: '2026-12-01T00:00:00Z' }],
      results: [{ sample_id: 's1', status: 'pending_review', updated_at: '2026-12-11T00:00:00Z' }, { sample_id: 's2', status: 'draft', updated_at: '2026-12-11T00:00:00Z' }],
      departments: [],
    }));
    mocks.alerts.mockReturnValue(queryResult(2));
    mocks.release.mockReturnValue(queryResult([{id:'mixed',totalSamples:24,completedSamples:12,isReadyForRelease:false,isFullyReleased:false}]));
  });

  it('filters active projects by pipeline stage and search, with no fabricated result status', () => {
    mount();
    const work = screen.getByRole('region', { name: 'Active work' });
    expect(within(work).getByText('Groundwater')).toBeInTheDocument();
    expect(within(work).queryByText('Finished project')).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: /Pending review.*1.*Awaiting supervisor review/ }));
    expect(within(work).getByRole('combobox')).toHaveValue('pending_review');
    expect(within(work).getByText('Groundwater')).toBeInTheDocument();
    expect(within(work).queryByText('Sediment')).not.toBeInTheDocument();
    fireEvent.click(within(work).getByRole('button', { name: 'Clear filters' }));
    fireEvent.change(within(work).getByRole('textbox', { name: 'Search active projects' }), { target: { value: 'sediment' } });
    expect(within(work).getByRole('link', { name: 'Sediment' })).toHaveAttribute('href', '/projects/p2');
    expect(within(work).queryByText('Groundwater')).not.toBeInTheDocument();
  });

  it('counts projects ready for release from the Reports register, not completed samples', () => {
    const view = mount();
    const totals = screen.getByRole('region', { name: 'Current workflow totals' });
    const readyCount = () => within(totals).getByRole('link', {name:'Projects ready for release'}).closest('div')?.querySelector('dd');
    expect(readyCount()).toHaveTextContent(/^0$/);
    mocks.release.mockReturnValue(queryResult([{id:'mixed',totalSamples:24,completedSamples:24,isReadyForRelease:true,isFullyReleased:false}]));
    view.rerender(<MemoryRouter><WorkflowControl /></MemoryRouter>);
    expect(readyCount()).toHaveTextContent(/^1$/);
    mocks.release.mockReturnValue({...queryResult([{id:'mixed',isReadyForRelease:true,isFullyReleased:false}]),isError:true});
    view.rerender(<MemoryRouter><WorkflowControl /></MemoryRouter>);
    expect(readyCount()).toHaveTextContent('—');
    expect(screen.getByText('Release readiness unavailable.')).toBeInTheDocument();
    mocks.canVisit.mockImplementation(path => path !== '/reports');
    view.rerender(<MemoryRouter><WorkflowControl /></MemoryRouter>);
    expect(within(totals).queryByRole('link',{name:'Projects ready for release'})).not.toBeInTheDocument();
    expect(screen.queryByText('Release readiness unavailable.')).not.toBeInTheDocument();
  });

  it('paginates active work and resets when a stage is selected', () => {
    mount();
    const work = screen.getByRole('region', { name: 'Active work' });
    expect(within(work).getByText('1–6 of 8 active projects')).toBeInTheDocument();
    fireEvent.click(within(work).getByRole('button', { name: 'Next projects page' }));
    expect(within(work).getByText('7–8 of 8 active projects')).toBeInTheDocument();
    fireEvent.change(within(work).getByRole('combobox'), { target: { value: 'draft' } });
    expect(within(work).getByText('1–1 of 1 active projects')).toBeInTheDocument();
  });

  it('hides restricted destinations and validation counts, while displaying visible pipeline counts', () => {
    mocks.canVisit.mockImplementation(path => path !== '/review' && path !== '/validations');
    mount();
    expect(screen.queryByRole('link', { name: /Review queue/i })).not.toBeInTheDocument();
    expect(screen.queryByText('Recorded alerts')).not.toBeInTheDocument();
    expect(screen.queryByText('Review & QA')).not.toBeInTheDocument();
    expect(screen.getByRole('region', { name: 'Approval pipeline' })).toBeInTheDocument();
  });

  it('does not show stale counts or fabricated empty work after a failure', () => {
    mocks.counts.mockReturnValue({ ...queryResult({ draft: 99 }), isError: true });
    mocks.detail.mockReturnValue({ ...queryResult({}), isError: true });
    mocks.alerts.mockReturnValue({ ...queryResult(77), isError: true });
    mount();
    expect(screen.getByText('Workflow counts unavailable.')).toBeInTheDocument();
    expect(screen.getByText('Recorded alert count unavailable.')).toBeInTheDocument();
    expect(screen.getByText('Active work unavailable.')).toBeInTheDocument();
    expect(screen.queryByText('No active projects match these filters.')).not.toBeInTheDocument();
    expect(screen.queryByText('99')).not.toBeInTheDocument();
    expect(screen.queryByText('77')).not.toBeInTheDocument();
  });
});
