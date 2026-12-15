import { groupDepartmentRows, summarizeDepartmentStatuses, type DashboardDepartment, type DashboardParameter } from '@/lib/departmentDashboard';

const DAY_MS = 86_400_000;
export const workflowStages = ['draft', 'pending_review', 'reviewed', 'approved', 'revision'] as const;
export type WorkflowStage = typeof workflowStages[number];
export type WorkflowFilter = WorkflowStage | 'all';

export const workflowLabels: Record<WorkflowStage, string> = {
  draft: 'Draft / analysis',
  pending_review: 'Pending review',
  reviewed: 'QA approval',
  approved: 'Approved',
  revision: 'Rejected / revision',
};

type SampleRow = { id: string; project_id: string; status: string; created_at: string };
type ResultRow = {
  sample_id: string;
  status: string;
  updated_at: string | null;
  parameter_config?: { parameter?: DashboardParameter | null } | null;
};

export function workflowStage(status: string): WorkflowStage | null {
  if (status === 'rejected' || status === 'revision_required') return 'revision';
  return status === 'draft' || status === 'pending_review' || status === 'reviewed' || status === 'approved'
    ? status : null;
}

export function elapsedDays(timestamp: string | null, now: Date): number | null {
  if (!timestamp) return null;
  const age = now.getTime() - new Date(timestamp).getTime();
  return Number.isFinite(age) && age >= 0 ? Math.floor(age / DAY_MS) : null;
}

function emptyStages() {
  return { draft: 0, pending_review: 0, reviewed: 0, approved: 0, revision: 0 };
}

export function summarizeProjectWork(samples: readonly SampleRow[], results: readonly ResultRow[]) {
  const projects = new Map<string, { total: number; finished: number; stages: Record<WorkflowStage, number> }>();
  const sampleProjects = new Map<string, string>();
  for (const sample of samples) {
    sampleProjects.set(sample.id, sample.project_id);
    let project = projects.get(sample.project_id);
    if (!project) {
      project = { total: 0, finished: 0, stages: emptyStages() };
      projects.set(sample.project_id, project);
    }
    project.total++;
    if (sample.status === 'completed' || sample.status === 'released') project.finished++;
  }
  for (const result of results) {
    const project = projects.get(sampleProjects.get(result.sample_id) ?? '');
    const stage = workflowStage(result.status);
    if (project && stage) project.stages[stage]++;
  }
  return projects;
}

export function summarizeWorkflowDepartments(results: readonly ResultRow[], departments: readonly DashboardDepartment[], now: Date) {
  return groupDepartmentRows(results, departments, result => result.parameter_config?.parameter).map(group => {
    const aging = { today: 0, oneTwo: 0, threeFour: 0, fivePlus: 0, unknown: 0 };
    for (const result of group.rows) {
      if (result.status !== 'pending_review' && result.status !== 'reviewed') continue;
      const days = elapsedDays(result.updated_at, now);
      if (days === null) aging.unknown++;
      else if (days === 0) aging.today++;
      else if (days <= 2) aging.oneTwo++;
      else if (days <= 4) aging.threeFour++;
      else aging.fivePlus++;
    }
    return { key: group.key, label: group.label, ...summarizeDepartmentStatuses(group.rows), aging };
  });
}

export function countAgedPendingSamples(samples: readonly SampleRow[], now: Date) {
  return samples.filter(sample => {
    const age = elapsedDays(sample.created_at, now);
    return (sample.status === 'received' || sample.status === 'in_progress') && age !== null && age >= 5;
  }).length;
}
