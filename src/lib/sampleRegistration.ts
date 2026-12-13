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
