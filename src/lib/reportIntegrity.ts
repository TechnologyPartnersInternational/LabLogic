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
