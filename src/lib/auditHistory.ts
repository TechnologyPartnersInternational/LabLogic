import type { Database } from '@/integrations/supabase/types';

export type AuditRow = Database['public']['Functions']['read_audit_page']['Returns'][number];
export type AuditCursor = Pick<AuditRow, 'created_at' | 'id'>;
export const AUDIT_PAGE_SIZE = 50;
export const isAuditEntityId = (value: string) => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);

type AuditFilter = { type: string; id: string };
/** Preserve PostgreSQL microsecond precision when comparing audit keyset cursors. */
export function auditInstant(value: string): readonly [number, number] | null {
  const m = /^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d{1,6}))?(Z|[+-]\d{2}:\d{2})$/.exec(value);
  if (!m) return null;
  const seconds = Date.parse(m[1] + m[3]);
  if (!Number.isFinite(seconds)) return null;
  return [seconds, Number((m[2] ?? '').padEnd(6, '0'))];
}
export function strictlyBefore(row: AuditCursor, cursor: AuditCursor): boolean {
  const a = auditInstant(row.created_at), b = auditInstant(cursor.created_at);
  return a !== null && b !== null && (a[0] < b[0] || (a[0] === b[0] &&
    (a[1] < b[1] || (a[1] === b[1] && row.id.toLowerCase() < cursor.id.toLowerCase()))));
}

/** Reject a misdirected or inconsistent response rather than presenting it as verified evidence. */
export function prepareAuditPage(rows: AuditRow[] | null, orgId: string, filter: AuditFilter = { type: '', id: '' }, cursor: AuditCursor | null = null) {
  if (!Array.isArray(rows) || rows.length > AUDIT_PAGE_SIZE + 1 ||
      rows.some(row => !row || typeof row.id !== 'string' || typeof row.entity_id !== 'string' || typeof row.created_at !== 'string') ||
      new Set(rows.map(row => row.id.toLowerCase())).size !== rows.length ||
      rows.some((row, index) => !isAuditEntityId(row.id) || auditInstant(row.created_at) === null ||
        row.organization_id !== orgId ||
        (!!filter.type && row.entity_type !== filter.type) ||
        (!!filter.id && row.entity_id.toLowerCase() !== filter.id.toLowerCase()) ||
        (index === 0 ? !!cursor && !strictlyBefore(row, cursor) : !strictlyBefore(row, rows[index - 1])))) {
    throw new Error('Audit history page could not be verified');
  }
  const visible = rows.slice(0, AUDIT_PAGE_SIZE);
  const last = visible[visible.length - 1];
  const next: AuditCursor | null = rows.length > AUDIT_PAGE_SIZE && last
    ? { created_at: last.created_at, id: last.id } : null;
  return { rows: visible, next };
}
