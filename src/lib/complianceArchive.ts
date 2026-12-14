/** Archive one verified compliance row and its own private object, never an external URL. */
type ObjectRow = Record<string, unknown>;
const object = (value: unknown): value is ObjectRow => !!value && typeof value === 'object' && !Array.isArray(value);
export type ComplianceReference =
  | { status: 'no_attachment' | 'external_reference_not_archived' }
  | { status: 'stored'; path: string; mime: string };

export function complianceReference(text: string, lab: string): ComplianceReference {
  const page: unknown = JSON.parse(text);
  if (!object(page) || page.collection !== 'compliance_documents' || page.organization_id !== lab ||
      !Array.isArray(page.records) || page.records.length > 1) throw new Error('Invalid compliance archive page');
  if (!page.records.length) return { status: 'no_attachment' };
  const row: unknown = page.records[0];
  if (!object(row) || !object(row.record) || row.record.organization_id !== lab || row.record.id !== row.key)
    throw new Error('Compliance archive row identity changed');
  const path = row.record.file_url;
  if (path === null || path === '') return { status: 'no_attachment' };
  if (typeof path !== 'string') throw new Error('Invalid compliance attachment reference');
  if (/^https?:\/\//i.test(path)) return { status: 'external_reference_not_archived' };
  const parts = path.split('/');
  if (parts.length !== 2 || parts[0] !== lab || !/^[A-Za-z0-9][A-Za-z0-9._-]{0,200}\.(pdf|jpe?g|png)$/i.test(parts[1]))
    throw new Error('Compliance attachment path is not a supported laboratory object');
  const suffix = parts[1].split('.').pop()?.toLowerCase();
  return { status: 'stored', path, mime: suffix === 'pdf' ? 'application/pdf' : suffix === 'png' ? 'image/png' : 'image/jpeg' };
}

export async function packCompliancePage(text: string, ref: ComplianceReference, blob?: Blob): Promise<string> {
  if (ref.status !== 'stored') {
    if (blob) throw new Error('Unexpected compliance attachment');
    return JSON.stringify({ schema_version: 1, archive_type: 'compliance_archive_page', archive_page_json: text, attachment: ref });
  }
  if (!blob || blob.size < 1 || blob.size > 10 * 1024 * 1024 || blob.type !== ref.mime)
    throw new Error('Compliance attachment unavailable or invalid');
  const buffer = await blob.arrayBuffer();
  if (buffer.byteLength !== blob.size) throw new Error('Compliance attachment length changed');
  const bytes = new Uint8Array(buffer);
  const digest = await crypto.subtle.digest('SHA-256', buffer);
  const sha256 = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('');
  let binary = '';
  for (let start = 0; start < bytes.length; start += 8192) binary += String.fromCharCode(...bytes.subarray(start, start + 8192));
  return JSON.stringify({ schema_version: 1, archive_type: 'compliance_archive_page', archive_page_json: text,
    attachment: { status: 'stored', bucket: 'compliance-documents', path: ref.path, mime: ref.mime, size: bytes.length, sha256, base64: btoa(binary) } });
}

/** Preserve the raw top-level records array. Parsing and reserializing JSON would
 * silently collapse distinct high-precision database numbers to the same JS number.
 * The RPC returns canonical JSONB text; lexical differences safely require a retry. */
function rawRecords(text: string): string | null {
  let depth = 0, start = -1, result: string | null = null, wantArray = false;
  // JSON.parse has already validated the structure. Scan quoted strings without
  // recursion or treating escaped punctuation as structural characters.
  for (let i = 0; i < text.length; i++) {
    const value = text[i];
    if (value === '"') {
      const first = i++;
      for (; i < text.length && text[i] !== '"'; i++) {
        if (text[i] === '\\') i++;
      }
      if (depth === 1 && JSON.parse(text.slice(first, i + 1)) === 'records') {
        let colon = i + 1;
        while (colon < text.length && /\s/.test(text[colon])) colon++;
        if (text[colon] === ':') {
          if (wantArray || result !== null) return null;
          wantArray = true;
        }
      }
    } else if (value === '[' || value === '{') {
      if (wantArray && depth === 1) {
        if (value !== '[') return null;
        start = i;
        wantArray = false;
      }
      depth++;
    } else if (value === ']' || value === '}') {
      depth--;
      if (start >= 0 && depth === 1) {
        result = text.slice(start, i + 1);
        start = -1;
      }
    }
  }
  return result;
}

/** Metadata read again after downloading: no advance if the current row or page boundary changed. */
export function assertCompliancePageUnchanged(before: string, after: string): void {
  const a: unknown = JSON.parse(before), b: unknown = JSON.parse(after);
  const oldRecords = rawRecords(before), newRecords = rawRecords(after);
  if (!object(a) || !object(b) || !Array.isArray(a.records) || !Array.isArray(b.records) ||
      oldRecords === null || oldRecords !== newRecords ||
      a.organization_id !== b.organization_id || a.collection !== b.collection ||
      a.exported_by !== b.exported_by || a.archive_type !== b.archive_type ||
      a.schema_version !== b.schema_version ||
      a.total_count !== b.total_count || a.next_cursor !== b.next_cursor || a.has_more !== b.has_more)
    throw new Error('Archive record changed; restart the collection');
}
