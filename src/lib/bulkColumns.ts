export interface BulkConfig {
  id: string;
  matrix: string;
  canonical_unit: string;
  parameter?: { abbreviation: string } | null;
}

/** A configuration ID, rather than an abbreviation, identifies a method/matrix column. */
export function bulkColumnHeader(config: BulkConfig): string {
  return `${config.parameter?.abbreviation || 'Parameter'} [${config.id}]`;
}

/** Legacy templates are allowed only when a column resolves uniquely in its matrix. */
export function resolveBulkColumn<T extends BulkConfig>(configs: readonly T[], header: unknown, matrix: string): T | undefined {
  if (typeof header !== 'string' || !header.trim()) return undefined;
  const exact = configs.filter(c => bulkColumnHeader(c) === header.trim());
  if (exact.length) return exact.length === 1 && exact[0].matrix === matrix ? exact[0] : undefined;
  const legacy = configs.filter(c => c.matrix === matrix && c.parameter?.abbreviation === header.trim());
  return legacy.length === 1 ? legacy[0] : undefined;
}

export function bulkHeadersValid(headers: readonly unknown[], units: readonly unknown[]): boolean {
  if (headers.length < 4 || headers[0] !== 'Sample ID' || headers[1] !== 'Field ID' || headers[2] !== 'Matrix') return false;
  const columns = headers.slice(3);
  return columns.every((v, i) => typeof v === 'string' && !!v.trim() && typeof units[i+3] === 'string' && /^\(.+\)$/.test(units[i+3] as string)) &&
    new Set(columns.map(v => String(v).trim())).size === columns.length;
}
