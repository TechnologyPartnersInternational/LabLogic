import type { Database } from '@/integrations/supabase/types';

export type AuditRow = Database['public']['Functions']['read_audit_page']['Returns'][number];
export type AuditCursor = Pick<AuditRow, 'created_at' | 'id'>;
export const AUDIT_PAGE_SIZE = 50;
export const isAuditEntityId = (value: string) => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);

/** The server returns one look-ahead row, which is not displayed on the current page. */
export function prepareAuditPage(rows: AuditRow[] | null, orgId: string) {
  if (!rows || rows.length > AUDIT_PAGE_SIZE + 1 ||
      new Set(rows.map(row => row.id)).size !== rows.length ||
      rows.some(row => !row.id || !row.created_at || row.organization_id !== orgId)) {
    throw new Error('Audit history page could not be verified');
  }
  const visible = rows.slice(0, AUDIT_PAGE_SIZE);
  const last = visible[visible.length - 1];
  const next: AuditCursor | null = rows.length > AUDIT_PAGE_SIZE && last
    ? { created_at: last.created_at, id: last.id } : null;
  return { rows: visible, next };
}
