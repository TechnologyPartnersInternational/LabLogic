export interface DashboardDepartment { id: string; name: string }
export interface DashboardParameter { department_id?: string | null; lab_section?: string | null }
export interface DepartmentGroup<T> { key: string; label: string; rows: T[] }
const legacyNames: Record<string, string> = {
  wet_chemistry: 'Wet Chemistry (legacy)', instrumentation: 'Instrumentation (legacy)',
  microbiology: 'Microbiology (legacy)',
};

/** Group only records visible under RLS; never coalesce distinct explicit department IDs. */
export function groupDepartmentRows<T>(rows: readonly T[], departments: readonly DashboardDepartment[], parameter: (row: T) => DashboardParameter | null | undefined): DepartmentGroup<T>[] {
  const names = new Map(departments.map(d => [d.id, d.name]));
  const groups = new Map<string, DepartmentGroup<T>>();
  for (const row of rows) {
    const p = parameter(row);
    const id = p?.department_id;
    const legacy = p?.lab_section;
    const key = id ? `department:${id}` : legacy ? `legacy:${legacy}` : 'unassigned';
    const label = id ? names.get(id) ?? `Unavailable department (${id.slice(0, 8)})`
      : legacy ? (Object.prototype.hasOwnProperty.call(legacyNames, legacy) ? legacyNames[legacy] : `${legacy.replace(/_/g, ' ')} (legacy)`) : 'Unassigned / unavailable';
    let group = groups.get(key);
    if (!group) { group = { key, label, rows: [] }; groups.set(key, group); }
    group.rows.push(row);
  }
  return [...groups.values()].sort((a, b) => a.label.localeCompare(b.label) || a.key.localeCompare(b.key));
}

export function summarizeDepartmentStatuses(rows: readonly { status: string }[]) {
  let approved = 0, pending = 0, rejected = 0, other = 0;
  for (const { status } of rows) {
    if (status === 'approved') approved++;
    else if (status === 'pending_review' || status === 'reviewed') pending++;
    else if (status === 'rejected' || status === 'revision_required') rejected++;
    else other++;
  }
  return { total: rows.length, approved, pending, rejected, other, approvalRate: rows.length ? Math.round(100 * approved / rows.length) : 0 };
}

function localDay(d: Date) { return `${d.getFullYear()}-${d.getMonth()}-${d.getDate()}`; }

/** Dates are the dashboard's seven local calendar days; absent/invalid times are not activity. */
export function bucketDepartmentActivity<T>(groups: readonly DepartmentGroup<T>[], days: readonly Date[], timestamp: (row: T) => string | null): number[][] {
  const indices = new Map(days.map((d, i) => [localDay(d), i]));
  return groups.map(group => {
    const counts = days.map(() => 0);
    for (const row of group.rows) {
      const time = timestamp(row);
      if (!time) continue;
      const date = new Date(time);
      if (!Number.isFinite(date.getTime())) continue;
      const i = indices.get(localDay(date));
      if (i !== undefined) counts[i]++;
    }
    return counts;
  });
}
