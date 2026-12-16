/** Read every visible row, with stable ordering supplied by the caller. Fail closed on truncation or count drift. */
export async function readReportPages<T extends { id: string }>(
  load: (from: number, to: number) => PromiseLike<{ data: T[] | null; count: number | null; error: unknown }>,
): Promise<T[]> {
  const rows: T[] = [];
  const seen = new Set<string>();
  let expected: number | undefined;
  const pageSize = 200;
  do {
    const response = await load(rows.length, rows.length + pageSize - 1);
    if (response.error) throw response.error;
    const { data, count } = response;
    if (!data || count === null || !Number.isSafeInteger(count) || count < 0) throw new Error('Report count unavailable');
    if (expected !== undefined && count !== expected) throw new Error('Report records changed while loading; retry');
    expected = count;
    if (data.length > pageSize || rows.length + data.length > expected || (!data.length && rows.length < expected)) throw new Error('Incomplete report data; retry');
    for (const row of data) {
      if (!row.id || seen.has(row.id)) throw new Error('Duplicate or missing report record; retry');
      seen.add(row.id);
      rows.push(row);
    }
  } while (rows.length < expected);
  return rows;
}

/** Read disjoint ID batches without oversized query URLs or per-query row truncation. */
export async function readReportIdBatches<T extends { id: string }>(
  ids: readonly string[],
  load: (ids: string[], from: number, to: number) => PromiseLike<{ data: T[] | null; count: number | null; error: unknown }>,
): Promise<T[]> {
  if (new Set(ids).size !== ids.length || ids.some(id => !id)) throw new Error('Duplicate or missing batch identifier');
  const output: T[] = [];
  const seen = new Set<string>();
  for (let offset = 0; offset < ids.length; offset += 50) {
    const batch = ids.slice(offset, offset + 50);
    const rows = await readReportPages((from, to) => load(batch, from, to));
    for (const row of rows) {
      if (seen.has(row.id)) throw new Error('Duplicate record across batches; retry');
      seen.add(row.id);
      output.push(row);
    }
  }
  return output;
}

export function summarizeReport(samples: readonly { id: string }[], results: readonly { sample_id: string; status: string; entered_value: string | null }[]) {
  const covered = new Set(results.map(r => r.sample_id));
  const approvedResults = results.filter(r => r.status === 'approved').length;
  const pendingResults = results.length - approvedResults;
  const allApproved = samples.length > 0 && approvedResults > 0 && pendingResults === 0 &&
    samples.every(s => covered.has(s.id)) && results.every(r => !!r.entered_value?.trim());
  return { totalSamples: samples.length, approvedResults, pendingResults, allApproved };
}

/** Preserve ordinary signed numbers, but neutralize spreadsheet formula text. */
export function escapeReportCSVCell(value: string): string {
  const numeric = /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(value);
  const safe = !numeric && (/^\s*[=+\-@]/.test(value) || /^[\t\r\n]/.test(value)) ? "'" + value : value;
  return /[,"\r\n]/.test(safe) ? '"' + safe.replace(/"/g, '""') + '"' : safe;
}

/** A previously released measured-only legacy project may be copied for records
 * recovery, never re-released or represented as an issued certificate. */
export function legacyWorkingCopyAllowed(
  project: {status:string; released_at?:string|null; results_issued_date?:string|null},
  evidence: {totalSamples:number; releasedSamples:number; totalResults:number; approvedResults:number; isReadyForRelease:boolean; allApproved:boolean},
  samples: readonly {id:string; matrix:string; status:string}[],
  results: readonly {id:string; sample_id:string; status:string; entered_value:string|null; is_calculated:boolean|null;
    calculation_provenance_id:string|null; approval_snapshots:readonly unknown[]|null; parameter_config:{matrix:string}|null}[],
): boolean {
  if (project.status !== 'completed' || !(project.released_at || project.results_issued_date) ||
      evidence.isReadyForRelease || evidence.allApproved || !samples.length || !results.length ||
      evidence.totalSamples !== samples.length || evidence.releasedSamples !== samples.length ||
      evidence.totalResults !== results.length || evidence.approvedResults !== results.length) return false;
  const bySample = new Map(samples.map(s => [s.id,s]));
  if (bySample.size !== samples.length || samples.some(s => !s.id || !s.matrix || s.status !== 'released')) return false;
  const covered = new Set<string>(), resultIds = new Set<string>();
  for (const r of results) {
    const sample = bySample.get(r.sample_id);
    if (!r.id || resultIds.has(r.id) || !sample || r.status !== 'approved' || !r.entered_value?.trim() ||
        r.is_calculated !== false || r.calculation_provenance_id !== null ||
        !Array.isArray(r.approval_snapshots) || r.approval_snapshots.length !== 0 ||
        r.parameter_config?.matrix !== sample.matrix) return false;
    resultIds.add(r.id); covered.add(sample.id);
  }
  return covered.size === samples.length;
}
