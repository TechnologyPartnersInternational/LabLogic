import { describe, expect, it } from 'vitest';
import { countAgedPendingSamples, elapsedDays, summarizeProjectWork, summarizeWorkflowDepartments } from './workflowControl';

const now = new Date('2026-12-15T12:00:00Z');
const sample = (id: string, project_id: string, status: string, created_at = '2026-12-10T12:00:00Z') => ({ id, project_id, status, created_at });
const result = (sample_id: string, status: string, updated_at: string | null, department_id = 'wet') => ({
  sample_id, status, updated_at, parameter_config: { parameter: { department_id, lab_section: 'wet_chemistry' } },
});

describe('workflow dashboard summaries', () => {
  it('counts only visible completed or released samples as finished, not disposed samples or approved results', () => {
    const projects = summarizeProjectWork([
      sample('s1', 'p1', 'completed'), sample('s2', 'p1', 'released'),
      sample('s3', 'p1', 'disposed'), sample('s4', 'p1', 'in_progress'), sample('s5', 'p2', 'received'),
    ], [
      result('s1', 'approved', null), result('s4', 'draft', null),
      result('s4', 'pending_review', null), result('s4', 'reviewed', null),
      result('s4', 'revision_required', null), result('s4', 'rejected', null),
      result('not-visible', 'approved', null), result('s5', 'draft', null),
    ]);
    expect(projects.get('p1')).toEqual({ total: 4, finished: 2, stages: { draft: 1, pending_review: 1, reviewed: 1, approved: 1, revision: 2 } });
    expect(projects.get('p2')?.stages.draft).toBe(1);
    expect(projects.size).toBe(2);
  });

  it('uses elapsed 24-hour intervals and does not classify missing, malformed or future dates as today', () => {
    expect(elapsedDays('2026-12-10T12:00:00Z', now)).toBe(5);
    expect(elapsedDays('2026-12-10T12:00:01Z', now)).toBe(4);
    expect(elapsedDays(null, now)).toBeNull();
    expect(elapsedDays('invalid', now)).toBeNull();
    expect(elapsedDays('2026-12-15T12:00:01Z', now)).toBeNull();
    expect(countAgedPendingSamples([
      sample('1', 'p1', 'received'), sample('2', 'p1', 'in_progress'),
      sample('3', 'p1', 'received', '2026-12-10T12:00:01Z'), sample('4', 'p1', 'completed'),
      sample('5', 'p1', 'received', 'invalid'),
    ], now)).toBe(2);
  });

  it('keeps distinct departments separate and includes only pending review and QA in age buckets', () => {
    const groups = summarizeWorkflowDepartments([
      result('1', 'pending_review', '2026-12-15T11:00:00Z'),
      result('2', 'reviewed', '2026-12-14T12:00:00Z'),
      result('3', 'pending_review', '2026-12-12T12:00:00Z'),
      result('4', 'reviewed', '2026-12-10T12:00:00Z'),
      result('5', 'pending_review', null),
      result('6', 'approved', '2026-12-10T12:00:00Z'),
      result('7', 'draft', '2026-12-10T12:00:00Z'),
      result('8', 'rejected', '2026-12-10T12:00:00Z'),
      result('9', 'pending_review', '2026-12-10T12:00:00Z', 'wet2'),
    ], [{ id: 'wet', name: 'Chemistry' }, { id: 'wet2', name: 'Chemistry' }], now);
    expect(groups).toHaveLength(2);
    expect(groups[0]).toMatchObject({ key: 'department:wet', total: 8, approved: 1, pending: 5, other: 1, rejected: 1, aging: { today: 1, oneTwo: 1, threeFour: 1, fivePlus: 1, unknown: 1 } });
    expect(groups[1]).toMatchObject({ key: 'department:wet2', pending: 1, aging: { fivePlus: 1 } });
  });
});
