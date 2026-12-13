export const BULK_SCOPE_SHEET = 'LabLogic Scope';
export const BULK_ID_HEADERS = ['Sample ID', 'Field ID', 'Matrix', 'Depth', 'Sample record ID'] as const;
export const BULK_MAX_RESULTS = 5000;
export function bulkSheetWithinLimits(rows: number, columns: number): boolean {
  return Number.isSafeInteger(rows) && Number.isSafeInteger(columns) && rows >= 0 && columns >= 0 && rows <= 10002 && columns <= 505 && rows * columns <= 250000;
}
export function bulkScopeRows(org: string, project: string, department: string, configs: readonly { id: string; revision: string }[]): string[][] {
  return [['LabLogic bulk v2', org, project, department], ...[...configs].sort((a,b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0).map(c => [c.id,c.revision])];
}
export function bulkScopeMatches(expected: readonly (readonly string[])[], actual: readonly (readonly unknown[])[]): boolean {
  return expected.length === actual.length && expected.every((row,i) => row.length === actual[i].length && row.every((v,j) => v === actual[i][j]));
}
export function bulkSampleIdentity(sample: { sample_id: string; field_id: string | null; matrix: string; depth: string | null; id: string }): string[] {
  return [sample.sample_id, sample.field_id ?? '', sample.matrix, sample.depth ?? '', sample.id];
}
export function bulkRowMatches(sample: Parameters<typeof bulkSampleIdentity>[0], row: readonly unknown[]): boolean {
  return bulkSampleIdentity(sample).every((v,i) => {
    const actual = row[i];
    return (actual == null ? '' : typeof actual === 'string' || typeof actual === 'number' ? String(actual) : null) === v;
  });
}
