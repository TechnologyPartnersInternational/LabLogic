/** Date-only receipt data cannot establish an hourly SLA. The displayed due
 * date is the latest possible local calendar day for an elapsed-duration TAT.
 * Never flag overdue before that day ends; no business-day or holiday policy
 * is assumed. This indicator does not change project status or release rules. */
const daysByTat: Readonly<Record<string, number>> = Object.freeze({
  '24h': 1, '48h': 2, '72h': 3, '5d': 5, '7d': 7, '10d': 10,
  '14d': 14, '21d': 21, '30d': 30,
});
export type TurnaroundProject = {
  status: string; tat?: string | null; sample_receipt_date?: string | null;
  results_issued_date?: string | null;
};
type Turnaround =
  | { kind: 'unset' | 'missing-receipt' | 'invalid' | 'future-receipt' | 'closed' }
  | { kind: 'upcoming' | 'due-today' | 'overdue'; dueDate: string };
function parseDate(value: string): Date | null {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
  const date = new Date(value + 'T00:00:00Z');
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value ? date : null;
}
export function projectTurnaround(project: TurnaroundProject, today: string): Turnaround {
  if (project.status === 'completed' || project.status === 'archived' || project.results_issued_date) return { kind: 'closed' };
  if (!project.tat) return { kind: 'unset' };
  if (project.status !== 'active' || !Object.prototype.hasOwnProperty.call(daysByTat, project.tat) || !parseDate(today)) return { kind: 'invalid' };
  if (!project.sample_receipt_date) return { kind: 'missing-receipt' };
  const receipt = parseDate(project.sample_receipt_date);
  if (!receipt) return { kind: 'invalid' };
  if (project.sample_receipt_date > today) return { kind: 'future-receipt' };
  receipt.setUTCDate(receipt.getUTCDate() + daysByTat[project.tat]);
  const dueDate = receipt.toISOString().slice(0, 10);
  if (!parseDate(dueDate)) return { kind: 'invalid' };
  return { kind: dueDate < today ? 'overdue' : dueDate === today ? 'due-today' : 'upcoming', dueDate };
}
