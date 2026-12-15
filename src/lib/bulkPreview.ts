/** The preview and save share the exact patch; never parse a second value at save time. */
export type BulkPreviewPatch = {
  id: string; expectedUpdatedAt: string; entered_value: string;
  entered_unit: string; canonical_value: number | null; canonical_unit: string;
  qualifier: string | null; is_below_mdl: boolean;
};
export type BulkPreviewRow = {
  rowNumber: number; sampleId: string; sampleLabel: string; configId: string;
  parameter: string; method: string; prior: string | null; priorUnit: string | null;
  patch: BulkPreviewPatch;
};
export function bulkCellAction(value: unknown, editable: boolean): 'skip' | 'parse' | 'reject' {
  if (value == null || value === '') return 'skip';
  // N/A is the generated placeholder for unavailable cells only. An editable
  // text cell may legitimately contain N/A; numeric cells must validate it.
  if (value === 'N/A' && !editable) return 'skip';
  return editable ? 'parse' : 'reject';
}
export function bulkPreviewStillCurrent(row: BulkPreviewRow, result: {
  id: string; updated_at: string; entered_value: string | null; entered_unit: string | null;
} | undefined, editable: boolean): boolean {
  return editable && !!result && !!row.patch.expectedUpdatedAt && result.id === row.patch.id &&
    result.updated_at === row.patch.expectedUpdatedAt && result.entered_value === row.prior &&
    result.entered_unit === row.priorUnit;
}
export function bulkPreviewPage(rows: readonly BulkPreviewRow[], page: number, pageSize = 50) {
  if (!Number.isSafeInteger(pageSize) || pageSize < 1) throw new Error('Invalid preview page size');
  const pages = Math.max(1, Math.ceil(rows.length / pageSize));
  const index = Math.max(0, Math.min(pages - 1, Number.isSafeInteger(page) ? page : 0));
  return { rows: rows.slice(index * pageSize, (index + 1) * pageSize), index, pages };
}
