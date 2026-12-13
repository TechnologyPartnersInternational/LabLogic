/** Pure sample registration planning; the database repeats these checks. */
export function maxSampleSequence(rows: readonly { sample_id: string }[]): number {
  let highest = 0;
  for (const row of rows) {
    const suffix = row.sample_id.match(/-(\d+)$/)?.[1];
    const parsed = suffix === undefined ? 0 : Number(suffix);
    if (Number.isSafeInteger(parsed)) highest = Math.max(highest, parsed);
  }
  return highest || new Set(rows.map(row => row.sample_id)).size;
}
export function validateRegistrationSelection(
  samples: readonly { matrix: string }[],
  selected: readonly string[],
  configs: readonly { id: string; matrix: string }[],
): string | null {
  if (!samples.length || !selected.length) return 'Select samples and at least one test for every matrix.';
  if (new Set(selected).size !== selected.length) return 'Duplicate test selections are not allowed.';
  const matrices = new Set(samples.map(sample => sample.matrix));
  const chosen = selected.map(id => configs.find(config => config.id === id));
  if (chosen.some(config => !config || !matrices.has(config.matrix))) return 'Remove unavailable tests or tests for a different sample matrix.';
  for (const matrix of matrices) {
    if (!chosen.some(config => config?.matrix === matrix)) return `Select at least one configured test for ${matrix}.`;
  }
  return null;
}

/** Unique laboratory IDs per physical specimen; shared field IDs identify the sampling location. */
export function planSampleIds(projectCode: string, start: number, rows: readonly {depths?: string[]; custom_depth?: string}[]): {sample_id: string; depth: string | null}[][] {
  let next = start;
  return rows.map(row => {
    const depths = [...new Set([...(row.depths ?? []), row.custom_depth ?? ''].map(d => d.trim()).filter(Boolean))];
    return (depths.length ? depths : [null]).map(depth => ({sample_id: `${projectCode}-${String(next++).padStart(3,'0')}`, depth}));
  });
}
export function generateFieldIds(prefix: string, startText: string, countText: string, minimumWidth: number): string[] {
  if (!/^\d+$/.test(startText) || !/^\d+$/.test(countText)) return [];
  const start = Number(startText), count = Number(countText);
  if (!Number.isSafeInteger(start) || !Number.isSafeInteger(count) || count < 1 || count > 100 || start > Number.MAX_SAFE_INTEGER - (count - 1)) return [];
  const width = Math.max(minimumWidth,startText.length);
  const head = prefix.trim() ? `${prefix.trim()}-` : '';
  return Array.from({length:count},(_,i)=>head+String(start+i).padStart(width,'0'));
}
